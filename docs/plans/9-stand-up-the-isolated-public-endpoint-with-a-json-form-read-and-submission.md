---
id: 9
slug: stand-up-the-isolated-public-endpoint-with-a-json-form-read-and-submission
title: "Stand up the isolated public endpoint with a JSON form read and submission"
kind: exec-plan
created_at: 2026-12-16T20:01:39Z
intention: "intention_01ma06vyhjeg8b0wqk3erey3n1"
master_plan: "docs/masterplans/2-serve-landing-pages-public-instruments-behind-an-abuse-resistant-endpoint.md"
provenance:
  created_by:
    model: "claude-fable-5-2"
    harness: "claude-code"
    at: 2026-12-16T20:01:39Z
  revisions:
    - model: "gpt-6.3-astra"
      harness: "codex-cli"
      at: 2026-12-17T00:05:25Z
      mode: "update"
      note: "Cover replay readiness, event payload isolation, pre-lookup limits and public trace collection."
    - model: "claude-opus-5-5"
      harness: "claude-code"
      at: 2026-12-17T01:02:45Z
      mode: "implement"
      note: "Prove the public role with row-level confinement and a verifying bootstrap"
  reviews:
    - model: "gpt-6.3-astra"
      harness: "codex-cli"
      at: 2026-12-17T00:05:25Z
      verdict: "approved"
      note: "M1 tests actual startup and append privileges before HTTP work and blocks on any stored-answer access."
---

# Stand up the isolated public endpoint with a JSON form read and submission

This ExecPlan is a living document. The sections Progress, Surprises & Discoveries,
Decision Log, and Outcomes & Retrospective must be kept up to date as work proceeds.
If durable project context changes, update or create ADRs in docs/adr/ in the same change.
Record friction met while implementing in the friction-log bundle as it occurs (see FRICTION.md).


## Purpose / Big Picture

After this plan Mondo has a public boundary. A fourth executable, `mondo-public`, listens on
its own port and offers two operations for a public instrument, to anyone, with no token and
no cookie: read the form, and submit it. Both are JSON in this plan.

A page on an origin the owner allowed can fetch the form and post a visitor's answers from
script. A submission is accepted once and becomes one response the owner reads in results.
An instrument that is unknown, not public, a draft or closed gets one identical answer. The
process serves no route of the authenticated API, sets no cookie, and connects to PostgreSQL
with a role that is refused on the tables that hold answers.

This plan builds the boundary and its isolation. It has a body limit and a field limit and
no other abuse control. Keep the process local through the [abuse controls](10-bound-public-intake-with-limits-and-a-built-in-automation-check.md)
and the MasterPlan's independent boundary review. The conformance script starts the
public listener against an isolated database and runs the `public` suite against it.


## Progress

- [x] M1: Under a database role created from `mondo-migrations/public-grants.sql`, the
      process starts without registering the projection catalog, reads a public form and
      accepts a visitor's submission, and a `SELECT` on each answer table is refused.
      (2026-12-17: `mondo-server-public-role` passes. Startup through
      `withVerifiedAppConfig` is refused with no registration, a drifted group, a response
      view needing replay and a pending migration, and succeeds once each is restored,
      leaving the registered catalog byte-identical. Under the role the form read, a
      submission and its replay succeed. `SELECT` on sixteen tables is `permission denied`;
      the role sees zero `kiroku.events` rows while the owner sees both answers; it sees no
      receipt of another actor kind. The script applies twice cleanly.)
- [x] M2: The `mondo-server` package builds the internal libraries `http-edge` and
      `public-endpoint` and the executable `mondo-public`. The dependency check fails when
      `public-endpoint` is made to depend on the main `mondo-server` library. The process
      answers its health probes.
      (2026-12-17: the move into `http-edge` was committed alone with every existing
      server suite passing. The check reports "library public-endpoint declares
      mondo-server (same-package library outside the allowed internal edges)" and
      "executable mondo-public declares mondo-workers" on edited copies of the cabal file,
      and passes on the real one. Run as `mondo_public` against an adopted database,
      `/health/ready` answers 200 with no `Server` header, and `/instruments` with a
      bearer token and a cookie answers `404 route_not_found`, logged as `<unmatched>`.)
- [x] M3: `GET` and `POST /f/{instrumentId}` behave as specified under Validation and
      Acceptance, and `docs/openapi-public.json` describes them.
      (2026-12-17: `mondo-server-public` passes in process against a migrated store: the
      form read with and without an allowed origin, the preflight, acceptance, replay,
      key conflict, a 422 naming two questions without the answer, `form_changed`, the
      403 before structure, five unavailable cases answering byte-identical 404s on
      `GET`, `POST` and `OPTIONS`, 413 for 65,537 bytes declared and chunked, 400 for
      201 entries, routes of the authenticated API answering `route_not_found` with and
      without a bearer token, identical answers with and without credentials, and access
      turned off. With the database refusing connections the form read is 503 while the
      size and entry refusals are unchanged. Removing `Vary: Origin` fails the suite.
      `just openapi-check` covers both documents.)
