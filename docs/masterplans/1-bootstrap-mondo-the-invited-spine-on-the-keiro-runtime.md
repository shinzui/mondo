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
---

# Bootstrap Mondo: the invited spine on the Keiro runtime

This MasterPlan is a living document. The sections Progress, Surprises & Discoveries,
Decision Log, and Outcomes & Retrospective must be kept up to date as work proceeds.
If durable project context changes, update or create ADRs in docs/adr/ in the same change.


## Vision & Scope

Mondo (問答) asks typed questions of many respondents and keeps what they answer. Its contract
is [`docs/initial-spec.md`](../initial-spec.md). On 2026-12-16 the repository holds that
specification, a `README.md`, a `mori.dhall`, `mina.kdl`, and the planning skills under
`agents/skills/`. No code, build, or storage exists.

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

There are seven child plans in one chain with a fork at the end.

The first plan is tooling. It applies the Seihou module `haskell-keiro-project`, verifies the
released runtime versions, and leaves a repository in which every gate runs. No domain
decision is needed for it, so it can start today. Shiori (`mori://shinzui/shiori`) was
bootstrapped from the same module version on 2026-12-07, and its first plan is the precedent.

The second plan is a walking skeleton: one command, create an instrument, travels through
HTTP, the command cycle, the event store, a projection, and a query. It exists to settle the
mechanisms every later plan reuses: the caller-identity port, the authorization port, request
receipts for retries, problem responses, configuration, telemetry, the migration handshake,
and generated conformance. Services that add these after the domain is built have had to
rework every route.

Plans three, four, and five each add one aggregate, in the order of the business flow:
instrument, invitation, response. Each is a vertical slice across the six packages, because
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
- Running the `haskell-keiro-service` blueprint agent in place of child plans. The blueprint
  implements a whole service in one agent session with no checkpoints. Its generated brief,
  `docs/bootstrap-keiro.md`, is used as a contract by the child plans.

The standards the child plans follow are the documents of
`mori://shinzui/keiro-runtime-patterns` and `mori://shinzui/haskell-jitsurei`. List them with
`mori registry docs shinzui/keiro-runtime-patterns` and
`mori registry docs shinzui/haskell-jitsurei`, and resolve one with `mori path <uri>`. There is
no Seihou recipe for Keiro. The module `mori://shinzui/seihou-modules/templates/haskell-keiro-project`
(0.4.1) generates the tooling and module structure, and the blueprint
`mori://shinzui/seihou-modules/templates/haskell-keiro-service` (0.4.0) supplies the brief and
reference sketches.

No ADR exists in this repository, and `docs/adr/` does not exist. The first child plan
creates it as a profile-governed OKF bundle. These decisions in other repositories were read
and shape this decomposition:

- `mori://shinzui/jinmyaku/okf/adrs/concepts/ADR-1` pins the runtime cohort to published
  releases and allows one source pin, for build tooling that is not on Hackage.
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
| 1 | Bootstrap the Mondo repository on the Keiro six-package seed | docs/plans/1-bootstrap-the-mondo-repository-on-the-keiro-six-package-seed.md | None | None | Not Started |
| 2 | Stand up the runtime walking skeleton with one instrument command end to end | docs/plans/2-stand-up-the-runtime-walking-skeleton-with-one-instrument-command-end-to-end.md | EP-1 | None | Not Started |
| 3 | Model instruments, questions, and immutable revisions | docs/plans/3-model-instruments-questions-and-immutable-revisions.md | EP-2 | None | Not Started |
| 4 | Issue invitations and links to a fixed audience | docs/plans/4-issue-invitations-and-links-to-a-fixed-audience.md | EP-3 | None | Not Started |
| 5 | Collect responses along condition paths | docs/plans/5-collect-responses-along-condition-paths.md | EP-4 | None | Not Started |
| 6 | Serve results and progress under the identity policy | docs/plans/6-serve-results-and-progress-under-the-identity-policy.md | EP-5 | None | Not Started |
| 7 | Remove responses by retention, withdrawal, and erasure | docs/plans/7-remove-responses-by-retention-withdrawal-and-erasure.md | EP-5 | None | Not Started |

