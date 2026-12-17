---
id: 10
slug: bound-public-intake-with-limits-and-a-built-in-automation-check
title: "Bound public intake with limits and a built-in automation check"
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
      note: "Align key selection, receipt races at capacity, reporting and the 4000-attempt drill."
    - model: "claude-opus-5-5"
      harness: "claude-code"
      at: 2026-12-17T01:35:13Z
      mode: "implement"
      note: "Implement rate limits, client keys and the 429 refusal"
  reviews:
    - model: "gpt-6.3-astra"
      harness: "codex-cli"
      at: 2026-12-17T00:05:25Z
      verdict: "approved"
      note: "Admission counts, retry behavior and operational counts have distinct observable checks."
---

# Bound public intake with limits and a built-in automation check

This ExecPlan is a living document. The sections Progress, Surprises & Discoveries,
Decision Log, and Outcomes & Retrospective must be kept up to date as work proceeds.
If durable project context changes, update or create ADRs in docs/adr/ in the same change.
Record friction met while implementing in the friction-log bundle as it occurs (see FRICTION.md).


## Purpose / Big Picture

This plan bounds public intake. The drill distinguishes failed automation from
valid submissions that consume the cap. The public process stays local pending
the MasterPlan's independent review.

Three layers do this. Rate limits held in memory refuse a client that sends too much, before
any database work, with the same answer whether or not the instrument exists. A built-in
automation check, made of a signed form token with a minimum fill time, a decoy field and
optional proof of work, drops submissions that a person did not fill in. A daily cap counted
inside the accepting transaction bounds what one instrument can store and what its owner's
webhook receives, however many addresses the flood comes from, and publishes one fact when
it is reached.

Nothing here asks a visitor for an account, sets a cookie, calls a third party, or stores or
logs a client address. The owner reads hourly counts of what was accepted, refused and
dropped through the authenticated API.

These checks stop careless automation and bound the damage of the rest. A patient attacker
who reads the form, waits and solves the proof of work for each submission still gets
through, at the rate the limits allow and up to the cap. The plan
[`docs/plans/12-discard-visitor-responses-singly-and-in-bulk.md`](12-discard-visitor-responses-singly-and-in-bulk.md)
removes what gets through.


## Progress

- [x] M1: A client over its rate gets `429` with `Retry-After`, identical for an instrument
      that exists and one that does not, and gets it while the database is unreachable. The
      client key follows the trusted-proxy rule, and the limiter's memory is bounded.
      (2026-12-17: `mondo-server-public` drives a limiter with a controlled clock: six
      submissions then `429 rate_limited` with `Retry-After: 10`, byte-identical for a
      well-formed unknown identifier and a public form; ten seconds admit one more; reads
      and probes keep their own budget. A stub application behind the limiter is called
      six times for seven requests. With the database refusing connections a drained client
      still gets `429`. The client-key cases (untrusted peer, rightmost untrusted hop,
      proxies only, malformed, ports, `Forwarded` ignored, one `/64`, IPv4-mapped) and
      200,000 distinct keys holding at most 100,000 buckets with a shared overflow bucket
      pass, as does the process-wide limit of 20. `tests/api/public-acceptance.py` shows
      the same `429` black-box.)
- [x] M2: The form document carries a signed token. Unless plain posts are enabled
      for the requesting origin, a submission is accepted only with a
      token that is authentic, current and old enough, an empty decoy field, and correct
      proof of work when the instrument requires it. Each failure has the outcome listed
      under Validation and Acceptance.
      (2026-12-17: `mondo-server-public` shows no token `400 form_token_required`, a
      forged, aged, future or other-form token `409 form_expired`, a token of revision 1
      with revision 2 `409 form_changed`; a token sent too soon, a filled decoy and
      missing or wrong proof of work answer `{"status":"received"}` and store nothing; a
      found counter is stored; a token signed with the previous key is accepted after a
      rotation; the window edges hold to the millisecond (1,999 ms dropped, 2,000 ms
      accepted, 5,000 ms in the future tolerated, 5,001 ms expired, 7,200,000 ms
      accepted, 7,200,001 ms expired); with plain posts on, an allowed origin with a key
      is stored and the same post without an origin or a key is refused. The `public`
      Hurl suite fetches and ages tokens, reuses one for the replay and the conflict,
      and shows a drop leaves the owner's count unchanged. `docs/openapi-public.json`
      is regenerated.)
- [x] M3: Accepted visitor responses for one instrument in one UTC day never exceed its cap
      under concurrency, and the submission that fills the cap publishes one
      `instrument.intake_limit_reached` fact.
      (2026-12-17: `mondo-server-visitor` sends fifty concurrent submissions under a cap
      of ten: ten responses, ten receipts, ten counted, forty `VisitorCapReached` with a
      delay to midnight, one limit fact. At the full cap a replay returns its response
      and other answers under an admitted key are a conflict. Raising the cap to 12
      admits two and saves a second fact; lowering it to 5 admits nothing; fifty
      accepted yesterday leave today open. A trigger that fails the limit fact's insert
      makes the submission fail with no response, receipt, count or fact, and the same
      submission succeeds once the trigger is gone. `mondo-server-public` shows a full
      cap as `429 rate_limited` with `Retry-After` and ten identical retries racing for
      the last slot all received with one admission. `mondo-server-public-role` shows the
      role cannot delete, truncate or re-key a count. `just keiro-diff` classifies the
      contract event as additive and replay-neutral; `keiro-conformance`, migrations,
      removal and conformance pass.)
