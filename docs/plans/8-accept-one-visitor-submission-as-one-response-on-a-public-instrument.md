---
id: 8
slug: accept-one-visitor-submission-as-one-response-on-a-public-instrument
title: "Accept one visitor submission as one response on a public instrument"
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
      at: 2026-12-17T00:05:24Z
      mode: "update"
      note: "Align projection writes, consent, receipt suppression and both retention paths with MP-1."
    - model: "claude-opus-5-5"
      harness: "claude-code"
      at: 2026-12-17T00:13:38Z
      mode: "implement"
      note: "Implement the visitor response command, projections and public access"
  reviews:
    - model: "gpt-6.3-astra"
      harness: "codex-cli"
      at: 2026-12-17T00:05:24Z
      verdict: "approved"
      note: "The one-event visitor path now covers authority, projections, concurrent retries and deletion after replay."
---

# Accept one visitor submission as one response on a public instrument

This ExecPlan is a living document. The sections Progress, Surprises & Discoveries,
Decision Log, and Outcomes & Retrospective must be kept up to date as work proceeds.
If durable project context changes, update or create ADRs in docs/adr/ in the same change.
Record friction met while implementing in the friction-log bundle as it occurs (see FRICTION.md).


## Purpose / Big Picture

After this plan an instrument can be marked public, and Mondo can accept a visitor's whole
submission as one response. A visitor is someone with no account and no invitation, for
example a person filling in the form on a landing page.

A person who owns an instrument sets its public access through the authenticated API: whether
visitors may answer, which page origins may use the form, and the limits later plans enforce.
The core then offers two functions. One reads the form of a public instrument. The other
takes a visitor's answers and, in one command, creates one response that is already
submitted. The owner sees that response in the instrument's results. The webhook receives one
fact that names the instrument and no person. The response's retention timer is set in the
transaction that creates it.

This plan adds no route that a visitor can reach. The unauthenticated listener comes in the
next plan, so the write path is proved against the database first. A reader can see it work
by running the test suite this plan adds: it marks an instrument public over HTTP, submits as
a visitor through the core function, and reads the count back over HTTP.


## Progress

- [x] M1: `Response` accepts `SubmitVisitorResponse` from the missing state and goes straight
      to submitted. The generated harness round-trips the new event, `just keiro-diff`
      reports that existing response history replays unchanged, and the conformance suite
      passes with `--behavior-complete`. (2026-12-16: `.artifacts/replay-impact.json` is
      `{"verdict":"replay-neutral"}`; Response behavior 35/35 filled; migration 0016 applies;
      `mondo-core-domain`, `mondo-migrations-test`, `mondo-workers-removal` and
      `mondo-server-authoring-replay` pass. The projected rows, timer and absent
      reservation are asserted by `mondo-server-visitor` in M3.)
- [x] M2: A person who owns an instrument sets and reads its public access over HTTP. An
      agent is refused. An invalid origin is refused with the problem named. The
      `public-access` Hurl suite passes. (2026-12-16: `scripts/http-conformance` passes all
      eight suites; `public-access` runs 28 requests. Instrument replay stays
      `replay-neutral`; `instrument_state_lookup` is version 3.)
- [x] M3: `readPublicForm` and `submitVisitorResponse` exist. A submission is validated in
      one step, recorded once under its key, refused when the instrument is not public and
      open, and publishes one fact with no subject and no answer. (2026-12-16:
      `mondo-server-visitor` passes: missing lookup secret, combined problems, a dropped
      skipped answer, replay across fingerprint rotation, key conflict, twenty concurrent
      submissions electing one response, one timer and no reservation, one answer-free fact
      matching `tests/contracts/response-submitted-visitor-v1.json`, an authority rebuild
      with no second timer or fact, and refusal after origins change, access turns off, a
      revision is published or the instrument closes. Log and span assertions move to the
      public endpoint, where visitor input first reaches a log.)
- [x] M4: The owner's results, the read of one response, the program read and progress
      include visitor responses. Progress reports them as a separate total. (2026-12-16:
      `mondo-server-visitor` reads one invited and two visitor submissions with minimum
      group one as three results, totals 1, 1, 1 and 2, and kind `visitor` with no
      subject. `results-acceptance.py` cannot create a visitor until the public endpoint
      exists, so the suite carries this check.)
- [x] M5: A visitor response past its retention period is removed by the existing removal
      routine, and the scan of every `kiroku`, `keiro` and `mondo` table finds nothing of it.
      (2026-12-17: `mondo-workers-removal` removes one visitor by its timer and one by the
      fallback scan; a stale timer and an early timer remove nothing; both disappear from
      every read with workers paused; a retry with the original key conflicts during
      suppression and after deletion; a pending rebuild and delayed redelivery write nothing
      back; the spent keys expire; the scan then finds neither marker nor identifier.
      Migration `0017-remove-visitor-responses-without-an-invitation.sql` allows a response
      target without an invitation. ADR-18 is Accepted; ADR-19 to ADR-21 are written.)


## Surprises & Discoveries

- 2026-12-16: Adding `VisitorRespondent=visitor` to the shared `RespondentKind` enum made
  `just keiro-diff` report `EnumCtorAdded` on `ResponseOpened.respondentKind` and a replay
  verdict of `affected`, because that enum is part of the stored `ResponseOpened` payload.
  Following this plan's recovery rule, the enum value was removed. `VisitorResponseSubmitted`
  carries no respondent kind, so `visitor` exists only on the read side: the text written to
  `mondo.responses.respondent_kind` and returned by the owner's reads. The diff is then
  `replay-neutral`.

MP-1 schedules timers in its live authority writer after inserting the state row.
Both worker paths currently require a reservation. A visitor needs explicit coverage
in both, including recovery when the timer is missing.