Status values: Not Started, In Progress, Complete, Cancelled.
Hard Deps and Soft Deps reference other rows by their # prefix (e.g., EP-1, EP-3).
A whole-child hard dependency requires that child to be Complete. If only a milestone's
accepted output is needed, name it explicitly (e.g., EP-1 M1) and explain it below.


## Dependency Graph

EP-1 through EP-5 form a chain, and every dependency in it is on a whole child.

EP-2 needs what EP-1 produces: the six packages, the dev shell, the pinned `keiro-dsl`
executable, the verified cohort, and the `docs/adr/` bundle.

EP-3 needs the skeleton from EP-2: the minimal `Instrument` aggregate it extends, the
migration plan, the store runner, the caller-identity and authorization ports, the request
receipt seam, and the problem-response type.

EP-4 needs the published revision and the instrument state row from EP-3, because an
invitation is tied to the revision that is current when it is issued and may be issued only
for an open instrument. It also needs the fact contract and outbox publisher that EP-3
introduces.

EP-5 needs the invitation from EP-4, because only an invited respondent can open a response
in this initiative, and the invitation commands that record that a respondent started and
submitted.

EP-6 and EP-7 both need the response events and tables from EP-5 and can proceed in either
order or in parallel. Between them there is an integration dependency and no blocking one:
they share one artifact, the list of tables that removal must clean.
Whichever is implemented second reconciles it: if EP-7 is first, EP-6 adds a drop for each
table it creates; if EP-6 is first, EP-7 inventories the tables EP-6 created. A catalog test
owned by EP-7 fails when a table holding an answer or a respondent is neither dropped nor
exempted, so the reconciliation cannot be forgotten.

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
records them in the first ADR. A later plan that needs a newer release changes them only
with an ADR that supersedes that record.

**Ports boundary.** EP-1 adds `scripts/check-ports-boundary.sh` and the recipe
`just ports-boundary-check`. Until a binding package exists, no `mondo-*` package may name a
Kikan service package among its declared dependencies. This is acceptance scenario 9, and
every later plan keeps it passing.

**Domain workspace.** `domain/mondo.keiro-workspace` and its members under `domain/mondo/`.
EP-1 seeds `shared.keiro`. EP-2 adds `instrument.keiro` and `read-side.keiro`. EP-3 extends
`instrument.keiro` and adds `contract.keiro`. EP-4 adds `invitation.keiro`. EP-5 adds
`response.keiro`. EP-7 adds `removal.keiro`, the withdrawal command in `response.keiro`,
and the command that records a withdrawal in `invitation.keiro`. Every change goes through `just keiro-check` and `just keiro-scaffold`
against the workspace, never against one member. Generated modules, which live under a
`Generated` path segment in `mondo-core/src/Mondo/`, are never edited by hand.

**Stream boundaries and identifiers.** One event stream per instrument (EP-2), per invitation
(EP-4), per response (EP-5), and per removal (EP-7). Identifiers are TypeIDs with the full
singular noun as prefix: `instrument`, `question`, `invitation`, `response`, `removal`. A
revision is addressed by its instrument and its number. The prefixes are provisional, as the
specification says, until EP-2 and the plans that introduce the others ratify them in an ADR.

**Where an answer may exist.** A cross-plan rule from spec section 17.2. An answer is written
only to the response's own stream and to tables that EP-7's drop registry names. No other
stream links or copies an answer. Timer payloads, outbox payloads, command receipts, logs,
and error bodies carry identifiers and never an answer. A response stream takes no snapshot.

**Caller identity.** `Mondo.Subject` in `mondo-core` (an opaque subject reference and a flag
that separates agents from people) and the `Authenticated` marker used in route types, both
defined by EP-2. The standalone adapter in `mondo-server` maps an operator-configured API
token to a caller. Every later route takes its caller from this port. A link holder is not a
caller: the link itself identifies the invitation.

**Authorization.** `Mondo.Authorization` in `mondo-core`, defined by EP-2: a function from a
caller, a permission, and an instrument to a decision. The standalone rule is ownership, and
the publish permission is never granted to an agent. EP-3 adds the publish permission's use,
EP-4 the ask permission, EP-6 the read-results permission, EP-7 the operator permission.

