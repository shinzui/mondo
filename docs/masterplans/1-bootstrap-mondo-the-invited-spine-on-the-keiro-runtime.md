---
id: 1
slug: bootstrap-mondo-the-invited-spine-on-the-keiro-runtime
title: "Bootstrap Mondo: the invited spine on the Keiro runtime"
kind: master-plan
created_at: 2026-12-16T05:48:34Z
intention: "intention_01m9yp1pqterkam6e98prekvdy"
provenance:
  created_by:
    model: "claude-fable-5-2"
    harness: "claude-code"
    at: 2026-12-16T05:48:34Z
  reviews:
    - model: "gpt-6.3-astra"
      harness: "codex-cli"
      at: 2026-12-16T09:46:29Z
      verdict: "changes-requested"
      note: "Erasure acceptance requires results. Establish invariant owners and the two Jitsurei baselines before scaffolding."
  revisions:
    - model: "gpt-6.3-astra"
      harness: "codex-cli"
      at: 2026-12-16T09:56:45Z
      mode: "update"
      note: "Define the bounded context, check both Jitsurei sources and Seihou ownership, and require results before removal."
    - model: "gpt-6.2-sol"
      harness: "codex-cli"
      at: 2026-12-16T12:35:56Z
      mode: "implement"
      note: "Coordinate implementation and record acceptance evidence."
    - model: "gpt-6.2-sol"
      harness: "codex-cli"
      at: 2026-12-16T15:44:09Z
      mode: "implement"
      note: "Record owner approval and advance the Instrument implementation."
---

# Bootstrap Mondo: the invited spine on the Keiro runtime

This MasterPlan is a living document. The sections Progress, Surprises & Discoveries,
Decision Log, and Outcomes & Retrospective must be kept up to date as work proceeds.
If durable project context changes, update or create ADRs in docs/adr/ in the same change.


## Vision & Scope

Mondo (問答) asks typed questions of many respondents and keeps what they answer. Its contract
is [`docs/initial-spec.md`](../initial-spec.md). On 2026-12-16 the repository holds that
specification, a `README.md`, a `mori.dhall`, `mina.kdl`, and the planning skills under
`agents/skills/`. The domain review records the agreed aggregate boundaries in an ADR. No service code, build or storage exists.

When this initiative is complete the repository holds a deployable Haskell service on the
Keiro runtime that runs with PostgreSQL and nothing else. It ships three executables:
`mondo-migrate` installs the schema, `mondo-server` serves the HTTP API, and `mondo-worker`
runs projections, timers, and fact delivery. With those running:

- An authenticated author creates an instrument, edits its draft, and publishes it. Each
  publication is a numbered revision that never changes. Publishing is a separate permission
  that an agent caller does not hold.
- The author opens the instrument and invites a fixed list of subjects, or issues invitation
  links for people who do not sign in. A link is unguessable, expires, and can be revoked. An
  unknown, an expired, and a revoked link get the same answer.
- A respondent opens a response, saves answers in part, returns on another device, and
  submits once. An answer outside its domain is refused with the question named. A condition
  over earlier closed answers skips a question, and the same answers always produce the same
  path.
- The owner reads progress and results: counts for each closed question, the answers to each
  open one, and the difference between a question the path skipped and one left blank.
- A webhook the operator configures receives a fact when a revision is published, an
  instrument is opened or closed, an invitation is issued, revoked, or expires, and a response
  is submitted or withdrawn. A fact carries references and no answer.
- A response past its retention period, a withdrawn response, and an erased person's
  responses are removed from the event store and from every table derived from it.

This is the path the project owner chose on 2026-12-16 as the first slice, named the invited
spine. It makes acceptance scenarios 1, 2, 4, 5, 8, and 9 of the specification's section 15
hold, and the parts of scenario 7 that do not need the confidential policy.

The following are excluded. Each becomes a later MasterPlan or child plan, and most wait on
an open decision in the specification's section 16.

- The public endpoint and every HTML form (spec sections 10 and 17.4, scenario 3). Open
  decisions 2 and 5 are unsettled. In this initiative a link holder answers through API
  routes that take the link's token in a request header.
- Decision programs on Shikumi and their evaluation (spec sections 8.2 to 8.4, scenario 6).
  Open decision 6 is unsettled.
- The confidential and anonymous identity policies (spec sections 9 and 17.3). The
  specification says no confidential instrument is built before open decision 1 is settled.
  The identity-policy type carries all three values, and creating an instrument with a policy
  other than attributed is refused.
- The Kikan binding (spec section 14, scenarios 10 and 11). Kikan has not accepted the
  boundary, and open decisions 4 and 12 are unsettled.
- Delivery of facts to a Kafka topic, continuous integration, and the later work the
  specification lists in section 1.2.

The spine needs an answer to several open decisions. The Decision Log records each answer as
provisional, so that the owner can overturn it before the plan that depends on it starts.


## Decomposition Strategy

### Domain review before generation