- [x] M4: Hourly counts by outcome are flushed at a bounded rate and read by the owner at
      `GET /instruments/{instrumentId}/intake`.
      (2026-12-17: `mondo-server-public` sends a read, a preflight, three token reads, an
      acceptance, a replay, a decoy drop, a tokenless post, a foreign origin, invalid
      answers, six token refusals and one rate refusal from a drained client, and a
      post to an unknown identifier; one flush stores exactly
      `accepted=1,dropped_decoy=1,invalid_answers=1,read=5,refused_origin=1,refused_rate=1,refused_token=7,replayed=1`
      with the acceptance from the guard, nothing for the unknown identifier, and later
      reads merged into the same rows. The owner reads the counts over HTTP; a range over
      31 days or ending before it starts is `400`; another person gets
      `MissingInstrument`; the typed client's agent read runs in conformance. A
      thousand-and-first instrument is not buffered. `discloseIntake` with a minimum
      group of five hides a small total, hourly accepted counts and replays while any
      hour is small, and keeps other outcomes. `mondo-server-visitor` prunes 1,500 old
      rows as 1,000 then 501 and keeps the edge day and today.)
- [x] M5: The four-thousand-submission drill passes inside `scripts/http-conformance`, the
      `intake` Hurl suite passes, and the ADRs and README are written.
      (2026-12-17: `nix develop -c just check` exits 0; its conformance run,
      `.artifacts/http-conformance/run.eviztN`, has `PASS  intake` and the drill's
      `intake-drill.json`: of 4,000 submissions, 3,947 were `429`, 20 were
      `400 form_token_required` and 33 were received. Stored outcomes are
      `refused_rate=3842`, `refused_cap=105`, `accepted=25`, `refused_token=20` and
      `dropped_too_fast=8`. That makes 4,000, with one row per hour and outcome. There
      are 25 visitor responses and 25 receipts. The webhook received 25 distinct
      `response.submitted` facts, none with a subject, and one
      `instrument.intake_limit_reached` with cap 25 and today's date. Another owner's
      report read is `404`. A new client's submission to a second form is accepted.
      After the public process is stopped before its next flush and started again, the
      accepted count is still 25 and a new valid submission is `429`. No log or OTLP
      file contains `203.0.113.`, any issued token or the answer marker. ADR-23 and
      ADR-24, the README and sections 10, 12 and 16 of the specification are written.)


## Surprises & Discoveries

- 2026-12-17: The fifty-way test passes with `lockIntake` removed. Keiro runs the guard
  after the tentative append, while Kiroku's store-wide append lock is held (see the
  comment on `runDomainCommandWithCatalogProjectionsGuarded` in
  `keiro/src/Keiro/Projection.hs` of `mori://shinzui/keiro`), so every guarded append in
  the store is already serialized and the day's sum, read after that lock under READ
  COMMITTED, is exact. The per-instrument advisory lock is kept as the plan prescribes:
  it is uncontended, always taken after the store lock so it cannot deadlock, and keeps
  the cap correct if the store lock is ever narrowed. The test cannot detect its removal.

- 2026-12-17: In the drill the limiter, not the automation check, refuses almost every
  submission: 3,842 of 4,000 never reach a lookup. At twenty submissions a second for
  the whole process, a flood spends the global budget and real visitors share the
  remainder until it refills. The cap was still reached, because 130 valid attempts got
  through. A fresh token sent at once with the decoy filled is dropped as too fast,
  because the time check runs before the decoy check, so `dropped_decoy` stays zero in
  the drill while `mondo-server-public` covers it directly.

- 2026-12-17: `instrument_00000000000000000000000000` does not parse as an instrument
  identifier, so a request for it never reaches the store. The checks that must prove "no
  lookup" or "same answer whether or not the instrument exists" use the well-formed
  `instrument_01h455vb4pex5vsknk084sn0zz` instead.

A token can outlive a removed response. The visitor receipt must retain its spent
key through expiry. The existing API result union also lacks a 429 alternative.


## Decision Log

- Decision: The outcome of a request is reported by the handler into a per-request vault
  cell and recorded by a middleware between the response headers and rejection
  formatting, which falls back to the status for answers given before the handler (the
  limiter's `429`, the body limit's `413`, a missing form's `404`). A `404` and a `503`
  are `unavailable`; a `413`, a malformed envelope and a missing structure are
  `invalid_request`; `form_changed` and `request_key_conflict` are `refused_token` as
  the plan's table says.
  Rationale: A drop is answered like an acceptance, so only the handler knows the
  outcome, while refusals in middleware never reach it.
  Date: 2026-12-17

- Decision: The report's hourly accepted counts and replays appear only when every
  hour's accepted count is zero or at least the minimum group size; the range total is
  disclosed on its own; other outcomes are always shown.
  Rationale: A disclosed total and all but one disclosed hour would reveal the last;
  a replay shows that an hour had a response. Drops and refusals say nothing about
  responses.
  Date: 2026-12-17

- Decision: A full cap is thrown from the handler as a complete `429` problem with
  `Retry-After`, rather than added to the route's `Result` union. Under the intake lock
  the guard rechecks the receipt before the cap, so a retry of an admitted submission is
  answered `200` and a spent or conflicting key `409` even at a full cap.
  Rationale: The cap refusal is the only one with its own header, and it shares the
  limiter's documented `429` response.
  Date: 2026-12-17

- Decision: The token holds its time of issue in milliseconds, not seconds, and a token
  dated up to five seconds ahead of the verifying process's clock is accepted (and,
  being younger than the minimum, dropped if sent at once).
  Rationale: In whole seconds a one-second minimum admitted a token posted a few
  milliseconds after a read that straddled a second boundary, which made the minimum
  meaningless at small values and the Hurl case flaky. Replicas behind one hostname
  have slightly different clocks; refusing a token a replica issued a moment "in the
  future" would send real visitors back to reread the form.
  Date: 2026-12-17