- [x] M4: `scripts/http-conformance` starts `mondo-public` under its own role, the `public`
      Hurl suite passes, and the final log and trace assertions cover the public process.
      (2026-12-17: the runner creates `mondo_public_test`, applies `public-grants.sql`,
      checks the role cannot select `mondo.responses` or `mondo.response_answers`, and starts
      `mondo-public` under `env -i` with only its connection, receipt and visitor secrets,
      telemetry and port. `PASS public`, then `tests/api/public-acceptance.py` passed:
      byte-identical refusals for unknown, malformed, draft and closed forms on three
      methods; 413 declared and chunked and 400 for 201 entries on an open and an unknown
      form with receipt, stream and fact counts unchanged; identical answers with and
      without a cookie and a bearer token; one delivered `response.submitted` fact without
      a subject for each of the two visitor responses. The final assertions found the
      public spans, only `/f/{instrumentId}` and `<unmatched>` in `public.log`, the
      caller's trace identifier absent, and no visitor answer, key or secret in any log or
      export. Evidence: `.artifacts/http-conformance/run.iybj3o`.)


## Surprises & Discoveries

MP-1 checks for null save counts in `mondo.responses` after catalog registration.
A public boot path that only replaces registration still needs access to a forbidden table.


- 2026-12-17: Keiro hydrates every command with Kiroku's stream read, which selects
  `kiroku.events.data`, even for a stream that does not exist yet. Column privileges that
  omit the payload therefore cannot work. Row-level security can: the role may select
  events and sees none of them, which is exactly the history of a new response stream.
- 2026-12-17: Two reads take `FOR SHARE` locks (`readSnapshot` on
  `keiro_projection_rebuild_groups`, the append guard on `mondo.instrument_state`), and a
  row lock needs UPDATE on one column. Two writes run `DELETE … RETURNING`
  (`claimReceipt` on expired receipts, `scheduleResponseRetention` on superseded timer
  targets). Plain grants for these would let the role change or read rows it must not.
- 2026-12-17: With a second executable in `mondo-server`, `cabal list-bin mondo-server`
  is ambiguous. Every script already names `mondo-server:exe:mondo-server`.
- 2026-12-17: The inline projection fence also reads
  `keiro.keiro_projection_target_generations`.


## Decision Log

- Decision: The CORS grant travels from handler to middleware in a per-request vault
  cell. `Mondo.Public.Headers` inserts an empty cell; a handler that has read the form
  and matched the origin writes the request's own `Origin` value (and whether it answered
  a preflight); the middleware names it on the response, errors included.
  Rationale: Only the handler knows the form's allowed origins, and the plan forbids a
  second lookup. Keeping the header in the middleware means no handler path, including a
  later refusal, can forget it or send it unchecked.
  Date: 2026-12-17

- Decision: The submission route receives any JSON value (`SubmissionBody`, documented
  with the schema of `PublicSubmission`) and reads `Idempotency-Key` leniently; the
  handler checks the entry count before the lookup and the structure and key after the
  origin. `docs/openapi-public.json` marks the key required, which is what the handler
  enforces in this plan. The form read refuses no origin; it only omits the CORS header.
  Rationale: Servant's eager decoding would answer a malformed body or a missing header
  before the form lookup and the origin check, changing the contracted order.
  Date: 2026-12-17

- Decision: The public role is confined by row-level security where a grant alone would
  reach too far. Each affected table keeps one permissive policy, `mondo_unrestricted`,
  that leaves every other role unchanged, and gets a restrictive policy for the public role
  alone: `kiroku.events` hides every row from it; `mondo.command_receipts`,
  `mondo.response_state` and `mondo.timer_targets` admit only visitor rows; and
  `mondo.instrument_state` and `keiro.keiro_projection_rebuild_groups` allow a row lock but
  no change (`WITH CHECK (false)`). The table owner is subject to neither. The policies live
  in `public-grants.sql`, which must be reapplied after every upgrade.
  Rationale: The plan's fallback was column privileges or a restricted database operation.
  Column privileges fail on the hydration read, and a security-definer append would
  reimplement Keiro's command cycle in SQL. Row-level security keeps the shipped code path
  and still makes every listed answer and identity table unreadable.
  Date: 2026-12-17