The [bounded-context decision](../adr/mondo-bounded-context.md) gives Mondo one
language for structured questioning. An **instrument** is the definition used to
collect data. A single email field on a landing page and a branching questionnaire
are both examples. A form is one way to present an instrument. Public collection
remains outside this initiative.

| Aggregate | Question it answers | Invariants |
|---|---|---|
| Instrument | What can be asked? | Only the reviewed draft can become the next immutable revision. A question ID keeps its meaning and domain. Close blocks new admissions and answers. |
| Invitation | Who may answer which revision? | One invitation per known respondent and instrument. Issuance pins the current revision. Only the current credential can authorize link access. Decline, revocation or expiry ends eligibility. |
| Response | Did they start and what did they submit? | One response per invitation, including after cleanup. Opening starts participation. Saves and the single submission must follow the pinned definition and current path. Withdrawal suppresses the response immediately. |

Progress combines these records for an authorized reader. Removal carries out a
previously authorized decision using an audit row and a temporary worklist. Neither
needs an aggregate. Questions, revisions and credentials live with their owners.

Subject authentication, group membership, delivery and analysis stay outside.
The caller supplies a fixed audience. An invitation conveys access to one revision.
Only the respondent supplies answers. An agent acting for an owner answers as itself.
The evidence for this boundary is `mori://shinzui/kikan/okf/research/concepts/RES-8`.
The platform composition and the privacy policy for confidential instruments remain open.

Use these scenarios to review each command before generating its member. For each,
record the accepted event, refusal or no-op and replay the resulting history in the
child's domain suite. Test races with separate database connections and workers paused.

| Scenario | Owner and authoritative state | Competing action and required outcome |
|---|---|---|
| Publish the reviewed draft | EP-3 Instrument, draft sequence and current number | A replacement cannot silently become the published draft. An agent cannot publish. A retry produces one immutable revision. |
| Invite while publishing or closing | EP-4 Invitation, current Instrument state and unique respondent reservation | Each new invitation pins the revision at its commit. Close blocks later issuance. Duplicate subjects converge on one invitation. |
| Resume or submit | EP-5 Response, unique invitation reservation, active credential, deadline and saved version | Rotation, revocation, close or timeout blocks later writes. A concurrent save cannot escape validation. Duplicate submission publishes one fact. |
| Submit as eligibility ends | EP-4 and EP-5, same locked invitation and reservation | An earlier end blocks submit. An earlier submission stands and excludes the invitation from expiry even with workers paused. |
| Report participation | EP-5 and EP-6, invitation plus current response | Reading consent alone counts only as asked. Opening with zero answers counts as started. A submission also counts as started. |
| Count comparable answers | EP-6 Results, submitted path and matching revision | Across revisions exclude absent questions. Suppress small breakdowns and voluntary non-participation even on alternate reads. |
| Withdraw during a rebuild | EP-7 Response, synchronous withdrawal and removal worklist | A stale projection, receipt, or retry cannot disclose or recreate removed data. A lease delays deletion only. |

### Execution order

The seven child plans form one chain.

The first plan is tooling. It applies the Seihou module `haskell-keiro-project`, verifies the
released runtime versions, and leaves a repository in which every gate runs. It starts with the
domain review above and seeds an empty workspace.

The second plan is a walking skeleton: one command, create an instrument, travels through
HTTP, the command cycle, the event store, a projection, and a query. It exists to settle the
mechanisms every later plan reuses: the caller-identity port, the authorization port, request
receipts for retries, problem responses, configuration, telemetry, the migration handshake,
and generated conformance. Services that add these after the domain is built have had to
rework every route.

Plan three extends Instrument. Plans four and five introduce Invitation and Response in business
order. Each is a vertical slice across the six packages, because
`mori://shinzui/keiro-runtime-patterns/docs/architecture-vertical-slice-modules` keeps all code
for one concept under one module namespace. Facts are published by the plan that owns the
event, so there is no integration plan at the end.

Plan six is the read side for the owner. Plan seven is removal, and it comes last because it
must name every table that holds an answer or a respondent.

Alternatives considered and rejected:

- One plan per package. Every feature touches core, API, server, and workers, so no such plan
  could be verified alone.
- Merging plans one and two. The first is deterministic generation and release verification.
  The second depends on domain and port decisions. Keeping them apart lets the first finish
  while those decisions are reviewed.
- Merging invitations and responses into one aggregate. Spec section 17.2 requires a response
  to be removable alone, and section 17.3 requires that the record of who submitted can later
  be kept apart from the answers.
- Running a second bootstrap through the blueprint would repeat the base module and
  hand the entire implementation to a separate session. EP-1 applies the module once.
  EP-2 through EP-7 carry out the generated brief with independent acceptance.

### Standards and evidence

Use `mori://shinzui/keiro-runtime-patterns/docs/architecture-domain-design` for
ownership and `mori://shinzui/keiro-runtime-patterns/docs/architecture-service-packages`
for production packaging. Apply `mori://shinzui/haskell-jitsurei/docs/core-standards`
and `mori://shinzui/haskell-jitsurei/docs/api-servant-routes` throughout.