- Decision: With a valid token, `Idempotency-Key` is ignored and the nonce is the key.
  A decoy value that is not a string counts as filled. A JSON body that passes the
  tokenless rule without a key is `400 invalid_request`; only the HTML post of
  `docs/plans/11-serve-the-embeddable-html-form-and-accept-plain-form-posts.md` may
  derive its key after validation (`DeriveAfterValidation`).
  Rationale: The plan's step 4 and step 7; a script that fills the decoy with a number
  is still a script.
  Date: 2026-12-17

- Decision: The conformance runner starts `mondo-public` with a one-second minimum fill
  time and a maximum token age of 3,600 seconds.
  Rationale: The runner's receipt window is two hours, and the validator refuses a
  maximum age that is not shorter, so the default of 7,200 would stop the process; a
  one-second minimum keeps the suites quick while still exercising the drop.
  Date: 2026-12-17

- Decision: The sweep of refilled buckets runs inside the request that finds 30 seconds
  have passed, not on a timer thread. Overflow is one bucket per class. A submission is
  admitted only when both its client and the process have a token, and neither is spent
  otherwise.
  Rationale: Removing a full bucket is unobservable, so a lazy sweep keeps the same
  semantics without a thread to supervise; an idle process creates no buckets to remove.
  Date: 2026-12-17

- Decision: The conformance runner's public process trusts `127.0.0.1/32`, and every
  request of the `public` suite and `tests/api/public-acceptance.py` names its own client
  in `X-Forwarded-For`.
  Rationale: The suites send more than six submissions from one socket peer; giving each
  case its own budget keeps the default limits under test instead of raising them.
  Date: 2026-12-17

- Decision (owner-approved on 2026-12-16): The automation check is built in. No third-party
  challenge service is called.
  Rationale: It costs a visitor no cookie, no account and no disclosure to another company.
  Date: 2026-12-16

- Decision (provisional): A submission that fails a behavioral check is answered exactly as
  an accepted one. The behavioral checks are the decoy field, the minimum fill time and the
  proof of work. A token that is missing, not authentic, expired or for another revision
  gets a refusal that a page can act on by reading the form again.
  Rationale: A distinct refusal tells an automated sender which check to defeat. A token
  problem is different: a real visitor meets an expired form, and a key rotated without its
  predecessor must fail loudly and not swallow every real submission.
  Date: 2026-12-16

- Decision: The token's nonce is the request key. One token admits one response.
  Rationale: The page needs to send only the token. A second submission of the same token
  with the same answers is a replay, and with other answers a conflict.
  Date: 2026-12-16

- Decision: Rate limits are held in memory in each process. The daily cap is in PostgreSQL.
  Rationale: A refusal must cost no database work, so the limiter cannot use the database.
  A count that bounds storage must survive a restart and hold across replicas, so the cap
  must. `mori://shinzui/shomei/okf/capabilities/concepts/CAP-21` makes the first choice for
  the same reason.
  Date: 2026-12-16

- Decision: The cap counts acceptances from a counter that a discard does not decrease.
  Rationale: The cap also bounds webhook deliveries in a day. If discarding spam freed
  room, a flood could be let in again the same day.
  Date: 2026-12-16

- Decision: A client address is trusted from `X-Forwarded-For` only when the socket peer is
  in a configured list of proxy networks, and then the rightmost address that is not a
  trusted proxy is taken. The list is empty by default.
  Rationale: `mori://shinzui/shomei/okf/adrs/concepts/ADR-15`. A header any client can set
  is otherwise a way to choose one's own rate-limit bucket.
  Date: 2026-12-16

- Decision: Refusals and drops are counted in memory and written as aggregated hourly rows,
  at most one statement per flush interval, and only for instruments that are public.
  Rationale: Writing one row per refused request would let a flood write to the database,
  which the limits exist to prevent.
  Date: 2026-12-16

- Decision (provisional, part of open decision 2 of the specification): Defaults are six
  submissions and sixty reads a minute for one client, twenty submissions a second for the
  process, a token valid from two seconds to two hours after issue, proof of work of 16
  bits when an instrument requires it, and 1,000 acceptances for one instrument in one UTC
  day.
  Rationale: Some bound must exist before the first unauthenticated route is exposed. All
  are configuration.
  Date: 2026-12-16


## Outcomes & Retrospective

2026-12-17: Complete. A public form is now bounded at three layers. Per-process limits
refuse a flood before any lookup and keep answering while PostgreSQL is down. A signed,
single-use token with a decoy field, a minimum fill time and optional proof of work drops
casual scripts silently and refuses token problems so pages can recover. A durable daily
cap counted inside the guarded append holds across restarts and replicas and announces
itself with `instrument.intake_limit_reached`. Owners read hourly counts of every outcome
at `GET /instruments/{instrumentId}/intake`. ADR-23 and ADR-24 record the two durable
decisions.