- Decision (provisional, open decision 5 of the specification): The public endpoint is a
  second HTTP executable in the `mondo-server` package, built from an internal library that
  cannot depend on the authenticated handlers. No seventh package is added.
  Rationale: `mori://shinzui/keiro-runtime-patterns/docs/architecture-service-packages`
  makes six application packages the ceiling for a service. An internal library with its
  own dependency list gives the same build-time proof a package would.
  Date: 2026-12-16

- Decision: The public process uses its own database role, and it starts by verifying the
  projection catalog that `mondo-server` registered. It never registers one.
  Rationale: A fault in the public handlers should not be able to read answers or
  invitations. Registration writes to runtime tables that the role should not own.
  Date: 2026-12-16

- Decision: An accepted submission is answered with `{"status":"received"}` and no response
  identifier.
  Rationale: A visitor has no operation that takes one. The next plan answers a dropped
  submission exactly like an accepted one, which a returned identifier would make
  impossible without inventing a false one.
  Date: 2026-12-16

- Decision: The path segment for the instrument is captured as text and parsed by the
  handler.
  Rationale: A typed capture would answer a malformed identifier with a different status
  from an unknown one. Every unusable form must get the same `404`.
  Date: 2026-12-16

- Decision: A `POST` whose `Origin` header names an origin that is not allowed is refused.
  A `POST` with no `Origin` header is not refused on that ground. A `GET` is never refused
  by origin; it only omits the header that lets a script read the answer.
  Rationale: A browser sends `Origin` on every cross-origin `POST`, so the check stops a
  foreign page from posting through a visitor's browser. A caller that is not a browser can
  send any header it likes, so the origin check is not a defense against scripts. The next
  plan adds that.
  Date: 2026-12-16

- Decision: No typed Haskell client is added for the public routes.
  Rationale: The callers are browsers and static pages. The OpenAPI document is the
  contract.
  Date: 2026-12-16


## Outcomes & Retrospective

Completed 2026-12-17. `mondo-public` serves the form read and a JSON submission on its own
listener, under a role that cannot read any answer, and starts only against a catalog the
server registered. Every acceptance item under Validation and Acceptance has a check:
`mondo-server-public-role` for the role and startup, `mondo-server-public` in process
(including the disconnected store), the `public` Hurl suite and
`tests/api/public-acceptance.py` black-box, and the runner's final log and trace
assertions. `nix develop -c just check` exited zero.

The stop condition of M1 did not trigger, but not by the route the plan expected. Kiroku's
hydration read names the payload column, so neither "no `SELECT`" nor column privileges
could work. Row-level security gave the narrow role the shipped code path: it may select
events and sees none. That choice, the lock-only policies and the visitor-only policies are
recorded in the Decision Log and in
[ADR-22](../adr/22-serve-visitors-from-a-separate-process-under-a-restricted-role.md),
and are worth the boundary review's attention.

Narrowing the grants cost one detour: a refused statement inside the guarded command
surfaced only as `dependency_unavailable`
([FRIC-9](../friction-log/9-a-failed-guarded-response-command-reports-no-cause.md), logged
for triage). The http-edge move was behavior-preserving, as the existing suites and the
authenticated server's log assertions confirmed.

What remains for later plans: the limiter, the daily cap and the automation check
(`docs/plans/10-bound-public-intake-with-limits-and-a-built-in-automation-check.md`) go
between the body limit and the routes, and must extend `public-grants.sql` for any table
they touch.

Revision 2026-12-16. Added the shipped startup and write dependencies to the role
proof, moved both size limits ahead of lookup and corrected the conformance wiring.


## Context and Orientation

The repository root is the working directory for every command. This plan is the second
child of
[`docs/masterplans/2-serve-landing-pages-public-instruments-behind-an-abuse-resistant-endpoint.md`](../masterplans/2-serve-landing-pages-public-instruments-behind-an-abuse-resistant-endpoint.md)
and starts only when
[`docs/plans/8-accept-one-visitor-submission-as-one-response-on-a-public-instrument.md`](8-accept-one-visitor-submission-as-one-response-on-a-public-instrument.md)
is Complete.

Mondo is a Haskell service on the Keiro runtime, an event-sourcing framework over the Kiroku
event store in PostgreSQL. It has six packages: `mondo-core` (domain), `mondo-api` (route
types, which must not depend on `warp` or `servant-server`), `mondo-server` (HTTP handlers),
`mondo-workers`, `mondo-migrations` and `mondo-client`. Three executables exist:
`mondo-migrate`, `mondo-server` and `mondo-worker`.

What exists when this plan starts, and what this plan uses of it:

- `Mondo.Response.Visitor` in `mondo-core`, from the previous plan. `readPublicForm` returns
  the current form of an instrument that is open, public and attributed, and one refusal
  value for every other case. `submitVisitorResponse` validates a visitor's answers in one
  step and creates one submitted response under a key, once. `parseVisitorKey` accepts a
  key of at least 16 characters. Pass the checked form's public access snapshot and
  tag this key as explicit. Require `MONDO_VISITOR_LOOKUP_KEY` at public startup. A stale access policy must fail the guard.
- `Mondo.Instrument.PublicAccess`: the settings record with `enabled` and `allowedOrigins`,
  which this plan reads, and `Origin` with `parseOrigin`.
- `Mondo.Api.ServiceApi` in `mondo-api/src/Mondo/Api.hs`, the record of authenticated
  routes, and `Mondo.Api.Problem`, the RFC 9457 problem type with its `ProblemCode` enum.
  Existing codes this plan reuses: `invalid_request`, `request_key_conflict`,
  `answer_invalid` (with one item per question in `errors`), `request_too_large`,
  `unsupported_media_type`, `method_not_allowed`, `route_not_found` and
  `dependency_unavailable`.
- `mondo-server/src/Mondo/Server/App.hs`, which builds the WAI application and holds the
  middleware `formatRejections` (turns a rejection from the routing layer into a problem
  document), `bodyLimit` and `protectPrivateResponses`; `Mondo.Server.Boot.serve`, which
  runs Warp with liveness and readiness probes from the `servant-health` library; and
  `Mondo.Server.RequestLog.observeRequests`, which logs the method, a route template, the
  status, the duration and the trace identifiers, and never a client address.
- `Mondo.App.Config.withAppConfig` in `mondo-core`. It requires that every migration is
  applied, connects, and calls `registerProjectionCatalog`, which writes the projection
  catalog to runtime tables. `Mondo.App.Settings` holds the shared settings and reads them
  from `MONDO_*` environment variables through the `settei` library.
- `mondo-migrations/runtime-grants.sql` and `removal-grants.sql`. Each is a `psql` script
  that grants a named role what one kind of process needs. The runtime role has select, insert and update privileges
  on Kiroku tables. The separate removal role handles destructive operations.
- `scripts/check-ports-boundary.sh` and `scripts/CheckPortsBoundary.hs`, which read every
  component of every package, internal libraries included, and fail on a forbidden declared
  dependency.
- `mondo-api`'s executable `mondo-openapi`, which prints the OpenAPI document, the recipes
  `just openapi` and `just openapi-check`, and the `apis` entry for `docs/openapi.json` in
  `mori.dhall`.
- `scripts/http-conformance`, which creates an isolated PostgreSQL cluster, builds the
  executables and calls `tests/api/run-instruments`. That script creates the runtime role,
  starts a trace collector, a webhook receiver, the server and the worker, runs the Hurl
  suites declared in `hurl-workbench.dhall`, and ends with assertions over the logs and
  traces.

The service contract is [`docs/initial-spec.md`](../initial-spec.md). Sections 10, 13 and
17.4 govern this plan. Terms:

- An **origin** is a scheme, a host and an optional port. A browser sends the origin of the
  page that makes a request in the `Origin` header.
- **CORS** is the browser rule that lets a page read a response from another origin only
  when that response names the page's origin in `Access-Control-Allow-Origin`. It is a rule
  for browsers and is not authentication.
- A **preflight** is the `OPTIONS` request a browser sends before a cross-origin `POST`
  with a JSON body, to ask whether the real request is allowed.
- An **internal library** is a second library inside one Cabal package, with its own source
  directory and its own dependency list. Another component names it as
  `mondo-server:public-endpoint`.

Decisions that bind this plan:

- [Keep Mondo packages free of Kikan bindings](../adr/3-keep-mondo-packages-free-of-kikan-bindings.md):
  the six packages and the dependency check this plan extends.
- [Pin the Effectful 2.7 runtime cohort](../adr/5-pin-the-effectful-2-7-runtime-cohort.md)
  and [Separate instrument authority and query projections](../adr/6-separate-instrument-authority-and-query-projections.md):
  how a process gets its store, and why admission reads the authority tables written with
  the command and never a delayed view.
- [Store accepted command receipts with the append](../adr/9-store-accepted-command-receipts-with-the-append.md).
- [Deliver invitation links once](../adr/13-deliver-invitation-links-once.md): the precedent
  for one identical refusal, and for `Cache-Control: no-store` on private responses.

Standards: `mori://shinzui/keiro-runtime-patterns/docs/architecture-service-packages`,
`mori://shinzui/keiro-runtime-patterns/docs/inspection-hosting-and-browser-access` (explicit
origins, and a check on the actual request and not only the preflight),
`mori://shinzui/haskell-jitsurei/docs/api-servant-routes`,
`mori://shinzui/haskell-jitsurei/docs/api-rfc9457-problem-details`,
`mori://shinzui/haskell-jitsurei/docs/api-request-logging` and
`mori://shinzui/haskell-jitsurei/docs/api-hurl-integration-testing`. Resolve each with
`mori path <uri>`. The abuse posture this boundary follows is described in
`mori://shinzui/shomei/okf/capabilities/concepts/CAP-21`.