Use `mori://shinzui/keiro-runtime-jitsurei/docs/runtime-walkthrough` as an executable
example of isolation, migration ownership, deterministic generation and replay.
EP-2 must demonstrate these on Mondo's own database and trace a command through
projection and query using `mori://shinzui/keiro-runtime-jitsurei/docs/observability`.
EP-3 follows `mori://shinzui/keiro-runtime-jitsurei/docs/integration-contracts` by
testing a neutral fixture with an independent receiver. Its teaching layout, historical
versions, second service, Kafka and PGMQ do not apply to this PostgreSQL-only slice.

EP-1 uses `mori://shinzui/seihou-modules/seihou/modules/haskell-keiro-project` (0.4.1)
with `mori://shinzui/seihou-modules/seihou/modules/nix-haskell-flake` (0.42.0).
The installed recipe `mori://tan/tan-seihou-modules/seihou/recipes/tan-keiro-project`
enforces another organization's GitHub owner and repository setup. Mondo already has a
Git repository and Mori identity. Use the implementation brief and standards map of
`mori://shinzui/seihou-modules/seihou/blueprints/haskell-keiro-service` (0.4.0).
Verify versions again at implementation. EP-1 owns seed checks and the inventory.
EP-2 owns production assembly and the shared test gates. Each later slice extends them.

EP-1 adopts the existing plain [decision](../adr/mondo-bounded-context.md) into the
profiled ADR bundle without breaking links. Cross-repository precedents follow.

- `mori://shinzui/jinmyaku/okf/adrs/concepts/ADR-1` pins the runtime cohort to published
  releases. Its exceptional instrumentation and binding pins do not transfer to Mondo.
- `mori://shinzui/jinmyaku/okf/adrs/concepts/ADR-3` composes the service as one workspace with
  single-owner members.
- `mori://shinzui/jinmyaku/okf/adrs/concepts/ADR-8` keeps the core free of every Kikan binding
  and enforces it with a check over declared build dependencies.
- `mori://shinzui/jinmyaku/okf/adrs/concepts/ADR-16` erases a person by hard delete and keeps
  an audit.
- `mori://shinzui/shiori/okf/adrs/concepts/ADR-5` makes every write retry-safe under a caller
  request key, and `mori://shinzui/shiori/okf/adrs/concepts/ADR-7` erases by hard delete from
  a worklist and keeps an audit row. On 2026-12-16 the local Mori registry indexes no OKF
  bundle for Shiori, so `mori path` does not resolve these two handles. The records are
  `docs/adr/5-make-every-write-retry-safe-under-a-caller-request-key.md` and
  `docs/adr/7-erase-by-hard-delete-and-keep-an-audit-row.md` in `mori://shinzui/shiori`.

The initiative should produce ADRs for the decisions listed at the end of Integration Points.


## Exec-Plan Registry

| # | Title | Path | Hard Deps | Soft Deps | Status |
|---|-------|------|-----------|-----------|--------|
| 1 | Bootstrap the Mondo repository on the Keiro six-package seed | docs/plans/1-bootstrap-the-mondo-repository-on-the-keiro-six-package-seed.md | None | None | Complete |
| 2 | Stand up the runtime walking skeleton with one instrument command end to end | docs/plans/2-stand-up-the-runtime-walking-skeleton-with-one-instrument-command-end-to-end.md | EP-1 | None | Complete |
| 3 | Model instruments, questions, and immutable revisions | docs/plans/3-model-instruments-questions-and-immutable-revisions.md | EP-2 | None | Complete |
| 4 | Issue invitations and links to a fixed audience | docs/plans/4-issue-invitations-and-links-to-a-fixed-audience.md | EP-3 | None | Complete |
| 5 | Collect responses along condition paths | docs/plans/5-collect-responses-along-condition-paths.md | EP-4 | None | Complete |
| 6 | Serve results and progress under the identity policy | docs/plans/6-serve-results-and-progress-under-the-identity-policy.md | EP-5 | None | Complete |
| 7 | Remove responses by retention, withdrawal, and erasure | docs/plans/7-remove-responses-by-retention-withdrawal-and-erasure.md | EP-6 | None | Complete |

Status values: Not Started, In Progress, Complete, Cancelled.
Hard Deps and Soft Deps reference other rows by their # prefix (e.g., EP-1, EP-3).
A whole-child hard dependency requires that child to be Complete. If only a milestone's
accepted output is needed, name it explicitly (e.g., EP-1 M1) and explain it below.


## Dependency Graph

EP-1 through EP-7 form a chain, and every dependency in it is on a whole child.

EP-2 needs what EP-1 produces: the six packages, the dev shell, the pinned `keiro-dsl`
executable, the verified cohort, and the `docs/adr/` bundle.

EP-3 needs the skeleton from EP-2: the minimal `Instrument` aggregate it extends, the
migration plan, the store runner, the caller-identity and authorization ports, the request
receipt seam, and the problem-response type.