The main lesson: the guarded append is already serialized store-wide, so the advisory
lock cannot be shown to matter by any test here (Surprises). Should Kiroku ever narrow
its append lock, the fifty-way cap test is the one to rerun. The limiter's global budget,
not the automation check, carries the load in a flood. Its default of twenty submissions
a second is the value most worth revisiting when the first real instrument runs.

Friction: none was recorded under this plan. Its one migration again needed a
hand-written file and manifest line, the workaround of FRIC-7 in `docs/friction-log/`
(logged under EP-1 and still `logged`); the MasterPlan records the recurrence.

Revision 2026-12-16. Reconciled key selection with both encodings, ordered retry
and cap checks, and separated durable admission from best-effort reporting.


## Context and Orientation

The repository root is the working directory for every command. This plan is the third child
of
[`docs/masterplans/2-serve-landing-pages-public-instruments-behind-an-abuse-resistant-endpoint.md`](../masterplans/2-serve-landing-pages-public-instruments-behind-an-abuse-resistant-endpoint.md)
and starts only when
[`docs/plans/9-stand-up-the-isolated-public-endpoint-with-a-json-form-read-and-submission.md`](9-stand-up-the-isolated-public-endpoint-with-a-json-form-read-and-submission.md)
is Complete.

Mondo is a Haskell service on the Keiro runtime, an event-sourcing framework over the Kiroku
event store in PostgreSQL. Its packages are `mondo-core` (domain), `mondo-api` (route
types), `mondo-server` (HTTP), `mondo-workers`, `mondo-migrations` and `mondo-client`.

What exists when this plan starts, and what this plan uses of it:

- The executable `mondo-public`, built from the internal library
  `mondo-server:public-endpoint` (source directory `mondo-server/public`, modules under
  `Mondo.Public`). `Mondo.Public.App.mkPublicApp` applies middleware in this order: request
  log, response headers, rejection formatting, body limit, then the routes.
  `Mondo.Public.Config.PublicSettings` holds the port, the body limit and the field limit.
- The routes `GET`, `POST` and `OPTIONS /f/{instrumentId}` in `Mondo.Public.Api` in
  `mondo-api`, and `docs/openapi-public.json`. The `POST` handler in
  `Mondo.Public.Handler` bounds the bytes and field count before lookup, checks
  availability and origin, validates the key and submits. A successful reply
  carries `{"status":"received"}`.
- `Mondo.Response.Visitor` in `mondo-core`: `readPublicForm` and `submitVisitorResponse`.
  The second runs the command `SubmitVisitorResponse` with a *guard*, a check inside the
  transaction that appends the event. The guard reads the instrument's state row under a
  shared lock, compares the access snapshot, claims the receipt and saves the fact.
  The live authority writer schedules retention inside that same transaction.
- `Mondo.Instrument.PublicAccess.PublicAccess`, the owner's settings for a public
  instrument. This plan reads `plainPost`, `proofOfWork` and `dailyCap`.
- `Mondo.Receipt`: a *receipt* records that a command was accepted under a key, so that a
  retry returns the first result. A visitor's receipt has the actor `VisitorActor` and is
  scoped to the instrument. Receipts expire after `receiptHours`, 24 by default.
- `mondo.response_state`, with the flag `visitor` on a visitor's response.
- `Mondo.Integration.Producer` and the contract for channel `mondo.v1` in
  `domain/mondo/contract.keiro`. A *fact* is a public event delivered to the operator's
  signed webhook. It is saved in `mondo.fact_deliveries` in the transaction that causes it.
- `Mondo.Removal.removalDrops` and `removalExemptions`. A test requires every table of the
  `mondo` schema to be named in one of them.
- `mondo-migrations/public-grants.sql` and `runtime-grants.sql`, the role scripts.
- `Mondo.App.Settings` with its validators, read through the `settei` library, and the
  Keiro metrics in `AppConfig.metrics`. Retain the meter from `getMeter` in
  `Mondo.App.Config` to create a separate request counter.
- `scripts/http-conformance` and `tests/api/run-instruments`, which run the service processes
  against one isolated database, the Hurl suite `public`, and the Python acceptance scripts
  beside it such as `tests/api/results-acceptance.py`.

The service contract is [`docs/initial-spec.md`](../initial-spec.md). Section 10 governs
this plan: limits on rate, size and number of fields apply before any storage; a refused
submission creates nothing; a caller over the limit gets the same refusal whether or not
the instrument exists; a submission that fails the automation check is dropped and counted
and becomes no response and no fact. Terms:

- A **client key** is what the limiter counts by: an IPv4 address, or the first 64 bits of
  an IPv6 address. It exists only in the memory of the public process.
- A **token bucket** allows a burst up to its capacity and refills at a steady rate. A
  request takes one token, and is refused when none is left.
- A **form token** is a signed value issued with the form. It names the instrument and the
  revision and holds the time of issue and a random nonce.
- A **decoy field** is a field a person does not see and so leaves empty.
- **Proof of work** is a small computation the browser must finish before it submits. It is
  cheap to verify and makes each submission cost the sender some processor time.
- **Dropped** means discarded without storing anything, while the caller is told the
  submission was received.