- 2026-12-17: The removal worker in `runWorkers` runs only when `MONDO_REMOVAL_DATABASE_URL`
  names the destructive connection, and otherwise starts nothing and says nothing. The
  visitor removal case sets it before its final wait so the production sweep finishes the
  jobs; earlier cases still call `finishRemoval` by hand. Recorded as
  [FRIC-8](../friction-log/8-the-worker-runner-silently-skips-removal-without-a-destructive-connection.md).

- 2026-12-17: Suppression deletes only the authority rows; a response's answers and path
  steps stay until the physical deletion. A redelivery check during suppression therefore
  has to rebuild the views first, as the invited proof already did.

- 2026-12-17: `tests/api/results-acceptance.py` and `tests/api/removal-acceptance.py` compare
  whole progress objects, so each gained `"visitorSubmissions": 0`. Zero is always
  disclosed, so the new total is present on every progress read.


## Decision Log

- Decision: The respondent kind `visitor` is not a value of the DSL enum `RespondentKind`.
  It is a read-side value only, written by the response view for `VisitorResponseSubmitted`.
  Rationale: Adding it to the enum changed the schema of the stored `ResponseOpened`
  payload, which the replay gate forbids, and no event needs it.
  Date: 2026-12-16

- Decision: Public access is one command on Instrument, `SetPublicAccess`, that carries the
  whole settings record as one versioned JSON value.
  Rationale: In the Keiro DSL an event declared as `fields(Command)` copies its command. A
  later field added to a flat command would change the event's shape and need an upcaster.
  A JSON value in which an absent field takes its default does not. The revision definition
  is stored the same way.
  Date: 2026-12-16

- Decision (provisional): Setting public access needs the publish permission, so an agent is
  refused. It is accepted while the instrument is a draft or open, and refused once closed.
  Rationale: Marking an instrument public opens a write path to anyone. Turning it off must
  work while the instrument is open, because that is the owner's way to stop a flood without
  closing, and closing is permanent.
  Date: 2026-12-16

- Decision: A visitor's response is created by one command, `SubmitVisitorResponse`, whose
  event holds the answers and the path. It is not opened, saved and submitted in three
  events.
  Rationale: `docs/initial-spec.md` section 17.4 says an accepted submission is one command
  that creates one response stream. One event also means one thing to delete.
  Date: 2026-12-16

- Decision (provisional): In a one-step submission, an answer to a question that the
  computed path skips is dropped before validation and is not stored. The invited flow keeps
  refusing such an answer.
  Rationale: A single page shows every question, so a visitor cannot know which the path
  will skip. The path is still a function of the answers alone.
  Date: 2026-12-16

- Decision: A visitor's receipt is scoped to the instrument, and a visitor's explicit key must be at
  least 16 characters long.
  Rationale: A visitor has no identity to scope a receipt to. Two visitors must not collide
  on a short key by accident, because the second would be treated as a replay of the first.
  Date: 2026-12-16

- Decision (provisional): Progress keeps `asked`, `started` and `submitted` for invitations
  and adds `visitorSubmissions` as a separate total.
  Rationale: A visitor was not asked. Each of the three existing totals is a subset of the
  one before it, and adding visitors to `submitted` would break that.
  Date: 2026-12-16

- Decision: The owner-read acceptance for visitors (three results, totals 1, 1, 1 and 2) lives
  in `mondo-server-visitor`, not in `tests/api/results-acceptance.py`.
  Rationale: No HTTP route accepts a visitor until the public endpoint exists, and the suite
  can call `submitVisitorResponse` directly against the same store.
  Date: 2026-12-16

- Decision: The log and exported-span assertions for distinctive visitor answers move to the
  public endpoint's plan.
  Rationale: This plan adds no route that receives visitor input, so no server log line or
  span can carry it yet; the endpoint is where the assertion has something to observe.
  Date: 2026-12-16

- Decision: `dropReceipts` turns a visitor receipt into a spent key in place, before the
  delete by resource, rather than deleting it.
  Rationale: The row is then never absent within its window, so a concurrent retry's claim
  always conflicts; ADR-18 records the rule and its evidence.
  Date: 2026-12-17

- Decision: This plan sets the retention timer for a visitor response and extends the
  removal routine to a response with no invitation.
  Rationale: The removal plan's rule is that no response exists that retention never
  reaches. A timer added by a later plan would need a backfill.
  Date: 2026-12-16


## Outcomes & Retrospective

Revision 2026-12-16. Matched the shipped projection, coverage and removal paths.
Added the access snapshot and spent-key checks needed by both downstream branches.

Outcome 2026-12-17. A visitor's submission to a public instrument is one command and one
event, admitted under the instrument's lock in the append transaction, recorded once under an
instrument-scoped keyed digest, published as one subject-free fact, read by the owner beside
invited responses, counted separately in progress, and removed by retention without an
invitation. An owner sets public access over HTTP. The domain needs no change from the public
endpoint plans: they call `readPublicForm` and `submitVisitorResponse` and supply the key
source and the access snapshot they checked.

What remains for the endpoint: the log and span assertions for visitor input, and the
results acceptance over HTTP, both of which need a route that accepts a visitor.

Lessons. The replay gate caught a stored-schema change on the first DSL edit, which is
exactly what it is for; read-side-only values belong outside shared event enums. Checking a
milestone's DSL change with `just keiro-conformance` before committing would have kept the
public-access expectations and the diagrams in the milestone that caused them.

Friction. [FRIC-7](../friction-log/7-creating-a-migration-yields-an-unnamed-file-that-breaks-the-migrate-cli.md)
stays logged: it belongs to `mori://shinzui/pg-migrate`, and filing an issue there is outside
this plan. [FRIC-8](../friction-log/8-the-worker-runner-silently-skips-removal-without-a-destructive-connection.md)
is resolved: the removal worker now says on stderr when it is disabled.