EP-4 needs the published revision and the instrument state row from EP-3, because an
invitation is tied to the revision that is current when it is issued and may be issued only
for an open instrument. It also needs the fact contract and outbox publisher that EP-3
introduces.

EP-5 needs EP-4's pinned revision, respondent, credential checks and eligibility
events. It adds the single-use reservation, participation reads and the check that
prevents an outstanding invitation from ending over a completed response.

EP-6 needs EP-5's response writer and submitted path. EP-7 needs EP-6's results
tables, rebuild group, progress and program reads to prove removal through every
consumer. EP-7 owns the final deletion inventory and the tests against those reads.

No interleaving of milestones is required. The registry order is the execution order.


## Integration Points

**Six-package layout and tooling.** Defined by EP-1 through `seihou run haskell-keiro-project`:
packages `mondo-core`, `mondo-api`, `mondo-server`, `mondo-workers`, `mondo-migrations`,
`mondo-client`, Haskell namespace `Mondo`, `cabal.project`, and the `justfile`. Every later
plan adds modules inside these packages and recipes to the `justfile`, and extends the
aggregate gate `just check`. No plan in this initiative adds a seventh application package.
The specification's section 17.5 expects a public-endpoint package and a Kikan binding
package later; those belong to the excluded work.

**Runtime cohort.** Only EP-1 sets the Hackage `index-state` and the cohort bounds, and it
records them in the cohort ADR. A later plan that needs a newer release changes them only
with an ADR that supersedes that record.

**Ports boundary.** EP-1 adds `scripts/check-ports-boundary.sh` and the recipe
`just ports-boundary-check`. Until a binding package exists, no `mondo-*` package may name a
Kikan service package among its declared dependencies. This is acceptance scenario 9, and
every later plan keeps it passing.

**Domain workspace.** `domain/mondo.keiro-workspace` and its members under `domain/mondo/`.
EP-1 seeds `shared.keiro`. EP-2 adds `instrument.keiro` and `read-side.keiro`. EP-3 extends
`instrument.keiro` and adds `contract.keiro`. EP-4 adds `invitation.keiro`. EP-5 adds
`response.keiro`. EP-7 adds withdrawal to `response.keiro` and implements the
removal procedure in application code and SQL. EP-2 owns the read-side catalog.
Each subsequent slice adds its own targets and witnesses.
After the empty seed, every change goes through `just keiro-check` and `just keiro-scaffold`
against the workspace, never against one member. Generated modules, which live under a
`Generated` path segment in `mondo-core/src/Mondo/`, are never edited by hand.

**Stream boundaries and identifiers.** One event stream per instrument (EP-2), per invitation
(EP-4) and per response (EP-5). Use TypeID prefixes `instrument`, `question`,
`invitation` and `response`. EP-7 uses `removal` for an operational identifier
that correlates the audit, worker retries and operator lookup. A
revision is addressed by its instrument and its number. Use `command` for a Mondo-allocated command identity.
Use generated UUIDv7 TypeID parsers at every boundary. Treat `RevisionNumber`,
`DraftSequence`, `OptionKey`, `SubjectRef`, `RunRef` and `RequestKey` as distinct
validated values. Keep runtime delivery IDs in their native types. EP-2 establishes
these conventions and each owner confirms its prefixes before persistence. Follow
`mori://shinzui/keiro-runtime-patterns/docs/keiro-identifier-domains` and
`mori://shinzui/keiro-runtime-patterns/docs/architecture-vertical-slice-modules`.

**Language at the boundary.** Use imperative commands and past-tense events such as
`PublishRevision` and `RevisionPublished`. EP-3 maps those private events to a
separately versioned webhook vocabulary such as `revision.published`. Distinguish
the Draft permission from the draft state. An open instrument can still have an
editable draft. Use `issued` for an invitation with no recorded ending.
In progress totals `asked` counts invitations. On a response path `asked` means a
question was presented. Use `submitted` only for a response or a count of responses.

**Where an answer may exist.** A cross-plan rule from spec section 17.2. An answer is written
only to the response's own stream and to tables that EP-7's drop registry names. No other
stream links or copies an answer. Timer payloads, outbox payloads, command receipts, logs,
and error bodies carry identifiers and never an answer. A response stream takes no snapshot.

**Caller identity.** `Mondo.Subject` in `mondo-core` (an opaque subject reference and a flag
that separates agents from people) and the `Authenticated` marker used in route types, both
defined by EP-2. The standalone adapter in `mondo-server` maps an operator-configured API
token to a caller. Every later route takes its caller from this port. A link holder uses a separate
credential scoped to one invitation.

**Authorization.** `Mondo.Authorization` in `mondo-core`, defined by EP-2: a function from a
caller, a permission, and an instrument to a decision. Ownership authorizes instrument operations, and
the publish permission is never granted to an agent. EP-3 uses Publish and Ask, EP-4 reuses Ask and
EP-6 uses ReadResults. EP-7
requires a separate operator check independent of any instrument owner.