User-level rules that apply: use `mori` to locate dependency sources, never search `/` or
`/nix/store`, write cross-repository references as `mori://` URIs, use Conventional Commits,
commit on the current branch, and stop a process only by the PID you saved when you started
it. Never use `pkill` or `killall`.


## Plan of Work

**Milestone 1: the restricted role, proved first.** This is the uncertain part, so it comes
before any HTTP code.

Add `mondo-migrations/public-grants.sql`, a `psql` script with the variable `public_role`,
in the form of `runtime-grants.sql`. Start from no privilege and add the narrowest grant
the actual startup and submission path needs. Inspect `Mondo.Postgres.Runner.requireMigrations`
and the migration ledger, catalog checks, the shared instrument lock, revision reads,
receipt lookup and claim, state insertion, fact delivery, outbox and opaque timers.
`claimReceipt` deletes expired rows and `scheduleResponseRetention` reads the new
state and deletes superseded timer targets. Avoid blanket grants for those operations.
Use restricted operations for visitor rows where direct privileges would allow
mutating private data. Include `public-grants.sql` in the migration package's source files.

The role must be refused on `mondo.responses`, `mondo.response_answers`,
`mondo.response_path_steps`, `mondo.response_identity`, `mondo.instrument_drafts`,
`mondo.instruments`, `mondo.invitations`, every `mondo.invitation_*` table and every `mondo.removal_*` table.

An append needs to write the event store, and the event of a visitor's response holds the
answers. Find out from the Kiroku source, located with
`mori registry show shinzui/kiroku --full`, what the append reads and writes. If the role
can append without `SELECT` on the table that holds event payloads, grant no `SELECT`. If it
cannot, try column privileges that exclude the payload column. Exercise the complete guarded cycle, including its history load.
Seed an unrelated invited response and verify that `kiroku.events.data` and
equivalent payload reads are denied. If the cycle needs unrestricted payload
reads, stop at M1 and record the required isolation change for review.

Preserve `withAppConfig` for existing callers. Factor out a shared bootstrap with
a verifying mode that requires the migrations, reads the registered catalog,
compares it with the compiled one, and fails with a clear message when they differ or when
nothing is registered. Retain the `responseViewNeedsReplay` check via a narrow
migration-owned `SECURITY DEFINER` boolean function with a fixed search path,
fully qualified references, no public execute
grant and no row output. Test a row still needing replay and verify the role
cannot read the row. Ship this function with a forward migration. The public process uses the verifying mode. It therefore starts only
after adoption or successful registration by `mondo-server` against the same database, and the README says so.

Add the test suite `mondo-server-public-role`. It migrates a database with
`mondo-migrations:test-support`, creates the role from the script, starts the main
configuration once so that the catalog is registered, opens a second configuration as the
public role in the verifying mode, and then: reads a public form; submits a visitor's
response; confirms as a privileged connection that the response exists; and asserts that
the public connection gets `permission denied` for a `SELECT` on each refused table.

**Milestone 2: libraries, executable, and the dependency check.** In
`mondo-server/mondo-server.cabal` add the internal library `http-edge` with the source
directory `mondo-server/edge`. Move into it what both HTTP processes need and nothing else:
the probe-aware listener now in `Mondo.Server.Boot.serve`, the request log, the rejection
formatting and `problemError` now in `Mondo.Server.App`, and the body limit. Keep each
moved function's behavior. The main library depends on `mondo-server:http-edge` and keeps
everything about tokens, receipts and the authenticated routes.

Add the internal library `public-endpoint` with the source directory
`mondo-server/public` and the modules `Mondo.Public.App`, `Mondo.Public.Boot`,
`Mondo.Public.Config`, `Mondo.Public.Handler` and `Mondo.Public.Headers`. It depends on
`mondo-server:http-edge`, `mondo-core` and `mondo-api`, and not on `mondo-server`. Add the
executable `mondo-public` with the source directory `mondo-server/app-public`, which
depends on `mondo-server:public-endpoint` and `mondo-migrations` (for the startup
migration check), and not on `mondo-server`.

Extend `scripts/CheckPortsBoundary.hs`. The components
`mondo-server:http-edge` and `mondo-server:public-endpoint` and the executable `mondo-public` must not depend on the main
library `mondo-server`, on `mondo-workers` or on `mondo-client`. Pass the component identity into `violation` and inspect
`depLibraries` before the existing same-package exemption. Allow only the required
internal-library edges. Prove the rule by adding
the dependency, seeing the check fail, and removing it.