Acceptance: `nix develop -c just check` exits zero on 2026-12-17, including
`scripts/http-conformance` with all eight suites, `mondo-server-visitor` and
`mondo-workers-removal`.


## Context and Orientation

The repository root is the working directory for every command. This plan is the first child
of
[`docs/masterplans/2-serve-landing-pages-public-instruments-behind-an-abuse-resistant-endpoint.md`](../masterplans/2-serve-landing-pages-public-instruments-behind-an-abuse-resistant-endpoint.md).
It starts only when every child of
[`docs/masterplans/1-bootstrap-mondo-the-invited-spine-on-the-keiro-runtime.md`](../masterplans/1-bootstrap-mondo-the-invited-spine-on-the-keiro-runtime.md)
is Complete, including
[`docs/plans/7-remove-responses-by-retention-withdrawal-and-erasure.md`](7-remove-responses-by-retention-withdrawal-and-erasure.md).
The prerequisite passed at `c0bf9f6` on 2026-12-16. Start with the application
manifest through `0015-store-response-retention-clocks.sql`. Preserve MP-1's
invited fixtures, opaque timers, replay fences and separate deletion role.

Mondo is a Haskell service on the Keiro runtime, an event-sourcing framework over the Kiroku
event store in PostgreSQL. Its domain is declared in a small language, the Keiro DSL, in
files under `domain/mondo/`, and a tool, `keiro-dsl`, generates Haskell from them into
`mondo-core/src/Mondo/`. A generated module lives under a `Generated` path segment and is
never edited by hand. The service has six packages: `mondo-core` (domain), `mondo-api`
(route types), `mondo-server` (HTTP handlers and the `mondo-server` executable),
`mondo-workers` (projections, timers and fact delivery, the `mondo-worker` executable),
`mondo-migrations` (the `mondo-migrate` executable) and `mondo-client`.

What exists when this plan starts, and what this plan uses of it:

- Three aggregates, each with one event stream per instance, declared in
  `domain/mondo/instrument.keiro`, `domain/mondo/invitation.keiro` and
  `domain/mondo/response.keiro`. An aggregate is the unit that decides whether a command is
  accepted. `Instrument` has the states `Missing`, `Draft`, `Open` and `ClosedState`.
  `Response` has `Missing`, `InProgress`, `SubmittedState`, `ExpiredState` and
  `WithdrawnState`.
- `domain/mondo/shared.keiro`, which declares identifiers and the enums `IdentityPolicy`,
  `SubjectKind`, `RespondentKind` (person, agent, link holder) and `CollectionMode` (form,
  API, conversation). It also declares `Definition` as a *mapped opaque* value: a Haskell
  type with its own versioned JSON codec that the DSL carries without looking inside.
- `Mondo.Instrument.Definition` in `mondo-core`: `Definition`, `Question`, `AnswerDomain`
  with eight cases, `Condition`, and `ValidDefinition`. The table `mondo.revisions` holds one
  immutable definition for each instrument and revision number.
- `mondo.instrument_state`, one row per instrument with its owner, state, current revision,
  identity policy, default deadline, voluntary flag, minimum group size and retention days.
  It is written inline, in the transaction of each Instrument command.
  `Mondo.Instrument.Persistence.loadAuthorityShared` reads it under a shared row lock and
  returns an `InstrumentAuthority`.
- `Mondo.Response.Answer` (`Answer`, `AnswerProblem`, `validateAnswer`) and
  `Mondo.Response.Path` (`AnswerPatch`, `PatchEntry`, `computePath`, `normalizePatch`,
  `submissionProblems`). A *path* is the ordered list of a revision's questions with, for
  each, whether it was asked and why. `normalizePatch` refuses an answer to a skipped
  question with the code `answer_question_skipped`, and a missing required answer is
  `answer_required`.
- `Mondo.Response.Command.runResponseCommand`, which runs a Response command with its inline
  projections and a *guard*. A guard is a check inside the transaction that appends the
  event, and it can cancel the append.
- `mondo.response_state`, written inline with each Response event, and the views
  `mondo.responses`, `mondo.response_answers` and `mondo.response_path_steps`, written by a
  subscription in `mondo-worker`. `mondo.response_identity` is the reservation that joins an
  invitation to its response. Its primary key is the invitation.
- `Mondo.Receipt` and the table `mondo.command_receipts`. A *receipt* records that a command
  was accepted under a caller's `Idempotency-Key`, so that a retry returns the first result
  and appends nothing. `ReceiptActor` scopes a receipt to a bearer caller, a link's
  invitation, or an operator.
- `Mondo.Integration.Producer` and the contract for channel `mondo.v1` in
  `domain/mondo/contract.keiro`. A *fact* is a public event delivered to the operator's
  webhook. `prepareResponseSubmitted` builds the `response.submitted` fact, whose `subject`
  is optional.
- `Mondo.Results.Reader`, `Mondo.Results.Query`, `Mondo.Results.Responses` and
  `Mondo.Results.Progress`, the owner's reads. `submittedResponses` joins
  `mondo.responses`, `mondo.response_identity` and `mondo.response_state`.
- `Mondo.Removal` with `beginRemoval`, `finishRemoval`, `removalDrops` and
  `removalExemptions`, the timer kinds `response-retention` and `removal-resume`, the table
  `mondo.timer_targets`, and the test suite `mondo-workers-removal`, which scans every table
  of the `kiroku`, `keiro` and `mondo` schemas for traces of a removed response.
- `Mondo.Authorization.authorize`, with the permissions `Draft`, `Publish`, `Ask` and
  `ReadResults`. The owner holds all four, and `Publish` is denied to an agent.
  `Mondo.Instrument.AuthoringApi` and `Mondo.Instrument.AuthoringHandler` hold the authoring
  routes under `/instruments/{instrumentId}/`.