Decisions that bind this plan:

- [Store accepted command receipts with the append](../adr/9-store-accepted-command-receipts-with-the-append.md).
- [Proposed visitor retry rule](../adr/18-prevent-visitor-replays-after-removal.md).
  Test live and spent receipt keys through the token's lifetime.
- [Deliver committed facts through a signed webhook](../adr/11-deliver-committed-facts-through-a-signed-webhook.md).
- [Deliver invitation links once](../adr/13-deliver-invitation-links-once.md), for the
  keyring pattern: a current key and previous keys that still verify.
- The public boundary ADR written by the previous plan, for the order of checks and the
  database role.

Prior art in a sibling repository: Shomei's limiter and proxy handling, in
`shomei-server/src/Shomei/Server/Middleware/RateLimit.hs` and `TrustedProxy.hs` of the
project `mori://shinzui/shomei` (an artifact-level URI for a source file is pending), with
the decisions `mori://shinzui/shomei/okf/adrs/concepts/ADR-15` and
`mori://shinzui/shomei/okf/adrs/concepts/ADR-5`. Read them with `mori path` before
Milestone 1. Adapt the approach; the two services do not share code. Read
`mori://shinzui/keiro-runtime-patterns/docs/keiro-evolution-and-rollout` before adding an
event to the contract and
`mori://shinzui/keiro-runtime-patterns/docs/config-settei-service-standard` before adding
settings. The scenario this plan must survive is in
`mori://shinzui/kikan/okf/use-cases/concepts/UC-53`.

A rule from the MasterPlan binds every step: a token, a receipt, a counter, a log line, a
span and a JSON problem document carry no answer and no client address.

User-level rules that apply: use `mori` to locate dependency sources, never search `/` or
`/nix/store`, write cross-repository references as `mori://` URIs, use Conventional Commits,
commit on the current branch, and stop a process only by the PID you saved when you started
it.


## Plan of Work

**Milestone 1: client key and rate limits.** Add `Mondo.Public.ClientKey`. `clientKey`
takes the trusted networks, the socket peer and the request headers. When the peer is not
in a trusted network, the key is the peer. When it is, read `X-Forwarded-For` from right to
left and take the first address that is not in a trusted network; if every address is
trusted or the header is absent or malformed, the key is the peer. `Forwarded` and
`X-Real-IP` are ignored. An IPv4-mapped IPv6 address is treated as IPv4. An IPv6 key is the
address's first 64 bits. Use the `iproute` library for addresses and networks; confirm it
resolves under the index state pinned in `cabal.project`.

Add `Mondo.Public.RateLimit`. A limiter holds a map from client key and class to a bucket,
in STM, and one global bucket. The classes are `read` (for `GET` and `OPTIONS`) and `submit`
(for `POST`). A request takes a token from its client's bucket for its class, and a `POST`
also takes one from the global bucket. The map has a maximum size. A sweep every 30 seconds
removes buckets that have refilled completely. When the map is full, a client with no
bucket shares a fixed overflow bucket for its class, with the same refill rate as a
client. Keep the global submission limit too. Reads always have a limit.

Insert the limiter as middleware between the body limit and the routes. It exempts the
probe paths. A refusal is `429 rate_limited` as a problem document, marked retryable, with
`Retry-After` in whole seconds. The middleware reads nothing but the peer, the headers and
the method, so its answer cannot depend on the instrument. Add the problem code to
`Mondo.Api.Problem`. Define a public 429 response with `Retry-After` in the
route contract for both limiter and cap failures. The existing `resultWithProblems`
falls through to `Failed` for 429. Test the wire status and both OpenAPI documents.

Add the settings to `Mondo.Public.Config`: `public.trusted-proxies`
(`MONDO_PUBLIC_TRUSTED_PROXIES`, a comma-separated list of networks, default empty),
`public.rate.client-submissions-per-minute` (6), `public.rate.client-reads-per-minute` (60),
`public.rate.global-submissions-per-second` (20) and `public.rate.tracked-clients`
(100,000). A network that does not parse stops the process at startup.

The early check of this milestone: build the application with a store that cannot connect,
pre-drain a bucket with a controlled clock and assert `429` with zero calls to a
counting store stub. Repeat with the database unavailable after successful startup.

**Milestone 2: the automation check.** Add `Mondo.Public.FormToken`. A token is the
base64url encoding of a payload and an HMAC-SHA256 signature over it. The payload holds a
format version, the instrument, the revision, the time of issue in seconds and a 128-bit
random nonce. `issueToken` signs with the current key. `verifyToken` accepts a signature
made with the current key or any previous key, compares in constant time, and returns the
payload or the reason: malformed or not authentic. Use `crypton`, already a dependency.

Settings: `public.form-token-key` (`MONDO_PUBLIC_FORM_TOKEN_KEY`, required, at least 32
bytes), `public.previous-form-token-keys`, `public.form-token-minimum-seconds` (2),
`public.form-token-maximum-seconds` (7,200) and `public.proof-of-work-bits` (16, between 8
and 24). Validators: the minimum is below the maximum, and the maximum is below the receipt
window, `receiptHours` times 3,600. Without the last rule a token could be replayed after
its receipt had expired and create a second response.

The form document gains `token`, `minimumFillSeconds`, `expiresAt`, `decoyField` (the fixed
name `website`) and, when the instrument requires it, `work` with the algorithm name and
the number of bits. The submission body gains `token`, `website` and `work`.