**Request receipts.** `Mondo.Receipt` in `mondo-core`, the table `mondo.command_receipts`,
and the handler seam `Mondo.Server.Seam`, all defined by EP-2. Every command route in every
later plan goes through the seam under the caller's `Idempotency-Key`. A receipt is scoped
to the authenticated actor. EP-4 adds invitation scope for a link holder and binds a
bulk key to the complete audience. Check live authority before returning a receipt. This is how spec
section 11's "every command is idempotent under a caller-supplied key" and section 12's "a
retried command publishes no second fact" are met. EP-7 deletes an erased person's receipts.

**Problem responses.** `Mondo.Api.Problem` in `mondo-api`, defined by EP-2, following
`mori://shinzui/haskell-jitsurei/docs/api-rfc9457-problem-details`. Later plans add codes and keep
the library probe
contract. EP-3 introduces `mori://shinzui/haskell-jitsurei/docs/api-relay-pagination`
for revisions. EP-4 and EP-6 reuse the same keyset pagination and conformance tests.
Document the library's `RelayPageError` exception for pagination 400s by route.

**Application schema.** PostgreSQL schema `mondo`, migrations under
`mondo-migrations/migrations/application/` with a strict manifest. EP-2 creates the schema,
`mondo.instruments`, and `mondo.command_receipts`. EP-2 also seeds `mondo.instrument_state`. EP-3
extends it and adds `mondo.revisions`,
`mondo.instrument_drafts` and `mondo.fact_deliveries`. EP-4 adds `mondo.invitation_identity`,
`mondo.invitation_links`,
`mondo.timer_targets` and `mondo.invitations`. EP-5 adds `mondo.response_identity`,
`mondo.response_state` and `mondo.responses`. EP-6 adds
`mondo.response_answers` and `mondo.response_path_steps`. EP-7 adds `mondo.removal_audit` and
`mondo.removal_streams`.

**Revision definition.** `Mondo.Instrument.Definition` in `mondo-core` and the table
`mondo.revisions`, defined by EP-3: the questions, answer domains, conditions, and consent
text of one revision. Rows are written in the transaction that publishes the revision and
never change. EP-4 reads the current revision number, EP-5 validates answers and computes
paths against a definition, and EP-6 shapes results from it. The encoding tags each branch
rule with its kind, so that a decision program can be added later without changing stored
revisions.

**Instrument state row.** `mondo.instrument_state`, created inline by EP-2 for ownership
and extended by EP-3 for admission decisions, holds state, current revision, identity policy, default
deadline, and the settings EP-5 to EP-7 read (voluntary, minimum group size, retention
period). EP-4 and EP-5 check it inside their own append transactions, so that a closed
instrument accepts no invitation and no answer.

**Facts.** The `mondo` contract for channel `mondo.v1` in `domain/mondo/contract.keiro`, the producer
`Mondo.Integration.Producer` in `mondo-core`, and the outbox publisher with its webhook sink
in `mondo-workers`, all defined by EP-3. EP-4, EP-5, and EP-7 add their events to the
contract. EP-3 proves atomic enqueue and stable retry identity. Store the removable
webhook body in `mondo.fact_deliveries` and give Keiro only an opaque delivery reference.
EP-4 applies the same separation to timers through `mondo.timer_targets`. EP-7
purges those mappings without modifying framework tables. A webhook outage never
prevents withdrawal or erasure.

**Durable timers.** EP-4 starts the Keiro timer worker in `mondo-worker` and owns the timer
handler composition in EP-2’s `Mondo.Workers.Registry`. EP-7 adds the retention and removal-resume kinds to
it. A response has no timer of its own before EP-7: its deadline is its invitation's.

**Eligibility and participation.** An invitation can remain `issued` after a
submission. EP-5 extends `Mondo.Invitation.Precondition` to check the reservation
and current response under the same lock as submit. Only an outstanding invitation
can be declined, revoked, extended, expired or given a replacement link. Credential
revocation remains possible. Closing or passing the deadline blocks new writes
immediately. A worker expires any unfinished response after eligibility ends.

`ResponseOpened` starts participation. Only Response records submission and
withdrawal. EP-5 and EP-6 use `Mondo.Response.Participation` to combine eligibility
and response state at read time. Never write progress back to Invitation or admit
a respondent using a report. Section 11 of the spec defines the overlapping totals.

**Response projection.** EP-5 owns the projection writer over response events and the table
`mondo.responses`. EP-6 adds `mondo.response_answers` and `mondo.response_path_steps` as
further targets of the same writer and the same rebuild group. EP-7 guards all writers, replay and
reads against pending removal.
EP-5 makes the invitation reservation durable outside replayable views since the response
stream alone cannot reconstruct the join.

**Removal.** EP-7 records the authorized decision before deletion, suppresses targets
and resumes interrupted work from SQL. Response-only cleanup consumes the reservation
permanently while removing the response reference. Erasing the invitation removes
the reservation as well.

**Removal drop registry.** `Mondo.Removal.removalDrops` in `mondo-core`, defined by EP-7. Any
plan implemented after EP-7 that adds a table holding an answer or a respondent adds its drop
in the same change.