- `Mondo.App.Settings` with the `Limits` record, `scripts/http-conformance`, which starts
  the real server and worker against an isolated migrated database,
  `tests/api/run-instruments`, which drives the suites, and `hurl-workbench.dhall`.

The service contract is [`docs/initial-spec.md`](../initial-spec.md). Sections 3, 6, 7, 9,
10, 12, 13 and 17.4 govern this plan. Terms:

- A **public instrument** is one whose owner has turned public access on. It accepts a
  submission from a caller with no identity while it is open.
- A **visitor** is whoever submits to a public instrument. Mondo does not know them at all.
- An **origin** is a scheme, a host and an optional port, such as `https://www.example.com`.
  A browser sends it in the `Origin` header.
- A **one-step submission** carries every answer at once, with the revision the visitor was
  shown.

Decisions that bind this plan:

- [Keep structured questioning in one bounded context](../adr/mondo-bounded-context.md).
  Three aggregates. Every writer consults current authority in the append transaction, and
  no delayed projection grants admission. This plan adds no aggregate.
- [Authorize instrument operations by ownership](../adr/8-authorize-instrument-operations-by-ownership.md).
  A missing instrument and another owner's instrument get the same `404`.
- [Store accepted command receipts with the append](../adr/9-store-accepted-command-receipts-with-the-append.md).
  The receipt is claimed inside the guarded append and commits with the event.
- [Freeze reviewed revisions and question domains](../adr/10-freeze-reviewed-revisions-and-question-domains.md).
  A response belongs to one revision for its whole life.
- [Deliver committed facts through a signed webhook](../adr/11-deliver-committed-facts-through-a-signed-webhook.md).
  The exact public body is saved in `mondo.fact_deliveries` in the guarded transaction.
- [Validate answers against the pinned revision](../adr/14-validate-answers-against-the-pinned-revision.md).
  This plan follows its rules for kinds, bounds and conditions, and departs from it in one
  place, recorded in the Decision Log: an answer to a skipped question is dropped.
- [Reserve one response per invitation](../adr/15-reserve-one-response-per-invitation.md)
  and
  [Disclose results from submitted response projections](../adr/16-disclose-results-from-submitted-response-projections.md).
  Both assume a response has an invitation. Milestone 4 revises the reads and updates
  ADR-16.
- [Suppress and hard delete responses from a worklist](../adr/17-suppress-and-hard-delete-responses-from-a-worklist.md).
  One transaction records the audit, writes the worklist and suppresses reads. A worker then
  hard-deletes with a dedicated database login and verifies. Retention is computed from a
  stored clock, and a response that is due is unavailable even while workers are paused.
  Read it before Milestone 5.
- [Proposed visitor retry rule](../adr/18-prevent-visitor-replays-after-removal.md).
  Suppression must remove the result and prevent reuse of its key through expiry.

Standards to read before changing a `.keiro` member that already has history:
`mori://shinzui/keiro-runtime-patterns/docs/keiro-evolution-and-rollout`,
`mori://shinzui/keiro-runtime-patterns/docs/keiki-event-schema-evolution` and
`mori://shinzui/keiro-runtime-patterns/docs/keiro-projection-catalogs`. Resolve each with
`mori path <uri>`. The platform's statement of this use case is
`mori://shinzui/kikan/okf/use-cases/concepts/UC-53`.

A rule from the MasterPlan binds every step: an answer is written to the response's own
stream and to tables the removal drop registry names. A receipt, a fact, a log line, a span
and a problem document never carry an answer. The served HTML form may
redisplay escaped fields from the same request, without a stored read.

User-level rules that apply: use `mori` to locate dependency sources, never search `/` or
`/nix/store`, write cross-repository references as `mori://` URIs, use Conventional Commits,
commit on the current branch, and stop a process only by the PID you saved when you started
it.


## Plan of Work

**Milestone 1: one command, one submitted response.** Leave `RespondentKind` in
`domain/mondo/shared.keiro` unchanged: adding a value there changes the stored
`ResponseOpened` payload (see Surprises & Discoveries). In `domain/mondo/response.keiro` add the
command `SubmitVisitorResponse` with the response, the instrument, the revision number, the
identity policy, the collection mode, the answers as an `AnswerPatch` under the wire name
`answers`, the path as a `StoredResponsePath` under the wire name `path`, the command
identifier and the time. It carries no subject, no run reference and no invitation. Name the time `submittedAt`. Declare
`VisitorResponseSubmitted = fields(SubmitVisitorResponse)` and an operation on
Response using `responseId via responseStream`. Add the command to the stream
selection in `Mondo.Response.Command.runResponseCommand`. Keep invited opening
restricted to the three original kinds, including in `Mondo.Integration.Producer`.

From `Missing`, accept the command when the revision number is positive and go to
`SubmittedState`. Reject it with `InvalidResponseRevision` when the number is zero. From
every other state answer with the no-op `ResponseUnchanged`. Declare the pair for every
state the aggregate has when this plan starts, because the conformance run requires a
declared outcome for every command in every state.

`scripts/check-keiro-coverage.jq` approves individual opaque fields. Inspect the
compiler's coverage reports and add only the new visitor answer field with the
existing v1 patch codec. Do the same in M2 for `PublicAccessSet` and its v1 codec.
Keep other warnings fatal. Update the affected `BehaviorHoles.hs` witnesses and
round-trip fixtures, including old histories. Run `just keiro-check`, `just keiro-scaffold` and `just keiro-diff`. The diff must report no
replay impact on the existing Response events. If it reports any, stop and follow the two
evolution standards named above before going on. Extend the domain suite
`mondo-core-domain` with a history that consists of the one new event and with the
transitions above.