`Mondo.Public.Config` reads the settings of the public process: `public.port`
(`MONDO_PUBLIC_HTTP_PORT`, default 8081), `public.request-bytes`
(`MONDO_PUBLIC_REQUEST_BYTES`, default 65,536) and `public.fields`
(`MONDO_PUBLIC_FIELD_LIMIT`, default 200). It reads the shared settings the same way the
server does. `Mondo.Public.Boot.runPublic` starts the listener with a 15-second idle
timeout, a bound on total header length, and no `Server` header. The probes answer on the
same listener and return a status and nothing else.

**Milestone 3: the two operations.** Add `mondo-api/src/Mondo/Public/Api.hs` with the route
record `PublicApi`: the health routes, and under `/f/{instrumentId}` a `GET`, a `POST` and
an `OPTIONS`. The instrument segment is text.

The `GET` returns the form document as `application/json`: the instrument's identifier, the
revision number, the consent text, a fixed statement that answers are attributed to this
submission and read by the owner of the form, the retention period in days, and the
questions in authored order, each encoded exactly as a question is encoded in a revision's
definition. It does not include the instrument's title, its owner, its deadline or any
count.

The `POST` takes `application/json` and a required `Idempotency-Key` header:

```json
{
  "revision": 3,
  "answers": [
    {"question": "question_01…", "answer": {"kind": "boolean", "value": true}},
    {"question": "question_01…", "answer": {"kind": "text", "value": "ada@example.com"}}
  ]
}
```

An entry is a question and an answer in the existing `Answer` encoding of
`Mondo.Response.Answer`, whose kinds are `boolean`, `option`, `options`, `scale`, `number`,
`date` and `text`. An entry with `blank` or `clear`, which the invited flow's patch allows,
is refused here. The handler
works in this order, and the order is part of the contract:

1. Buffer at most the configured bytes plus one before lookup. Check declared
   and chunked lengths and return `413 request_too_large` on overflow.
2. Decode the bounded envelope and count answer entries, rejecting more than
   `public.fields` with `400 invalid_request` before lookup. Keep the body available
   for later validation. Avoid eager route decoding that changes refusal order.
3. Parse the instrument and call `readPublicForm`. A malformed identifier and
   an unavailable form get identical `404 form_not_found`. A store failure gets
   `503 dependency_unavailable`.
4. Reject a present, invalid or disallowed `Origin` with `403 origin_not_allowed`.
   Check the submission structure and `parseVisitorKey`, returning `400 invalid_request`
   for malformed input or a missing or invalid key. The next plan moves key
   selection into the automation check, allowing the token to supply it.
5. Call `submitVisitorResponse` with mode `form` and the checked access settings. Map its refusals:
   unavailable to `404 form_not_found`, changed to `409 form_changed` (retryable after
   reading the form again), invalid answers to `422 answer_invalid` with one item per
   question, key conflict to `409 request_key_conflict`.
6. On acceptance, first or replayed, answer `200` with `{"status":"received"}`.

The `OPTIONS` answers a preflight. For an available form and an allowed origin it returns
`204` with `Access-Control-Allow-Origin` set to that origin, `Access-Control-Allow-Methods:
GET, POST`, `Access-Control-Allow-Headers: Content-Type, Idempotency-Key` and
`Access-Control-Max-Age: 600`. For an unavailable form it returns the same `404`. For an
origin that is not allowed it returns `204` with no CORS header.

`Mondo.Public.Headers` is middleware over every response of the process, errors included.
It sets `Cache-Control: no-store`, `X-Content-Type-Options: nosniff` and
`Referrer-Policy: no-referrer`, adds `Vary: Origin`, and removes any `Set-Cookie`. The
handlers add `Access-Control-Allow-Origin` with the request's origin when that origin is
allowed, on `GET`, `POST` and their errors after step 3, so that a page can read a
validation problem. `Access-Control-Allow-Credentials` is never sent, and
`Access-Control-Allow-Origin` is never `*`.

The process has no code that reads the `Cookie` or `Authorization` header, and the request
log does not record them. Give the request log its own route table for this process:
`/f/{instrumentId}` and the probe paths. It records no client address, no `Origin` and no
key. Parameterize `observeRequests` with a route classifier and keep the existing
authenticated table separate. Ignore incoming trace context on the public listener.

Add the problem codes `form_not_found` (404), `form_changed` (409) and `origin_not_allowed`
(403) to `Mondo.Api.Problem`. Make `mondo-openapi` able to print either document, write the
public one to `docs/openapi-public.json`, and make `just openapi`, `just openapi-check` and
every other recipe that names `docs/openapi.json` cover both files. Add the second document
to the `apis` list in `mori.dhall`.