**HTTP API and OpenAPI.** `Mondo.Api.ServiceApi` in `mondo-api` and `docs/openapi.json`. EP-1
seeds the route record with the health probes. Each later plan mounts its concept's route
record and regenerates the document with `just openapi`. `mondo-client` is derived from the
same type.

**Black-box suites.** Each plan from EP-2 on adds a Hurl suite named for its concept to
`hurl-workbench.dhall`. EP-2 defines the runner `scripts/http-conformance`, which starts the
real server and worker against an isolated migrated database.

**Shared implementation gates.** EP-1 owns the Cabal component checks and seed
inventory. EP-2 owns `Mondo.App.Config`, startup, the migration plan and test support,
catalog, worker registry, service checks within EP-1’s `just check` and `scripts/http-conformance`.
Each subsequent
owner extends the same settings, migration manifest, documentation and tests. Preserve
the complete generated Cabal fragment and prove two scaffolds leave the second tree
unchanged. Require `--behavior-complete` on every aggregate. Record the observed
results in the owning child.

**Representative early checks.** Check each interface before expanding its consumers. EP-2's fourth
milestone proves the request receipt
against the released command runner with concurrent identical requests. EP-3's first
milestone proves that the revision definition can be declared in the Keiro DSL and round-trips
through the generated harness. EP-3 and EP-4 prove delivery and timer cleanup with
opaque references before more facts or timer kinds depend on them. EP-7's first milestone proves on
the pinned cohort that
nothing of a removed response survives in any `kiroku`, `keiro`, or `mondo` table.

Decisions that should become ADRs as the plans reach them: the cohort pin (EP-1); the ports
boundary (EP-1); caller identity, authorization, and standalone API tokens (EP-2); request
receipts (EP-2); stream boundaries and identifier prefixes (EP-2, EP-4, EP-5); revision
immutability and question identity (EP-3); the fact contract and webhook delivery (EP-3); link
tokens stored as digests (EP-4); answers validated against an immutable revision outside the
aggregate (EP-5); results computed by aggregation and not kept as counters (EP-6); removal by
hard delete from a worklist (EP-7); and the provisional answers to open decisions recorded
below.


## Progress

EP-1 passed its full check from a fresh clone on 2026-12-16. EP-2 passed the
Instrument draft slice through HTTP, PostgreSQL and the projection worker.
The owner approved the retry window, payload limits, and Instrument lifecycle
rules. EP-3 passed `just check` on 2026-12-16, including isolated Instrument
authoring, revision pagination, the webhook retry fixture and projection
rebuild. Its ExecPlan records the symbolic coverage and opaque codec evidence.
EP-4 passed `just check` on 2026-12-16. Its evidence includes resumable
audiences, one-time link delivery, generation checks, opaque durable timers,
close expiry and signed facts. The Invitation authority rebuild preserved the
credential and published no second fact.
EP-5 passed on 2026-12-16. Its evidence includes pinned-revision acknowledgement,
concurrent opening, validated branching, response reads and writes, concurrent
eligibility changes, expiry, signed facts and answer redaction in telemetry.
EP-6 passed on 2026-12-16. Its evidence includes threshold and small-cell
suppression, voluntary progress with workers paused, snapshot-consistent results,
interrupted rebuild and resume, and delegated program reads pinned to a revision.
EP-7 passed on 2026-12-16. The worker and isolated HTTP suites verified
retention, withdrawal, operator erasure, suppression at commit, bounded signed
delivery, lease waits, interruption recovery and deletion after projection replay.
The owner approved single-organization deployments and operator-configured API
tokens with optional agent delegation.

Three gates span the initiative.

- [x] Collect evidence from the seven children for the scenarios above, DSL behavior
      reports and regeneration, migration and dependency checks, OpenAPI freshness,
      an isolated Hurl run, trace redaction and deletion after replay. Record any
      exceptions against the applicable standard. CI enforcement remains deferred.
- [x] Standalone acceptance: with only PostgreSQL running, `scripts/http-conformance` passed
      every suite. Together with the dependency check and database tests they demonstrate
      scenarios 1, 2, 4, 5, 8, and 9 and the
      attributed parts of scenario 7 of `docs/initial-spec.md` section 15.
- [x] The specification is reconciled: `docs/initial-spec.md` and `README.md` state what is
      built, and each provisional answer below is either ratified in the specification's
      section 16 or replaced.


## Surprises & Discoveries

These findings from research on 2026-12-16 affect more than one child plan.

- The first aggregate exposed a duplicated namespace from the module root and
  context. EP-2 derives the Haskell namespace from the context in collocated
  layout. The Keiro diff reported no replay impact. See FRIC-2 in `docs/friction-log/`.
- The first real Keiro build required Effectful 2.7 within the original snapshot.
  [ADR-5](../adr/5-pin-the-effectful-2-7-runtime-cohort.md) records the compatible releases.
  The generated behavior contract also needs a direct `containers` dependency.
  See FRIC-3 and FRIC-4 in `docs/friction-log/`.