**Request receipts.** `Mondo.Receipt` in `mondo-core`, the table `mondo.command_receipts`,
and the handler seam `Mondo.Server.Seam`, all defined by EP-2. Every command route in every
later plan goes through the seam under the caller's `Idempotency-Key`. A receipt is scoped
to the caller's subject; EP-5 adds the scope of a link holder, which is the invitation. This is how spec
section 11's "every command is idempotent under a caller-supplied key" and section 12's "a
retried command publishes no second fact" are met. EP-7 deletes an erased person's receipts.

**Problem responses.** `Mondo.Api.Problem` in `mondo-api`, defined by EP-2, following
`mori://shinzui/haskell-jitsurei/docs/api-rfc9457-problem-details`. Later plans add codes and
never a second error shape.

**Application schema.** PostgreSQL schema `mondo`, migrations under
`mondo-migrations/migrations/application/` with a strict manifest. EP-2 creates the schema,
`mondo.instruments`, and `mondo.command_receipts`. EP-3 adds `mondo.revisions`,
`mondo.instrument_drafts`, and `mondo.instrument_state`. EP-4 adds `mondo.invitation_identity`, `mondo.invitation_links`,
and `mondo.invitations`. EP-5 adds `mondo.response_identity` and `mondo.responses`. EP-6 adds
`mondo.response_answers` and `mondo.response_path_steps`. EP-7 adds `mondo.removal_audit` and
`mondo.removal_streams`.

**Revision definition.** `Mondo.Instrument.Definition` in `mondo-core` and the table
`mondo.revisions`, defined by EP-3: the questions, answer domains, conditions, and consent
text of one revision. Rows are written in the transaction that publishes the revision and
never change. EP-4 reads the current revision number, EP-5 validates answers and computes
paths against a definition, and EP-6 shapes results from it. The encoding tags each branch
rule with its kind, so that a decision program can be added later without changing stored
revisions.

**Instrument state row.** `mondo.instrument_state`, defined by EP-3 and written in the
transaction of each instrument command: state, current revision, identity policy, default
deadline, and the settings EP-5 to EP-7 read (voluntary, minimum group size, retention
period). EP-4 and EP-5 check it inside their own append transactions, so that a closed
instrument accepts no invitation and no answer.

**Facts.** The contract `mondo.v1` in `domain/mondo/contract.keiro`, the producer
`Mondo.Integration.Producer` in `mondo-core`, and the outbox publisher with its webhook sink
in `mondo-workers`, all defined by EP-3. EP-4, EP-5, and EP-7 add their events to the
contract. A fact is enqueued in the transaction of the command that causes it.

**Durable timers.** EP-4 starts the Keiro timer worker in `mondo-worker` and owns the timer
handler registry `Mondo.Workers.Timers`. EP-7 adds the retention and removal-resume kinds to
it. A response has no timer of its own before EP-7: its deadline is its invitation's.

**Invitation progress.** The invitation records whether its respondent has started and
submitted. EP-4 defines the commands that record it. EP-5 owns the worker that issues them
from response events. This worker is the only place where an invitation and a response are
joined, which is where the confidential policy will later need a different mechanism. The
join itself is the table `mondo.response_identity`, owned by EP-5; neither stream holds the
other's identifier. EP-4 keeps the in-transaction checks of invitation commands in
`Mondo.Invitation.Precondition`, and EP-5 extends the ones that end an invitation so that an
invitation never ends over a submitted response.

**Response projection.** EP-5 owns the projection writer over response events and the table
`mondo.responses`. EP-6 adds `mondo.response_answers` and `mondo.response_path_steps` as
further targets of the same writer and the same rebuild group. EP-7 wraps the invitation and
response writers so that an event of a stream awaiting removal writes nothing.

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

**Representative early checks.** Three interfaces are uncertain, and each has an owner and
runs before dependent work expands. EP-2's fourth milestone proves the request receipt
against the released command runner with concurrent identical requests. EP-3's first
milestone proves that the revision definition can be declared in the Keiro DSL and round-trips
through the generated harness. EP-7's first milestone proves on the pinned cohort that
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

No child plan has started. EP-1 is the first eligible plan and has no prerequisite.

Two gates belong to the initiative and to no single child:

- [ ] Standalone acceptance: with only PostgreSQL running, `scripts/http-conformance` passes
      every suite, and together they demonstrate scenarios 1, 2, 4, 5, 8, and 9 and the
      attributed parts of scenario 7 of `docs/initial-spec.md` section 15.
- [ ] The specification is reconciled: `docs/initial-spec.md` and `README.md` state what is
      built, and each provisional answer below is either ratified in the specification's
      section 16 or replaced.


## Surprises & Discoveries

These findings from research on 2026-12-16 affect more than one child plan.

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
  command. Evidence: `docs/user/keiro-dsl-aggregates.md` in `mori://shinzui/keiro`.
- `Keiro.Projection.runDomainCommandWithCatalogProjectionsGuarded` runs a command, its inline
  projections, and a precondition in one transaction. EP-2's receipt seam and the
  cross-aggregate checks of EP-4 and EP-5 are built on it, as Shiori's are.
- Keiro's outbox keeps a delivered row until its garbage collection runs. Under the
  attributed policy a fact names a subject, so EP-7 must remove those rows too. Evidence:
  `docs/user/outbox.md` in `mori://shinzui/keiro`.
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
  Rationale: The owner asked for the Seihou Keiro scaffolding. No recipe exists; the module
  is what the blueprint itself builds on. Child plans give checkpoints that one agent session
  does not.
  Date: 2026-12-16

- Decision (provisional, open decision 7): Alone, a caller authenticates with an API token
  the operator configures. A token names a subject, says whether it is a person or an agent,
  and may name the person an agent acts for.
  Rationale: The specification's section 14 already names API tokens for the standalone
  column. The port is fixed; only the adapter is provisional.
  Date: 2026-12-16

- Decision (provisional, open decision 8): One deployment serves one organization. No stream
  name, table, or route carries a tenant key.
  Rationale: The specification describes a standalone deployment as Mondo and its database.
  This is the answer that is hardest to change later, so EP-2 must not start until the owner
  has seen it.
  Date: 2026-12-16

- Decision (provisional, open decision 1): The identity policy type has three values, and
  creating an instrument with a policy other than attributed is refused with a stable code.
  Changing the policy is refused once the instrument has been opened.
  Rationale: No confidential instrument may be built before open decision 1 is settled, and
  the anonymous policy raises the same question of how a respondent resumes without a link
  to a person. Refusing after opening is stricter than the specification's "after a response
  has been saved" and implies it.
  Date: 2026-12-16

- Decision (provisional, open decision 14): Limits are configuration with defaults: 200
  questions in a revision, 100 options in a choice question, 10,000 characters in a text
  answer, 1,000 subjects in one issuance call, and 1 MiB in a request body.
  Rationale: Some bound must exist before the first route accepts input.
  Date: 2026-12-16

- Decision (provisional, open decision 11): Keep the BSD-3-Clause `LICENSE` files and Cabal
  metadata that the seed writes. The repository stays private.
  Rationale: The files are managed outputs of the module. Keeping them decides nothing about
  distribution.
  Date: 2026-12-16

- Decision (provisional, open decisions 9 and 10): A closed instrument is not reopened, and
  a submitted response is not amended.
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
  that the API takes in a request header; the operator may configure a URL template that the
  token is placed in.
  Rationale: Both a Kafka topic and the response form belong with the excluded work. The
  form is designed with the public endpoint, which must serve it for embedding. A token in a
  URL path would reach access logs and trace attributes.
  Date: 2026-12-16

- Decision: Child plans record further provisional readings of the specification, for the
  owner to confirm or overturn before the plan that holds each one starts. EP-3: settings and
  the identity policy are fixed once an instrument is opened, opening requires a retention
  period, and the instrument's deadline is a default for invitations and closes nothing.
  EP-4: inviting a subject whose invitation has ended creates no second invitation. EP-6: the
  minimum group size governs aggregates and the read for a program, and on a voluntary
  instrument everyone who has not submitted is one count. EP-7: the retention period runs
  from submission or expiry, or from opening while a response is in progress, and erasing a
  person leaves instruments they own untouched.
  Rationale: Each is needed to write code and none is settled by the specification. Listing
  them here puts them in one place for review.
  Date: 2026-12-16


## Outcomes & Retrospective

(To be filled during and after implementation.)