Add handler tests in a suite `mondo-server-public` that runs the WAI application in
process, as `mondo-server-health` does.

**Milestone 4: black-box conformance.** In `tests/api/run-instruments`, create a role for
the public process, apply `public-grants.sql` to it, start `mondo-public` after the server
on a free port with its PID saved to a file, wait for its readiness probe, and stop it by
that PID in the cleanup trap. Make `scripts/http-conformance` build the executable and pass
its path. Add the parameter `public_url` to `hurl-workbench.dhall`, add
`tests/api/public.hurl`, and declare the suite `public`. A Hurl file can set any header, so
the suite plays a page on an allowed origin, a page on another origin, and a caller with no
origin.

In `tests/api/trace-collector.py` allow `public` as a third process and set
`OTEL_EXPORTER_OTLP_HEADERS=x-test-process=public` for it. Pass only its own
`DATABASE_URL`, visitor receipt secrets, telemetry and applicable limits. Keep
operator tokens, removal credentials and webhook secrets out of its environment.
Require a nonempty `public.otlp` with a known public span before checking redaction.
Extend the final assertions of `tests/api/run-instruments` to the public process's log: only
the routes in its table appear, and the distinctive answers used by the suite appear in no
log line and no exported span of any process.

Document in `README.md` how to create the role, run the process, and which variables it
reads, and that it must be published on a hostname of its own. Write the ADR for the public
boundary: the second executable, the internal library, the role and its measured limits,
the one refusal, and the origin rule. Update sections 10, 17.4 and 17.5 of
`docs/initial-spec.md`.


## Concrete Steps

For the role and the startup mode, create the migration before adding the function.

```bash
nix develop -c just new-migration "expose public startup replay readiness"
nix develop -c just migration-plan
nix develop -c cabal test mondo-server:mondo-server-public-role
```

Creating the role by hand against a development database:

```bash
psql "$MONDO_ADMIN_DATABASE_URL" -c "CREATE ROLE mondo_public LOGIN PASSWORD 'dev-only'"
psql "$MONDO_ADMIN_DATABASE_URL" -v public_role=mondo_public -f mondo-migrations/public-grants.sql
```

For the libraries and the check:

```bash
nix develop -c cabal build mondo-server:public-endpoint mondo-server:exe:mondo-public
nix develop -c just ports-boundary-check
```

For the operations and the documents:

```bash
nix develop -c cabal test mondo-server:mondo-server-public
nix develop -c just openapi
nix develop -c just openapi-check
nix develop -c ./scripts/http-conformance
nix develop -c just check
```

By hand, with the server already started once and an instrument made public for the origin
`https://www.example.com`, set the visitor lookup and fingerprint secrets in a
separate shell. Build and run the executable directly so the saved PID is the listener.

```bash
mkdir -p .artifacts
nix develop -c cabal build mondo-server:exe:mondo-public
public_bin=$(nix develop -c cabal list-bin -v0 mondo-server:exe:mondo-public)
DATABASE_URL="$MONDO_PUBLIC_DATABASE_URL" "$public_bin" & echo $! > .artifacts/mondo-public.pid
curl --retry 10 --retry-connrefused -si "http://127.0.0.1:8081/f/$INSTRUMENT" -H 'Origin: https://www.example.com'
```

```text
HTTP/1.1 200 OK
Content-Type: application/json;charset=utf-8
Cache-Control: no-store
X-Content-Type-Options: nosniff
Referrer-Policy: no-referrer
Vary: Origin
Access-Control-Allow-Origin: https://www.example.com
```

```bash
curl -si "http://127.0.0.1:8081/f/instrument_00000000000000000000000000"
kill "$(cat .artifacts/mondo-public.pid)"
```

```text
HTTP/1.1 404 Not Found
Content-Type: application/problem+json
```

Commit after each milestone with a Conventional Commit message and these trailers:

```text
MasterPlan: docs/masterplans/2-serve-landing-pages-public-instruments-behind-an-abuse-resistant-endpoint.md
ExecPlan: docs/plans/9-stand-up-the-isolated-public-endpoint-with-a-json-form-read-and-submission.md
Intention: intention_01ma06vyhjeg8b0wqk3erey3n1
```


## Validation and Acceptance

The plan is accepted when `nix develop -c just check` exits zero, which includes the
conformance run, and these hold.

Isolation:

- `mondo-public` serves `404 route_not_found` for `/instruments`, `/my/invitations`,
  `/results`, `/responses/{id}` and `/operator`, with and without a valid bearer token.