- Keiro 0.28.0.0 reached Hackage on 2026-12-12. The structural example the Seihou brief
  names, `mori://shinzui/jinmyaku`, is on 0.26, and Shiori is on 0.27. From 0.28 the
  `keiro-dsl` tool accepts Language 6 only, and `registerReadModel` is replaced by
  `registerProjectionCatalog`. Keiro's capability document for read models still shows the
  removed call. Evidence: `keiro/CHANGELOG.md` in `mori://shinzui/keiro`, and
  `https://hackage.haskell.org/package/keiro/preferred`.
- Shiori's first plan found that files seeded by `haskell-keiro-project` fail the format gate
  that `nix-haskell-flake` installs, and that `keiro-dsl` has no `--version` command. EP-1
  plans for both.
- Keiro's outbox ships one sink, for Kafka. The webhook sink the specification asks for is
  code Mondo writes in EP-3.
- The blueprint's standards map cites `api-rfc7807-problem-details`. The document's key is
  `api-rfc9457-problem-details`.
- In the Keiro DSL an event declared as `fields(Command)` is an exact copy of its command,
  and that is the form with no hand-written output. EP-3 to EP-5 therefore put what an event
  must record, such as a revision's number and definition or a response's path, into the
  command. Evidence: `mori://shinzui/keiro/okf/user-documentation/concepts/DOC-27`.
- `Keiro.Projection.runDomainCommandWithCatalogProjectionsGuarded` runs a command, its inline
  projections, and a precondition in one transaction. EP-2's receipt seam and the
  cross-aggregate checks of EP-4 and EP-5 are built on it, as Shiori's are.
- Keiro retains sent outbox rows. Direct cleanup of framework tables violates
  `mori://shinzui/keiro-runtime-patterns/docs/keiro-two-schema-arrangement`.
  Keep target references in Mondo and test for residual data before expanding delivery.
- Removal needs both the worklist fence and a check that the source event still
  exists. The former stops replay during a pending removal. The latter also
  stops a delivery captured before deletion and applied after completion.
- The `okf` CLI's built-in profile registry pins okf-profiles v0.14.0, while
  `agents/skills/exec-plan/record-friction.ts` pins v0.23.0. EP-1 passes `--registry` so that
  both bundles use one release.


## Decision Log

- Decision: The initiative covers the invited spine and excludes the public endpoint,
  decision programs, the confidential and anonymous policies, and the Kikan binding.
  Rationale: The project owner chose this scope on 2026-12-16. It is the largest part of the
  first release that no open decision blocks. This answers open decision 13 (the first
  slice) for this initiative.
  Date: 2026-12-16

- Decision: Generate the tooling and module structure with the Seihou module
  `haskell-keiro-project` and follow its brief; do not run the `haskell-keiro-service`
  blueprint agent.
  Rationale: The owner asked for the Seihou Keiro scaffolding. The available TAN recipe imposes a
  different owner. The module
  is what the blueprint itself builds on. Child plans give checkpoints that one agent session
  does not.
  Date: 2026-12-16

- Decision (owner-approved for the invited service, open decision 7): Alone, a caller authenticates with an API token
  the operator configures. A token names a subject, says whether it is a person or an agent,
  and may name the person an agent acts for.
  Rationale: The specification's section 14 already names API tokens for the standalone
  column. The adapter implements the standalone identity port.
  Date: 2026-12-16

- Decision (owner-approved for the invited service, open decision 8): One deployment serves one organization. No stream
  name, table, or route carries a tenant key.
  Rationale: The specification describes a standalone deployment as Mondo and its database.
  A tenant key would run through stream names, tables and routes. The owner approved
  the single-organization model before EP-2.
  Date: 2026-12-16

- Decision (provisional, open decision 1): The identity policy type has three values, and
  creating an instrument with a policy other than attributed is refused with a stable code.
  Changing the policy is refused once the instrument has been opened.
  Rationale: No confidential instrument may be built before open decision 1 is settled, and
  the anonymous policy raises the same question of how a respondent resumes without a link
  to a person. Refusing after opening is stricter than the specification's "after a response
  has been saved" and implies it.
  Date: 2026-12-16

- Decision (owner-approved, open decision 14): Limits are configuration with defaults: 200
  questions in a revision, 100 options in a choice question, 10,000 characters in a text
  answer, 1,000 subjects in one issuance call, and 1 MiB in a request body.
  Rationale: Some bound must exist before the first route accepts input.
  Date: 2026-12-16

- Decision (provisional, open decision 11): Keep the BSD-3-Clause `LICENSE` files and Cabal
  metadata that the seed writes. The repository stays private.
  Rationale: Licenses are managed and Cabal files are seeds. Keeping them decides nothing about
  distribution.
  Date: 2026-12-16

- Decision (owner-approved for open decision 9): A closed instrument stays closed.
  The treatment of submitted response amendment in open decision 10 remains provisional.
  Rationale: Closing expires outstanding invitations and responses, which cannot be undone.
  The specification's section 7 already says a submitted response does not change.
  Date: 2026-12-16