Add `Mondo.Public.Automation.checkSubmission`. It is a pure function of the settings, the
current time, the form and the submission, and returns one verdict. Replace the previous mandatory key
header check. After counting fields, lookup and origin validation, extract only
the envelope and automation inputs before answer validation. Keep `revision`
required and compare it with the token and current form before accepting.

1. No token. If the instrument has `plainPost` on, the request has an `Origin` header, and
   that origin is explicitly allowed by the owner, continue at step 5. Otherwise
   refuse with `400 form_token_required`. On a pass, JSON requires an explicit
   `Idempotency-Key` accepted by `parseVisitorKey`. Tokenless HTML alone can
   defer key derivation until after answer normalization.
2. The token is malformed or not authentic, or names another instrument: refuse with
   `409 form_expired`.
3. A future timestamp or a token past the maximum age: `409 form_expired`. It names another revision than
   the current one: `409 form_changed`.
4. Drop a token younger than the minimum. For a valid token use its nonce as the
   key and ignore any supplied key.
5. The decoy field is present and not empty: drop.
6. The instrument requires proof of work, and `work` is missing or wrong: drop. The work is
   a decimal counter such that the SHA-256 digest of the token, a colon and the counter
   begins with the required number of zero bits. A plain post has no token to work on,
   which is why `validatePublicAccess` in `mondo-core` already refuses an instrument with
   both `plainPost` and `proofOfWork` on.
7. Return the token key, a validated explicit key, or `DeriveAfterValidation`
   for a tokenless HTML post with no key. Reject an invalid explicit key or a
   missing tokenless JSON key with `400 invalid_request`.

A drop answers `200` with `{"status":"received"}`, the same bytes as an acceptance, runs no
answer validation and calls no command. The two `409` refusals are marked retryable. Add
`form_expired` and `form_token_required` to `Mondo.Api.Problem`. Regenerate
`docs/openapi-public.json`. Update `tests/api/public.hurl` to fetch and age
tokens, reuse a token for retry and conflict, and isolate rate budgets per
case. Compare the stable GET fields when testing ignored credentials since
the token changes on every read.

**Milestone 3: the daily cap and its fact.** Add a migration for
`mondo.public_intake_counts`: the instrument, the hour as a timestamp, an outcome, and a
count, with the three first columns as primary key and a check on the outcome. The outcomes
are `accepted`, `replayed`, `invalid_answers`, `dropped_decoy`, `dropped_too_fast`,
`dropped_work`, `refused_token`, `refused_origin`, `refused_rate`, `refused_cap`, `invalid_request`, `unavailable` and `read`.
Use the submission refusal categories only for POSTs. Grant only the counter operations needed for updates in `public-grants.sql`.
Let the runtime role read and increment counts for core submissions and prune old rows
in the worker. Cover insert, update and the worker's bounded delete. Restrict pruning to completed days. Rerun the public role suite. Add the table to
`removalExemptions` in `Mondo.Removal` with the reason that it names an instrument and an
hour and no respondent.

Add `Mondo.Response.Intake.admitWithinCap` in `mondo-core`. In the existing
guard, after verifying locked authority, take a transaction advisory lock scoped
to the instrument. Recheck the receipt under that lock before checking capacity.
Roll back competing attempts and reread the winner, including at a full cap.
A spent key conflicts. For a new key, read the database clock after lock acquisition
and sum today's UTC `accepted` rows in a subsequent statement. Use the cap from
locked authority. Refuse at or above the cap without writing a receipt. Return
`429 rate_limited` and seconds until the next UTC midnight.

Otherwise claim the receipt and increment the current UTC hour exactly once.
Only a new acceptance can fill the cap. Roll back counts and both facts with
the whole append on any failure. A lowered cap blocks further admission while
the existing total meets or exceeds it. Raising the cap permits another alert
when the higher threshold is reached. Removal never changes the total.

In `domain/mondo/contract.keiro` add the event `IntakeLimitReached` with the event
identifier, the time, the instrument, the UTC date and the cap, published as
`instrument.intake_limit_reached`. Add `prepareIntakeLimitReached` to
`Mondo.Integration.Producer`, extend `wireKind` and `parsePublicFact`, and
enqueue it in the guard when `admitWithinCap` reports that
the cap was just filled. Add the contract fixture
`tests/contracts/instrument-intake-limit-reached-v1.json`. The fact carries no answer and
names no person.

**Milestone 4: counts and the owner's report.** Add `Mondo.Public.Counters`. It holds a
bounded map keyed by UTC request hour, syntactically valid instrument ID and
outcome, with at most 1,000 distinct instruments per interval. Record exactly
one outcome per request across both representations. Group reads and
preflights, including limited ones, under `read` for storage. Distinguish
read refusals in process metrics. Only submissions use `refused_rate`.
Record successful first acceptances only in the guard. Buffer other outcomes
in memory, including rate refusals, without doing a lookup for a refusal.
Every ten seconds merge a batch in one statement for IDs with public access
enabled and drop the rest. Drop overflow and failed batches with an aggregate
loss metric. Prune rows older than `public.intake-count-days` (90) in bounded
worker batches. Reject a setting below one day. Keep current-day counts intact.

Record the same outcomes on an OpenTelemetry counter named `mondo.public.requests` with the
attributes `operation` and `outcome` and no instrument attribute.