- No response of the process carries `Set-Cookie`. A request that sends a `Cookie` and an
  `Authorization` header gets the same answer, byte for byte, as one that sends neither.
- As the public role, a `SELECT` on each of `mondo.responses`, `mondo.response_answers`,
  `mondo.response_path_steps`, `mondo.response_identity`, `mondo.instrument_drafts` and
  `mondo.invitation_identity` fails with `permission denied`. Check every denied
  table listed in M1 and verify denial of stored event payloads after a successful
  submit and replay. Document the measured privileges.
- `just ports-boundary-check` fails when `public-endpoint` depends on `mondo-server`.
- Missing or mismatched registration, pending migrations and outstanding response
  replay each prevent startup. Starting against the adopted catalog changes no registration.

The two operations, in the `public` suite:

- `GET` of a public open instrument returns the revision, the consent text, the retention
  days and the questions, and not the title. With an allowed `Origin` it carries
  `Access-Control-Allow-Origin` for that origin. With another origin, or none, it does not.
- `POST` from an allowed origin with valid answers returns `200` and
  `{"status":"received"}`. The owner's results over the authenticated API count one more
  response. The webhook receives one fact.
- The same `POST` again returns the same body and creates nothing. The same key with other
  answers is `409 request_key_conflict`.
- An answer outside its domain and a missing required answer return one `422` naming both
  questions, with no answer text in the body.
- A stale `revision` returns `409 form_changed`.
- An unknown identifier, a malformed identifier, a draft, a closed instrument and an
  instrument with public access off return the same status and the same body for `GET`,
  `POST` and `OPTIONS`.
- `POST` with an `Origin` that is not allowed returns `403 origin_not_allowed` and creates
  nothing.
- A body of 65,537 bytes returns `413`. A body with 201 entries returns `400`. Test both against
  unknown IDs and a disconnected store too. Neither performs a lookup or creates
  a receipt, response or fact. Verify the byte limit on chunked input.
- A preflight from an allowed origin returns `204` with the allow headers.
- After the owner turns public access off, the next `GET` and `POST` return the `404`.

The early interaction check is Milestone 1. If a guarded Response command cannot run under
a role narrower than the runtime role, stop, record what Keiro and Kiroku require, and
evaluate a restricted database operation that preserves the same denial tests.
A wider role requires an explicit change to the boundary decision and acceptance
criteria. M1 remains incomplete until the isolation requirement is met.


## Idempotence and Recovery

Apply the readiness function migration once and test that applying the role script twice
leaves identical permissions. Moving modules into
`http-edge` is a refactoring; the existing suites must pass unchanged before any public
module is added, and a commit at that point gives a place to return to. The conformance
script creates and destroys its own database cluster and stops each process by its saved
PID. A process left running after an interrupted run is found with `lsof -i tcp:<port>` and
stopped by PID only after confirming it is the one the script started.


## Interfaces and Dependencies

Prerequisite:
[`docs/plans/8-accept-one-visitor-submission-as-one-response-on-a-public-instrument.md`](8-accept-one-visitor-submission-as-one-response-on-a-public-instrument.md)
is Complete. No new library; `warp`, `wai`, `wai-extra`, `servant-server` and
`servant-health` are already dependencies of `mondo-server`.

What exists after this plan, for the plans that follow:

- The executable `mondo-public`, the internal libraries `mondo-server:http-edge` and
  `mondo-server:public-endpoint`, and the role script `mondo-migrations/public-grants.sql`.
- `Mondo.Public.Api.PublicApi` in `mondo-api`, with the form document and the submission
  body, and `docs/openapi-public.json`.
- `Mondo.Public.Config.PublicSettings` with the port, the body limit and the field limit.
- `Mondo.Public.App.mkPublicApp`, whose middleware order is: request log, response headers,
  rejection formatting, body limit, then the routes. The next plan inserts the rate limiter
  between the body limit and the routes.
- `Mondo.Public.Handler`, whose `POST` handler runs the six steps above. The next plan
  replaces the mandatory header check in step 4 with automation and key selection.
- A verifying bootstrap alongside `Mondo.App.Config.withAppConfig`.
- The Hurl parameter `public_url`, the suite `public`, and a conformance runner that starts
  the authenticated server, worker and public listener on the same migrated database.

The plan
[`docs/plans/10-bound-public-intake-with-limits-and-a-built-in-automation-check.md`](10-bound-public-intake-with-limits-and-a-built-in-automation-check.md)
adds rate limits, the daily cap and the automation check to this boundary. The plan
[`docs/plans/11-serve-the-embeddable-html-form-and-accept-plain-form-posts.md`](11-serve-the-embeddable-html-form-and-accept-plain-form-posts.md)
adds the HTML and form-encoded representations under `/f/{instrumentId}/form`.