In `mondo-core/src/Mondo/Response/Reservation.hs` extend `applyResponseState`.
Insert a submitted visitor row with zero saves, both `opened_at` and `submitted_at`
set to the event time and `retention_due_at` computed from that time plus the
instrument's positive retention days in 24-hour periods. In
`Mondo.ProjectionCatalog.ProjectionCatalogHoles` extend `responseTarget` for the
replay fence and call `scheduleResponseRetention` in `applyResponseAuthorityWriterLive`
after the insert. Replay only rebuilds state. In `Mondo.ResponseView.ReadModelHoles`
extend `applyResponseView` to write the submitted row with both timestamps,
`submitted_path`, zero projected saves, kind `visitor` and null subject and run
reference. Insert the answers and path steps in the same transaction. Redelivery
must leave one copy. Keep `Mondo.Response.Fold` exclusive to invited histories.
Verify a test event produces these rows, one opaque timer and no reservation.

Add one migration with `just new-migration`. It adds the nullable column `public_access`
(`jsonb`) to `mondo.instrument_state`, adds `visitor boolean NOT NULL DEFAULT false` to
`mondo.response_state` with a partial index on `(instrument_id, submitted_at)` where
`visitor` is true, replaces the two checks on `mondo.responses` so that the respondent kind
may be `visitor` and so that a link holder and a visitor are the two kinds with no subject,
and extends `command_receipts_actor_kind_check` to include `visitor` alongside
person, agent, link and operator. Permit null resource, command and fingerprint
fields only for suppressed visitor rows, with a check enforcing both shapes.
The response checks were declared without names. Find them with `\d mondo.responses` and
`\d mondo.command_receipts` in `psql`. Grant nothing new in
`mondo-migrations/runtime-grants.sql` unless a table is added.

**Milestone 2: public access on Instrument.** Add
`mondo-core/src/Mondo/Instrument/PublicAccess.hs`. `PublicAccess` has six fields: `enabled`,
`allowedOrigins`, `plainPost`, `proofOfWork`, `dailyCap` and `successUrl`. Its JSON decoder
at the HTTP boundary supplies defaults of disabled, no origins, plain posts off,
proof of work off, the configured default cap and no success URL. Require the
default cap to fit the configured maximum. Persist the effective settings.
Use stable versioned defaults for reading historical events, independent of
the running process's configuration. `Origin` is a parsed scheme, host and
optional port. `parseOrigin` accepts `https` for any host and `http` only for `localhost`,
`127.0.0.1` and `[::1]`, lower-cases the host, drops a default port, and refuses a path, a
query, a fragment, user information and a wildcard. `validatePublicAccess` takes the
`Limits` and returns either the list of problems or a `ValidPublicAccess`. The rules are: at
most 20 origins and no duplicates; `plainPost` needs at least one origin; `plainPost` and
`proofOfWork` are not both on, because a plain post carries nothing to work on; `dailyCap`
is at least 1 and at most the configured maximum; `successUrl` is an absolute `https` URL of at
most 2,048 characters whose origin is one of the allowed origins.

Add `limits.public-daily-cap` (default 1,000) and `limits.public-daily-cap-maximum` (default
100,000) to `Mondo.App.Settings`, with the environment names `MONDO_LIMIT_PUBLIC_DAILY_CAP`
and `MONDO_LIMIT_PUBLIC_DAILY_CAP_MAXIMUM`, and include them in the positive-limits rule.

Declare `PublicAccess` in `domain/mondo/shared.keiro` as a mapped opaque value with the
codec name `mondo.public-access.json` and version 1, the way `Definition` is declared, with
fixtures. In `domain/mondo/instrument.keiro` add `SetPublicAccess` with the instrument, the
actor, the actor's kind, the access value, the command identifier and the time, and the
event `PublicAccessSet = fields(SetPublicAccess)`. Add the rejection
`PublicAccessRequiresPerson=public-access-requires-person`. In `Draft` and in `Open`, reject
a command whose actor kind is not a person, and otherwise accept it and stay in the same
state. Reject it as not found from `Missing` and as closed from `ClosedState`.

Add the Instrument operation using its normal stream selection. Extend
`Mondo.Instrument.Event` command and event identity extraction, authoring,
the inline writer and the exhaustive view and fact cases. Changing access
alone publishes no fact. Make the inline writer of `mondo.instrument_state` store the value in `public_access`, add
`publicAccess :: Maybe PublicAccess` to `InstrumentAuthority`, and add the column to the
read model `instrument_state_lookup` in `domain/mondo/read-side.keiro`. That changes the
read model's version and shape fingerprint; the scaffolder reports the fingerprint to write.
An existing deployment must run `mondo-server adopt-projections` after this migration,
because the projection catalog changed. Say so in `README.md`.

Add two routes to `Mondo.Instrument.AuthoringApi`, mounted under
`/instruments/{instrumentId}/public-access`: a `PUT` in the same form as the settings route,
with an `Idempotency-Key`, and a `GET`. Use
`Mondo.Instrument.Authoring.loadOwnedAuthority` with `Publish` so ownership
is checked before reporting a delegated agent. Validate and claim through
`Mondo.Server.Seam`. Return the accepted settings for a matching request even after another update.
Fingerprint the submitted fields before resolving defaults and recover the
persisted value by the receipt's command ID from the Instrument stream. The `GET`
needs the `Draft` permission, so the owner and an agent acting for the owner may read the
settings. Before any value was set, it returns the defaults. Add the problem codes `public_access_requires_person` (403) and
`public_access_invalid` (422, with one entry per problem in `errors`) to
`Mondo.Api.Problem`. Regenerate the OpenAPI document. Extend the authenticated client,
`Mondo.Server.RequestLog.routeFor` and runner log assertions. Register
`tests/api/public-access.hurl` in `hurl-workbench.dhall` as `public-access` and run it from
`tests/api/run-instruments`.