Add the authenticated route `GET /instruments/{instrumentId}/intake` with the query
parameters `from` and `to`, at most 31 days apart. It needs the `ReadResults` permission,
so the owner and an agent acting for the owner may read it. Return counts by UTC hour. Apply `Mondo.Results.Policy.disclosedCount` to
accepted totals and omit any breakdown that would reveal a suppressed count.
Use minimum group size one in the drill and test suppression separately. Put the reader in `mondo-core`, the route
type in `mondo-api`, and the handler in the main `mondo-server` library. Extend client and route logging.
Regenerate
`docs/openapi.json`.

**Milestone 5: the drill and the record.** Add `tests/api/intake.hurl`, declared as the
suite `intake`, for the single-request cases. Add `tests/api/intake-drill.py`, run by
`tests/api/run-instruments`. The runner starts `mondo-public` for the drill with
`127.0.0.1/32` as a trusted proxy, so that the script can stand for many clients by setting
`X-Forwarded-For` to addresses in `203.0.113.0/24`, and with a minimum fill time of one
second. The script sets a daily cap of 25 on one instrument and sends 4,000 submissions in
four groups: with no token; with a fresh token sent at once and the decoy filled; from one
address, with valid tokens, as fast as it can; and from 200 addresses with valid tokens that
have waited. Keep plain posts off. Pace the final group after bucket refill
so at least 25 distinct valid attempts reach the guard. Run within one UTC day.
Use a dedicated process or reset the buckets between unrelated suites. Wait for
the final counter flush and delivery before comparing totals. Its assertions are listed under Validation and Acceptance.

Write two ADRs: the built-in automation check with what each failure is told and what the
checks cost a visitor's privacy; and the daily cap with its fact. Document every setting in
`README.md`, with a warning that behind a reverse proxy an empty trusted-proxy list makes
every visitor share one bucket. Update sections 10, 12 and 16 of `docs/initial-spec.md`.


## Concrete Steps

For the limiter and the token:

```bash
nix develop -c cabal test mondo-server:mondo-server-public
```

For the cap, create the migration and fill it in before checking the plan.

```bash
nix develop -c just new-migration "count public intake by hour"
nix develop -c just migration-plan
nix develop -c just keiro-check
nix develop -c just keiro-scaffold
nix develop -c just keiro-diff
nix develop -c just keiro-conformance
nix develop -c cabal test mondo-server:mondo-server-public-role
nix develop -c cabal test mondo-server:mondo-server-visitor
nix develop -c cabal test mondo-workers:mondo-workers-removal
```

For the whole plan:

```bash
nix develop -c just openapi
nix develop -c ./scripts/http-conformance
nix develop -c just check
```

By hand against a running public process, seven submissions in a row from one client:

```bash
for i in 1 2 3 4 5 6 7; do
  curl -s -o /dev/null -w '%{http_code} ' -X POST "http://127.0.0.1:8081/f/$INSTRUMENT" \
    -H 'Content-Type: application/json' -d '{"revision":1,"answers":[]}'
done; echo
```

```text
400 400 400 400 400 400 429
```

After a full refill, the same loop against an identifier that does not exist prints `404` six times and then
`429`. The seventh response is the same in both runs:

```text
HTTP/1.1 429 Too Many Requests
Content-Type: application/problem+json
Retry-After: 10
```

Commit after each milestone with a Conventional Commit message and these trailers:

```text
MasterPlan: docs/masterplans/2-serve-landing-pages-public-instruments-behind-an-abuse-resistant-endpoint.md
ExecPlan: docs/plans/10-bound-public-intake-with-limits-and-a-built-in-automation-check.md
Intention: intention_01ma06vyhjeg8b0wqk3erey3n1
```


## Validation and Acceptance

The plan is accepted when `nix develop -c just check` exits zero, which includes the
conformance run with the drill, and these hold.

Rate limits:

- The seventh immediate submission from a full bucket from one client gets `429 rate_limited` with
  `Retry-After`. The status, the headers other than `Date` and the body are the same for an
  instrument that exists and one that does not.
- The limiter answers `429` when PostgreSQL is unreachable.
- With no trusted proxy configured, a request that sets `X-Forwarded-For` is counted by its
  socket peer. With the peer trusted, the rightmost untrusted address is used, and a header
  that names only trusted addresses falls back to the peer.
- Two IPv6 addresses in one `/64` share a bucket.
- After 200,000 distinct client keys, the map holds no more than its maximum, and a new
  client shares the bounded overflow bucket for each class.

Automation check, where "received" means `200 {"status":"received"}` and "nothing stored"
means no response, no receipt and no fact:

| Submission | Answer | Stored | Counted as |
|---|---|---|---|
| Valid token, waited, decoy empty, valid answers | received | one response | `accepted` |
| The same token and answers again | received | nothing more | `replayed` |
| The same token, other answers | `409 request_key_conflict` | nothing more | `refused_token` |
| Token sent sooner than the minimum | received | nothing | `dropped_too_fast` |
| Decoy field filled | received | nothing | `dropped_decoy` |
| Proof of work required and wrong or missing | received | nothing | `dropped_work` |
| Signature altered, or a token for another instrument | `409 form_expired` | nothing | `refused_token` |
| Token older than the maximum | `409 form_expired` | nothing | `refused_token` |
| Token for the previous revision | `409 form_changed` | nothing | `refused_token` |
| Token signed with a previous key that is still configured | received | one response | `accepted` |
| No token, plain posts off | `400 form_token_required` | nothing | `refused_token` |
| No token, plain posts on, allowed `Origin`, key header | received | one response | `accepted` |
| No token, plain posts on, no `Origin` | `400 form_token_required` | nothing | `refused_token` |
| Valid token, invalid answers | `422 answer_invalid` | nothing | `invalid_answers` |