- Decision (provisional, reading of spec section 13): Erasing a person removes that person's
  invitations as well as their responses, and their command receipts.
  Rationale: An invitation stream holds the person's subject reference. The specification
  names only responses; leaving the invitation would leave the reference.
  Date: 2026-12-16

- Decision: A partial save is an event on the response's stream.
  Rationale: Spec section 17.2 leaves this open. As an event it is removed with the stream
  and needs no second removal path.
  Date: 2026-12-16

- Decision: Results are computed by aggregation over one row per answered question. No
  counter is stored.
  Rationale: Spec section 17.2 requires removal to correct the counts. Deleting rows corrects
  an aggregate with no further step.
  Date: 2026-12-16

- Decision: Facts are delivered to a webhook only. Mondo serves no HTML. A link is a token
  that the API takes in a request header; keep the token out of URLs.
  Rationale: Both a Kafka topic and the response form belong with the excluded work. The
  form is designed with the public endpoint, which must serve it for embedding. A token in a
  URL path would reach access logs and trace attributes.
  Date: 2026-12-16

- Decision (owner-approved for EP-3): Settings and
  the identity policy are fixed once an instrument is opened, opening requires a retention
  period, and the instrument's deadline is a default for invitations and closes nothing.
  Date: 2026-12-16

- Decision (owner-approved for EP-7): The retention period runs from opening
  while a response is unfinished and from submission or expiry after that
  transition. Answer saves leave the clock unchanged. Standalone erasure uses
  the operator route and removes the subject's invitations, responses, and
  request receipts while preserving instruments they owned or drafted.

  Rationale: Each affects observable behavior before the specification settles it.
  Date: 2026-12-16

- Decision (owner-approved for EP-2): Accepted command receipts have a configurable
  retry horizon with a default of 24 hours.
  Date: 2026-12-16

- Decision (owner-approved for EP-4): Inviting a subject whose invitation has ended returns
  the original invitation. An interrupted bulk request preserves members already accepted
  so the caller can finish the request by retrying.
  Date: 2026-12-16

- Decision (owner-approved for EP-4): Owners can issue a first link for a voluntary
  invitation. Owner replacement is unavailable in every state of a voluntary
  invitation to avoid disclosing whether it remains outstanding.
  Date: 2026-12-16

- Decision (owner-approved for EP-5): Opening or resuming a response requires the
  revision displayed in the invitation preview. Compare it to the invitation's
  pinned revision before creating a response or exposing questions.
  Date: 2026-12-16

- Decision (owner-approved for EP-6): The minimum group size defaults to 1 and
  governs aggregates and program reads. Attributed owners retain access to
  individual responses. Voluntary progress identifies submitters and groups
  everyone else into one count. Withhold small nonzero cells and totals that
  would disclose them, and show true zeros when the group can be disclosed.
  Date: 2026-12-16

- Decision (owner-approved for EP-7): Withdrawal hides the response immediately.
  A configured webhook has at most one minute to deliver the answer-free notice
  before cleanup proceeds. Operator erasure takes priority over delivery.
  Date: 2026-12-16

- 2026-12-16 review and revision. Make EP-6 a prerequisite for EP-7 because deletion
  acceptance exercises its actual results and progress routes. Assign invariant owners
  before generation and require evidence for the seed, guarded writes, retry identity,
  policy and removal. Retain the invited, attributed scope. The verdict applies to the original plans.


- 2026-12-16 modeling revision. Keep Instrument as the general data collection
  term at the owner's request. Use three aggregates. Response owns participation,
  and removal carries out an authorized decision. Remove duplicate writes from
  EP-4 through EP-7. Count a submission in both started and submitted. Keep the
  invitation key after response removal to prevent reuse. Erasing the invitation
  also removes that key.

## Outcomes & Retrospective

The standalone invited service runs on PostgreSQL and the published Keiro and
Kiroku cohort. It covers attributed authoring, fixed audiences with subject or
link access, pinned consent and conditional response paths, authorized results
and progress, signed webhook delivery, and removal by retention, withdrawal or
operator erasure. The package boundary check builds without Kikan dependencies.

The accepted child plans record the generated behavior coverage, HTTP and
database evidence, and pinned runtime exceptions. The end-to-end recovery test
held a Kiroku history lease, rebuilt every projection group, resumed after a
hard-delete interruption and scanned all three schemas for fixture data.
[ADR-17](../adr/17-suppress-and-hard-delete-responses-from-a-worklist.md) records
the durable procedure and dedicated deletion role. The [README](../../README.md)
and [initial specification](../initial-spec.md) describe the implemented scope.

The initiative leaves public intake, confidential and anonymous policies,
model-driven paths, the Kikan binding and CI enforcement as separate work.
Keiro 0.28's scaffold behavior and projection ordering constraints were handled
with the recorded workarounds in FRIC-2 through FRIC-6 in `docs/friction-log/`.