**Milestone 3: reading the form and accepting a submission.** Add
`mondo-core/src/Mondo/Response/Visitor.hs`.

`readPublicForm` takes an instrument and returns its current form: the instrument, the
current revision number, the validated definition, the retention days and the public access
value. Read authority and that revision in one consistent snapshot with the
`instrument_authority` serving check, following `Mondo.Results.Reader.readSnapshot`.
A store or rebuild failure is dependency unavailable. It refuses with `FormUnavailable` when the instrument does not exist, is not open,
has public access off, or has an identity policy other than attributed. The four cases are
one value on purpose: no caller of this function can tell them apart.

`normalizeSubmission` is pure. It takes the limits, a validated definition and the visitor's
answers, and returns either every problem found or the answers to store together with the
path. It refuses a duplicate question, a question the revision does not have, and an entry
that is not an answer. It then walks the questions in authored order. A question whose
condition does not hold over the earlier asked answers is skipped, and an answer supplied
for it is dropped. An asked question's answer is checked with `validateAnswer`. An asked
required question with no answer is `answer_required`. The returned path is
`computePath` over the answers that were kept. Put this beside `normalizePatch` in
`Mondo.Response.Path`, and cover it in `mondo-core-definition` with the same fixtures the
invited flow uses, including a condition whose question the visitor answered anyway.

`submitVisitorResponse` takes the receipt keyring, the receipt window and a
`VisitorSubmission`: the instrument, the revision the visitor acknowledged, the answers, a
key, the collection mode and the access settings from the checked form.
The public handler must supply the snapshot it actually used. It proceeds in this order.

1. Read the form with `readPublicForm`. Refuse as unavailable, or as changed when the
   acknowledged revision or checked access differs from the current one.
2. Normalize the answers. Refuse with every problem.
3. Look up the receipt for the actor `VisitorActor instrument` and the key. A matching
   receipt means a replay: answer with the first response's identifier and `replayed` true.
   A receipt for different input is a key conflict.
4. Mint a response identifier and a command identifier, build the command with the
   normalized answers and the path, prepare the fact, and run the command with a guard.
5. The guard runs inside the append transaction. It reads the instrument's state row under
   the shared lock and refuses unless the instrument is still open, still public, still
   attributed and still on the acknowledged revision with the same access settings.
   Return unavailable for disabled access and changed for stale policy. Claim the
   receipt with the response ID as resource and enqueue the fact. The live writer
   schedules the timer in this transaction. A lost claim rolls the attempt back.
6. After a lost race re-read the winner. Recover only a matching live receipt.
   A mismatch or spent key conflicts. A missing verification key fails closed.

Add `VisitorActor` to `ReceiptActor` in `Mondo.Receipt`, stored with the actor kind
`visitor` and the instrument's identifier as the actor subject. The fingerprint covers the
revision and the canonical encoding of the normalized answers sorted by question. Add
`parseVisitorKey`, which accepts what `parseRequestKey` accepts and requires at least 16
characters. Use a tagged source for token, explicit and derived keys. Store only
a keyed digest in `request_key`, with a dedicated lookup secret common to all submitting processes.
Add optional `receipts.visitor-lookup-key` (`MONDO_VISITOR_LOOKUP_KEY`) to
`Mondo.App.Settings`. Require at least 32 random bytes for visitor writes,
fail closed without it and leave invited-only deployments unaffected. Compute
HMAC-SHA256 over length-framed instrument, key source and key material. Expose
a helper accepting the tagged material so HTTP callers never store a raw key.
Keep it stable through the receipt window, draining outstanding keys before replacing
it. Rotation of the fingerprint key is independent. Include the instrument in
`receiptScope` and `fingerprint`. In `queryReceipt` check suppression before
decoding the nullable result. Active rows must still have complete results.

Add `prepareVisitorResponseSubmitted` to `Mondo.Integration.Producer`. It builds the
existing `response.submitted` fact with the instrument, the revision and the response, and
with no subject. Set `DeliveryOrigin`'s response ID so removal can block and
purge delivery. Leave actor, recipient and invitation empty. The contract in `domain/mondo/contract.keiro` does not change. Add the
fixture `tests/contracts/response-submitted-visitor-v1.json`.

Add the test suite `mondo-server-visitor` to `mondo-server/mondo-server.cabal`, built on the
fixture module `mondo-server/test/ResponseHttpFixture.hs` that the authoring replay suite
uses. It currently exports only `verifyResponseSaveHttp`. Extract reusable app and
token setup and use `mondo-migrations:test-support` for the isolated store. Check
the queued bytes here and verify actual signed delivery in a worker fixture.
The new suite creates, publishes and opens an instrument over HTTP, sets public access over
HTTP, and calls the two functions directly. Its cases are listed under Validation and
Acceptance.

**Milestone 4: the owner's reads.** `submittedResponses` in `Mondo.Results.Reader` requires
a reservation row. Change it so that a response qualifies when it has a live reservation or
when its `mondo.response_state` row has `visitor` true. Keep every exclusion the removal
plan added. Change the lookup in `Mondo.Results.Responses` that finds a response's
instrument through the reservation, so that it finds a visitor response through
`mondo.response_state`. The read of one response returns the respondent kind `visitor` and
no subject. The bounded read for a program uses the same selection and needs no other
change.

Add `visitorSubmissions` to `ProgressTotals` in `Mondo.Results.Policy` and to
`ProgressResult` in `Mondo.Results.Api`. It counts the instrument's visitor responses in
the submitted state and is disclosed under the same minimum-group rule as any other count.
Use `disclosedCount` on unexpired live visitor rows, preserving the existing
`asked`, `started`, `submitted`, `notSubmitted` and voluntary invitation rules.
Update `Mondo.Results.Handler` and all constructors and client decoders. Update
[ADR-16](../adr/16-disclose-results-from-submitted-response-projections.md) with the changed
selection. Extend `tests/api/results-acceptance.py` or the new suite so that an instrument
with minimum group size one, one invited submission and two visitor submissions reports three responses in results
and the totals 1, 1, 1 and 2.