Also reject a mismatch between body and signed revision as `409 form_changed`.
A tokenless JSON request from an allowed origin without a valid key gets 400 even
with plain posts enabled. Token-bearing JSON works without the header.

The process refuses to start when the token key is missing or shorter than 32 bytes, and
when the token's maximum age is not below the receipt window.

Order of checks, each shown by which refusal wins:

- An oversized body from a client over its rate gets `413`.
- A client over its rate posting to an unknown instrument gets `429`, not `404`.
- A post from an origin that is not allowed, with a filled decoy field, gets `403`.
- A post with a filled decoy field and invalid answers gets "received".

Daily cap:

- With a cap of 10 and fifty concurrent valid submissions through the core, exactly
  ten responses exist, forty hit the cap, and exactly one
  `instrument.intake_limit_reached` fact was saved, in the transaction of the tenth.
- Through HTTP, verify a full cap returns 429 with the reset delay. Race identical
  retries for the last slot. All get "received" with one increment. A conflicting
  retry is 409. Simulated failure after increment rolls back every write.
- After the owner raises the cap to 12, two more are accepted and a second fact is saved.
- Seed the previous UTC day with a full count. The first admission today succeeds.

The drill, `tests/api/intake-drill.py`:

- 4,000 submissions are sent. The instrument has exactly 25 visitor responses,
  the webhook fixture received 25 distinct `response.submitted` facts and one distinct
  `instrument.intake_limit_reached`, and `mondo.command_receipts` has exactly 25 visitor
  rows for it.
- The owner's intake report for the hours of the run sums to 4,000 over the submission
  outcomes after a successful flush. Separately simulate lost telemetry and a restart.
  The admission count survives both. Another owner cannot read the report.
- `mondo.public_intake_counts` has at most one row per instrument, hour and outcome, however
  many requests were sent.
- A real submission to a second public instrument after refill from a new address is
  accepted.
- No line of any process's log and no exported span contains `203.0.113.`, a token, or an
  answer.

The early interaction check is Milestone 1's test with an unreachable database. A second
one belongs to Milestone 3: run the fifty-way concurrency test before building anything on
the cap, because it decides whether the advisory lock inside the guarded append behaves as
this plan assumes.


## Idempotence and Recovery

The limiter and the counters hold only memory, and a restart empties them; the daily cap
and the receipts hold across a restart. Token keys rotate by moving the current key to the
previous list and setting a new one, and tokens already issued keep working until they
expire. The migration is forward-only. If the flush statement fails, counts for that
interval are lost and nothing else is affected, which is acceptable for an operational
count and is stated in the ADR. The drill runs only against the disposable database the
conformance script creates.


## Interfaces and Dependencies

Prerequisite:
[`docs/plans/9-stand-up-the-isolated-public-endpoint-with-a-json-form-read-and-submission.md`](9-stand-up-the-isolated-public-endpoint-with-a-json-form-read-and-submission.md)
is Complete. New library: `iproute`, for addresses and networks. `crypton` and `stm` are
already available.

What exists after this plan, for the plans that follow:

- `Mondo.Public.FormToken`: `issueToken`, `verifyToken`, and the token payload.
- `Mondo.Public.Automation.checkSubmission`, a pure function that does not depend on how
  the submission was encoded:

  ```haskell
  data Verdict
    = Pass VisitorKey
    | DeriveAfterValidation
    | Drop DropReason
    | Refuse ProblemCode

  checkSubmission :: AutomationSettings -> UTCTime -> PublicForm -> Presented -> Verdict
  ```

  `VisitorKey` carries a token or explicit key with its source tag.
  `Presented` holds the encoding, acknowledged revision and optional token,
  decoy, work, `Origin` and explicit key. The plan
  [`docs/plans/11-serve-the-embeddable-html-form-and-accept-plain-form-posts.md`](11-serve-the-embeddable-html-form-and-accept-plain-form-posts.md)
  fills it from a form-encoded body and renders the token, the decoy field and the
  proof-of-work script into the HTML form.
- `Mondo.Public.ClientKey`, `Mondo.Public.RateLimit` and `Mondo.Public.Counters`.
- `Mondo.Response.Intake.admitWithinCap` in `mondo-core`, called from the guard of
  `submitVisitorResponse`.
- `mondo.public_intake_counts`, the fact `instrument.intake_limit_reached`, and the route
  `GET /instruments/{instrumentId}/intake`, which the plan
  [`docs/plans/12-discard-visitor-responses-singly-and-in-bulk.md`](12-discard-visitor-responses-singly-and-in-bulk.md)
  points an owner to for choosing a window to discard.
- The problem codes `rate_limited`, `form_expired` and `form_token_required`.

If discard already exists, extend the drill to preview and remove all 25 responses,
retry a spent token, rebuild and scan, and verify unchanged intake counts and an
unaffected second instrument. Otherwise leave that combined gate to the discard plan.