**Milestone 5: retention and removal.** In `mondo-core/src/Mondo/Response/Retention.hs`
extend both `dueResponses` and `applyResponseRetention`. Select due visitors by the
explicit flag and keep the reservation join for invited responses. Both the worker
scan and the timer must recheck submitted state, time due and any supplied stage
and deadline under lock. An absent reservation alone never proves a visitor.
Call `beginRemoval` with a new `VisitorRetention ResponseId`. Keep the invited
`PolicyRetention` and withdrawal paths intact.

In `mondo-core/src/Mondo/Removal.hs` recheck eligibility under the removal lock and
use the existing audit, suppression, resume timer and worker. Make `Target.invitation`
optional in the constructor, insert and decoder. In a forward migration allow
`mondo.removal_streams.invitation_id` to be null for response targets only.
Explicitly require non-null equality with `target_id` for invitation targets.
Migration 0015 already supports response timers. Do not create a second timer table.

Before `dropReceipts` deletes by resource, suppress visitor receipts for the targeted
responses in the same transaction. Clear resource, command, position, fingerprint
and fingerprint key ID, preserving only the instrument-scoped key digest, actor
kind, constant operation, suppression and expiry. The ordinary expiry sweep removes
these rows. A retry must conflict even while deletion is pending. Keep deletion
and suppression of all other receipt kinds unchanged.

Extend `mondo-workers/test-removal/Main.hs`. Use distinct fixtures for the timer
and the fallback scan. Advance the stored due time and the matching timer fixture
together for the timer case. Confirm a stale timer has no effect. Exercise
`projectLiveTarget` with delayed redelivery during suppression and after hard delete.
Reuse the lease, rebuild and `scanSchemas` checks from `verifyWorklist`.
Resolve [ADR-18](../adr/18-prevent-visitor-replays-after-removal.md) with this evidence.

Write the ADRs for public access on Instrument, for the visitor response as one command
with no invitation, and for the one-step rule on skipped questions. Update `README.md` and
the sections of `docs/initial-spec.md` this plan settles.


## Concrete Steps

After each change to a `.keiro` file:

```bash
nix develop -c just keiro-check
nix develop -c just keiro-scaffold
nix develop -c just keiro-diff
nix develop -c cabal test mondo-core:mondo-core-domain
nix develop -c just keiro-conformance
nix develop -c just diagrams
```

The diff report is `.artifacts/keiro-diff.json`, and the replay verdict is
`.artifacts/replay-impact.json`. Record the verdict for the Response and Instrument
aggregates in Progress.

Run the diff before committing each DSL change because the recipe compares to HEAD.
For each forward migration choose a distinct description. The first is shown below.

```bash
nix develop -c just new-migration "add public access and visitor responses"
nix develop -c just migration-plan
nix develop -c cabal test mondo-migrations:mondo-migrations-test
```

For the whole plan:

```bash
nix develop -c cabal test mondo-core
nix develop -c cabal test mondo-server:mondo-server-visitor
nix develop -c cabal test mondo-workers:mondo-workers-removal
nix develop -c just openapi
nix develop -c ./scripts/http-conformance
nix develop -c just check
```

Setting public access by hand against a running server, with a person's token:

```bash
curl -s -X PUT "http://127.0.0.1:8080/instruments/$INSTRUMENT/public-access" \
  -H "Authorization: Bearer $MONDO_OWNER_TOKEN" -H 'Idempotency-Key: public-1' \
  -H 'Content-Type: application/json' \
  -d '{"enabled":true,"allowedOrigins":["https://www.example.com"]}'
```

```json
{"enabled":true,"allowedOrigins":["https://www.example.com"],"plainPost":false,"proofOfWork":false,"dailyCap":1000,"successUrl":null}
```

Field names are this plan's to settle; the OpenAPI document is the record.

Commit after each milestone with a Conventional Commit message and these trailers:

```text
MasterPlan: docs/masterplans/2-serve-landing-pages-public-instruments-behind-an-abuse-resistant-endpoint.md
ExecPlan: docs/plans/8-accept-one-visitor-submission-as-one-response-on-a-public-instrument.md
Intention: intention_01ma06vyhjeg8b0wqk3erey3n1
```


## Validation and Acceptance

The plan is accepted when `nix develop -c just check` and
`nix develop -c ./scripts/http-conformance` exit zero and these hold.

Public access, in the `public-access` Hurl suite:

- A person who owns the instrument sets public access and reads the same value back. A
  `GET` before any `PUT` returns `enabled` false.
- An agent acting for the owner gets `403 public_access_requires_person` for the `PUT` and
  can read the settings with the `GET`. A different owner gets the same `404` as for an
  instrument that does not exist, for both.
- `http://example.com`, `https://example.com/path` and `https://*.example.com` as an origin
  each get `422 public_access_invalid` with the problem named. So does a success URL
  outside the allowed origins, and a daily cap of zero or above the maximum.
- The same key with the same body returns the first result. The same key with a different
  body gets `409 request_key_conflict`. A closed instrument gets `409 instrument_closed`.
- Public access is changed twice while the instrument is open, and both changes take
  effect.

Visitor submission, in `mondo-server-visitor`:

- A missing lookup secret prevents visitor admission. Two submitters sharing
  that secret find the same receipt after fingerprint rotation with previous keys.
- A submission with a valid answer to every asked question is accepted. The response's
  stream holds exactly one event. Results over HTTP count it.
- Twenty concurrent submissions with the same key and the same answers create one response,
  and every caller gets that response's identifier.
- The same key with different answers is a key conflict and creates nothing.
- An answer outside its domain and a missing required answer are refused together, each
  with its question named, and nothing is appended.
- An answer to a question that the path skips is accepted and dropped. It is absent from
  the event and from `mondo.response_answers`, and the stored path marks the question as
  not asked.
- A draft instrument, a closed instrument, an instrument with public access off and an
  unknown instrument are refused with the same value, by `readPublicForm` and by
  `submitVisitorResponse`.
- Public access is turned off between the read and the submission. The submission is
  refused. The same holds when the instrument is closed in between.
- A revision is published between the read and the submission. The submission is refused as
  changed, and a submission that acknowledges the new revision is accepted.
- The webhook fixture receives one `response.submitted` for an accepted submission. It has
  no `subject`, and its bytes contain neither the distinctive text answer nor the email
  address. A replay delivers no second fact.
- With the worker paused, progress reflects the new visitor immediately. Individual,
  aggregate and program reads require the projected submission. Verify them after
  catch-up, including the minimum group and voluntary cases. Rebuild without issuing
  a second timer or fact.
- Change only allowed origins or the automation settings between form check and append.
  The stale submission cannot commit.
- The distinctive answer and the email address appear in no server log line and in no
  exported span.

Removal, in `mondo-workers-removal`:

- A due response disappears from every read with workers paused. The timer and fallback
  scan each remove a visitor without an invitation. A stale timer removes nothing.
- A retry with the original key during suppression and after deletion creates no response,
  receipt result or fact. The spent key disappears at its original expiry.
- After the removal completes, the scan finds no row in any table of the three schemas that
  contains the sentence, the email address or the response's identifier, and a rebuild of
  every projection brings nothing back.
- The catalog test passes: every table of the `mondo` schema is in `removalDrops` or
  `removalExemptions`.

The early interaction check is Milestone 1. If the DSL cannot declare a command that
creates a stream in a state other than its first working state, or if the diff reports a
replay impact from the new enum value, stop and record it before Milestone 2.


## Idempotence and Recovery

Scaffolding is deterministic, and running `just keiro-scaffold` twice leaves the second tree
unchanged. Back up the database before an upgrade, stop the server and worker, apply
forward migrations and run `mondo-server adopt-projections` with the migration role.
Test that invited histories still read correctly before restarting. Check the migration
ledger after interruption and correct applied changes with a new migration. `SetPublicAccess` under the same key returns the
first result. `submitVisitorResponse` under the same key records once. A hard delete cannot
be undone, so the removal tests run only against the disposable database that
`scripts/http-conformance` and the test support create.

If Milestone 1 shows a replay impact, do not hand-edit generated code to hide it. Remove the
enum value, record the finding, and carry the respondent kind for a visitor in a way the
evolution standard allows.


## Interfaces and Dependencies

Prerequisite: every child of
`docs/masterplans/1-bootstrap-mondo-the-invited-spine-on-the-keiro-runtime.md` is Complete.
No new library.

What exists after this plan, for the plans that follow:

- `Mondo.Instrument.PublicAccess`: `PublicAccess` with the fields `enabled`,
  `allowedOrigins`, `plainPost`, `proofOfWork`, `dailyCap` and `successUrl`; `Origin`,
  `parseOrigin` and `originText`; `ValidPublicAccess` and `validatePublicAccess`.
  `InstrumentAuthority.publicAccess`.
- The routes `PUT` and `GET /instruments/{instrumentId}/public-access`.
- `Mondo.Response.Visitor`:

  ```haskell
  readPublicForm :: AppConfig -> InstrumentId -> IO (Either PublicFormRefusal PublicForm)

  submitVisitorResponse ::
    AppConfig -> ReceiptKeyring -> NominalDiffTime -> VisitorSubmission ->
    IO (Either VisitorRefusal VisitorAccepted)

  parseVisitorKey :: Text -> Maybe RequestKey
  ```

  `parseVisitorKey` validates an explicit key. Wrap the result with its source
  before constructing a submission. Provide a separate constructor for token
  nonces and a deferred key for tokenless HTML. Only the core derives a receipt
  digest from the tagged material after normalization.

  `PublicForm` holds the instrument, the revision, the `ValidDefinition`, the retention days
  and the `PublicAccess`. `VisitorSubmission` holds the instrument, the acknowledged
  revision, the answers, the tagged key, collection mode and checked public access. `VisitorRefusal` is one of
  unavailable, changed, invalid answers with their problems, key conflict, or dependency
  unavailable. `VisitorAccepted` holds the response identifier and whether it was a replay.
- `Mondo.Response.Path.normalizeSubmission`.
- The command `SubmitVisitorResponse`, the event `VisitorResponseSubmitted`, and the
  read-side respondent kind `visitor`.
- `mondo.response_state.visitor`, used for progress, retention and discard selection.
  Daily admission uses durable acceptance counts that survive removal.
- `visitorSubmissions` in progress.
- A removal request for a response with no invitation and a spent-key conflict
  through the original receipt expiry, including after a concurrent removal.

The plan
[`docs/plans/9-stand-up-the-isolated-public-endpoint-with-a-json-form-read-and-submission.md`](9-stand-up-the-isolated-public-endpoint-with-a-json-form-read-and-submission.md)
calls the two functions from its handlers. The plan
[`docs/plans/10-bound-public-intake-with-limits-and-a-built-in-automation-check.md`](10-bound-public-intake-with-limits-and-a-built-in-automation-check.md)
adds the daily cap inside the guard of `submitVisitorResponse`. The plan
[`docs/plans/12-discard-visitor-responses-singly-and-in-bulk.md`](12-discard-visitor-responses-singly-and-in-bulk.md)
adds discarding to the removal routine.
