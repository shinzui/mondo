---
id: 7
slug: remove-responses-by-retention-withdrawal-and-erasure
title: "Remove responses by retention, withdrawal, and erasure"
kind: exec-plan
created_at: 2026-12-16T05:48:34Z
intention: "intention_01m9yp1pqterkam6e98prekvdy"
master_plan: "docs/masterplans/1-bootstrap-mondo-the-invited-spine-on-the-keiro-runtime.md"
provenance:
  created_by:
    model: "claude-fable-5-2"
    harness: "claude-code"
    at: 2026-12-16T05:48:34Z
---

# Remove responses by retention, withdrawal, and erasure

This ExecPlan is a living document. The sections Progress, Surprises & Discoveries,
Decision Log, and Outcomes & Retrospective must be kept up to date as work proceeds.
If durable project context changes, update or create ADRs in docs/adr/ in the same change.
Record friction met while implementing in the friction-log bundle as it occurs (see FRICTION.md).


## Purpose / Big Picture

After this plan Mondo forgets. A response is removed when its instrument's retention period
has passed, when its respondent withdraws it, and when an operator tells Mondo that a person
was erased. Removed means gone: the events of the response are deleted from the event store,
every table row derived from them is deleted, counts in results drop accordingly, and neither
a later read nor a rebuild of any table from history brings anything back. What remains is
one audit record that says a removal happened, when, why, and how many streams it covered,
and that names no person, no response, and no answer.

A reader can see it work: submit a response with a distinctive sentence in it, erase the
respondent, and search every table of the database for that sentence and for the
respondent's reference. Nothing is found.


## Progress

- [ ] M1: A test on the pinned cohort removes one response and finds no trace of its answer,
      its respondent, or its identifiers in any table of the `kiroku`, `keiro`, and `mondo`
      schemas.
- [ ] M2: The removal routine exists with its audit record, its worklist, and its registry
      of drops. It resumes after an interruption and waits while Kiroku refuses a hard
      delete.
- [ ] M3: An operator erases a person, which removes that person's invitations, responses,
      and request receipts.
- [ ] M4: A respondent withdraws a response; it leaves results at once, one fact is
      published, and the response is then removed.
- [ ] M5: A response is removed when its retention period has passed, and the `removal` Hurl
      suite and the operator documentation are complete.


## Surprises & Discoveries

(None yet.)


## Decision Log

- Decision: A response is removed by a hard delete of its stream, from a worklist, by a
  routine that can be run again, after an event that records the decision.
  Rationale: `docs/initial-spec.md` section 17.2 requires it. Shiori set the pattern on this
  runtime in `mori://shinzui/shiori/okf/adrs/concepts/ADR-7`, and the standard
  `mori://shinzui/keiro-runtime-patterns/docs/kiroku-lifecycle-and-deletion` asks for an
  application-level decision event before any hard delete, because Kiroku records none.
  Date: 2026-12-16

- Decision: A removal is accepted at once and completed by the worker. The request makes the
  data invisible before it returns; the hard delete follows.
  Rationale: Retention and withdrawal are started by a timer and an event, not by a caller
  who can wait, and Kiroku may refuse a hard delete for as long as a rebuild runs. One
  asynchronous path serves all three causes.
  Date: 2026-12-16

- Decision (provisional): Erasing a person removes that person's invitations as well as
  their responses, and their request receipts. It does not touch instruments the person
  owns or drafted.
  Rationale: An invitation's stream holds the person's subject reference, so leaving it would
  leave the person. The specification's section 13 speaks of responses only; an author's
  record of what they published is a different question, which this plan flags and does not
  answer.
  Date: 2026-12-16

- Decision (provisional): The retention period runs from the moment a response was submitted
  or expired, and from the moment it was opened while it is still in progress.
  Rationale: The specification says a response past its retention period is removed and does
  not say from when. This rule leaves no response that retention never reaches.
  Date: 2026-12-16

- Decision: The audit record holds the cause, the times, who asked when a person asked, and
  a count of streams. The worklist that names the streams is deleted when the removal
  completes.
  Rationale: The specification requires an audit row that names no removed data.
  Date: 2026-12-16

- Decision: Every table in the `mondo` schema is either in the drop registry or on a list of
  exemptions with a reason, and a test fails for a table that is in neither.
  Rationale: The failure this prevents is a table added later that silently keeps answers.
  Date: 2026-12-16

- Decision: Alone, erasure is a route for the operator. No inbox consumer is built.
  Rationale: How erasure reaches Mondo is open decision 3 of the specification. The command
  behind the route is the port; a binding can later call it from a message.
  Date: 2026-12-16


## Outcomes & Retrospective

(To be filled during and after implementation.)


## Context and Orientation

The repository root is the working directory for every command. This plan is the seventh
child of
[`docs/masterplans/1-bootstrap-mondo-the-invited-spine-on-the-keiro-runtime.md`](../masterplans/1-bootstrap-mondo-the-invited-spine-on-the-keiro-runtime.md)
and starts only when
[`docs/plans/5-collect-responses-along-condition-paths.md`](5-collect-responses-along-condition-paths.md)
is complete. It shares one artifact with
[`docs/plans/6-serve-results-and-progress-under-the-identity-policy.md`](6-serve-results-and-progress-under-the-identity-policy.md):
the list of tables that removal must clean. If that plan is complete, its tables
`mondo.response_answers` and `mondo.response_path_steps` exist and this plan registers drops
for them. If it is not, that plan adds its drops when it creates the tables.

What exists when this plan starts:

- Three aggregates, each one event stream per instance: `Instrument`, `Invitation`, and
  `Response`, declared under `domain/mondo/`. A response's stream holds its answers. An
  invitation's stream holds its respondent's subject reference. Neither holds the other's
  identifier.
- Tables in the `mondo` schema. About instruments: `instruments`, `instrument_drafts`,
  `instrument_state`, `revisions`. About invitations: `invitation_identity`,
  `invitation_links`, `invitations`. About responses: `response_identity`, which joins an
  invitation to its response; `responses`; and, if `docs/plans/6-serve-results-and-progress-under-the-identity-policy.md` is complete,
  `response_answers` and `response_path_steps`. And `command_receipts`, where a receipt for
  a respondent's command is scoped to the subject, or to the invitation for a link holder.
- `mondo.instrument_state.retention_days`, the retention period of each instrument.
- `Mondo.Workers.Timers`, a registry from a timer kind to a handler, with the timer worker
  running in `mondo-worker`; `Mondo.Workers.Registry`; the fact contract `mondo.v1` with
  `Mondo.Integration.Producer`; `Mondo.Authorization` with the permission `Operate`, held by
  a caller whose token marks it as an operator; `Mondo.Api.Auth` and `Mondo.Api.Link`; and
  `scripts/http-conformance`.

The service contract is [`docs/initial-spec.md`](../initial-spec.md). Sections 7, 13, and
17.2 govern this plan. Terms:

- A **hard delete** physically removes a stream and the events it owns from the event store,
  including from the store-wide ordering. It cannot be undone.
- A **history-retention lease** is a claim that some reader, for example a table being
  rebuilt, still needs old events. While any lease is live Kiroku refuses every hard delete.
- A **drop** is a statement that deletes the rows of one table that belong to a given
  invitation or response.
- The **worklist** is the list of streams one removal still has to delete.
- **Withdrawal** is a respondent taking a response back. **Erasure** is the removal of
  everything about one person. **Retention** is the period after which a response is removed
  without anyone asking.

Runtime facts, checked on 2026-12-16 against the sources in `mori://shinzui/kiroku` and
`mori://shinzui/keiro`. Confirm each against the pinned release.

- `Kiroku.Store.Lifecycle.hardDeleteStream :: (HasCallStack, Store :> es) => StreamName -> Eff es (Maybe StreamId)`
  removes the stream and the events it originated, including their rows in the store-wide
  ordering and links to them from other streams. It fails with `HistoryRetentionActive`
  before changing anything while a lease is live. It writes no audit record. The capability
  is `mori://shinzui/kiroku/okf/capabilities/concepts/CAP-8`, and leases are
  `mori://shinzui/kiroku/okf/capabilities/concepts/CAP-21`.
- The standard `mori://shinzui/keiro-runtime-patterns/docs/kiroku-lifecycle-and-deletion` says
  the normal application role should not hold `DELETE` on Kiroku's tables, and that an
  application-level decision event is appended before a hard delete.
- Keiro's outbox keeps a delivered row until its garbage collection removes it. The guide is
  `docs/user/outbox.md` in `mori://shinzui/keiro`; no document URI is registered for it yet.
  A fact about an invitation or a response names identifiers and, under the attributed
  policy, the subject, so a delivered row is a trace.
- `Keiro.Timer.cancelTimerTx` cancels a pending timer inside a transaction.

Also read `mori://shinzui/keiro-runtime-patterns/docs/kiroku-history-retention`,
`.../docs/kiroku-operational-invariants`, `.../docs/messaging-process-managers`, and
`.../docs/messaging-inbox`, which a later binding will use to deliver erasure requests.

ADRs in `docs/adr/` when this plan starts cover the cohort pin, the ports boundary, caller
identity, authorization, request receipts, the three streams, revisions, the fact contract,
link tokens, and validating answers outside the aggregate. Read them. The precedent in
another repository is `mori://shinzui/shiori/okf/adrs/concepts/ADR-7`. On 2026-12-16 the local
Mori registry indexes no OKF bundle for Shiori, so `mori path` does not resolve that handle;
the record is `docs/adr/7-erase-by-hard-delete-and-keep-an-audit-row.md` in
`mori://shinzui/shiori`, and its implementation is `shiori-core/src/Shiori/Erasure.hs` there.
Read both before Milestone 2. This plan writes an ADR for removal.

User-level rules that apply: use `mori` to locate dependency sources, never search `/` or
`/nix/store`, write cross-repository references as `mori://` URIs, use Conventional Commits,
commit on the current branch, and stop a process only by the PID you saved when you started
it.


## Plan of Work

**Milestone 1: prove the delete first.** Before building the routine, prove on the pinned
cohort that a hard delete leaves nothing. Add a test suite `mondo-workers-removal` under
`mondo-workers/test-removal/`. The test migrates an isolated database, creates an
instrument, an invitation for a subject with a distinctive reference, and a response with a
distinctive sentence as a text answer. It runs every worker until idle, so that projections,
the outbox, timers, and receipts have all written what they write. It then deletes the
derived rows by hand and calls `hardDeleteStream` on the response's stream and the
invitation's stream.

Then it scans. For every table in the schemas `kiroku`, `keiro`, and `mondo`, it counts the
rows whose text form contains the sentence, the subject's reference, the response's
identifier, or the invitation's identifier. The test passes when every count is zero.

Expect it to fail first, and treat each failure as a finding to record in Surprises &
Discoveries with the table's name. Likely places are delivered outbox rows, fired timers,
and request receipts. For each, find the supported way to remove the rows in the pinned
release and make it a drop. If the runtime offers none for one of its own tables, write the
SQL in the routine's transaction, record a friction entry, and file an improvement request
with the owning project. Do not go on to Milestone 2 until the scan is clean.

**Milestone 2: the routine.** Add the member `domain/mondo/removal.keiro` and register it.
Declare `RemovalId` with prefix `removal` and the enum of causes: retention, withdrawal, and
erasure. The aggregate `Removal` has two commands. `RequestRemoval` carries the removal, the
cause, the operator's subject when an operator asked, and the time. `CompleteRemoval` carries
the number of streams deleted and the time. Neither names a person who is removed, a
response, or an invitation.

Add a migration for `mondo.removal_audit` (removal, cause, requested by, requested at, stream
count, completed at) and `mondo.removal_streams` (removal, stream name, deleted at).

Add `mondo-core/src/Mondo/Removal.hs`. It exports `removalDrops`, a list in which each entry
names one table and gives the statement that deletes its rows for a set of invitations and
responses. Register a drop for `invitation_identity`, `invitation_links`, `invitations`,
`response_identity`, `responses`, `response_answers` and `response_path_steps` when they
exist, `command_receipts` by respondent scope, pending timers for the targets, and whatever
Milestone 1 found. It also exports `removalExemptions`, naming `instruments`,
`instrument_drafts`, `instrument_state`, `revisions`, `removal_audit`, and `removal_streams`,
each with its reason.

The routine has two halves. `beginRemoval` runs one transaction: it appends
`RemovalRequested`, writes the audit row and one worklist row for each target stream, and
runs every drop. From the moment it commits, no query returns the data, and no command is
accepted for those invitations and responses, because the rows their preconditions read are
gone. `finishRemoval` runs in the worker for each removal that is not complete. It waits
until every subscription has passed the position of the request, calls `hardDeleteStream`
for each worklist row not yet marked and marks it, treats a stream that is already absent as
deleted, and on `HistoryRetentionActive` stops and schedules itself again. When every row is
marked it runs the drops once more, verifies that no drop's table still holds a row for the
targets, appends `RemovalCompleted`, sets `completed_at` and the count, and deletes the
worklist rows.

Wrap the invitation and response projection writers so that an event of a stream named in
`mondo.removal_streams` writes nothing. Without this, a rebuild that starts between the two
halves would bring the rows back until the delete.

Follow the deletion standard on privileges: the role that serves requests holds no `DELETE`
on Kiroku's tables. Add an optional setting for a second connection that only
`finishRemoval` uses, and document the role it needs. In development it defaults to the
main connection.

Add the catalog test: it lists the tables of the `mondo` schema from the database and fails
for any that is in neither `removalDrops` nor `removalExemptions`.

**Milestone 3: erasing a person.** Add `Mondo.Removal.Api` and `Mondo.Removal.Handler`.
`POST /operator/erasures` needs the `Operate` permission and takes either a subject
reference or, for a link holder, an invitation identifier. The handler finds the person's
invitations in `mondo.invitation_identity` and their responses through
`mondo.response_identity`, and calls `beginRemoval` with the cause erasure. It answers `202`
with the removal's identifier. A request that finds nothing to remove answers `200` and
records no removal, which is what makes a repeat harmless. `GET /operator/removals/{id}`
returns the cause, the times, the count, and whether the removal is complete or waiting on a
lease.

The request body names the person, so the route's receipt stores no fingerprint input, the
request log records no body, and the audit row records the operator and not the person.

**Milestone 4: withdrawal.** Add `WithdrawResponse` to `domain/mondo/response.keiro`, with
the state `Withdrawn`, accepted from in progress and from submitted. Add `RecordWithdrawn` to
`domain/mondo/invitation.keiro`, with the state `Withdrawn`. Add the routes
`POST /my/invitations/{id}/response/withdraw` and `POST /link/response/withdraw`.

Add `response.withdrawn` to the contract and the producer, with the same fields and the same
rule for naming the respondent as `response.submitted`. Extend the response projection
writer so that `ResponseWithdrawn` deletes the response's answer and path rows in the
projection's own transaction; from then on results do not count it.

Add `Mondo.Removal.Worker` in `mondo-workers`, registered in `Mondo.Workers.Registry`. Its
subscription over `ResponseWithdrawn` issues `RecordWithdrawn` to the invitation and calls
`beginRemoval` for the response's stream with the cause withdrawal. The same worker runs
`finishRemoval` for every incomplete removal, on a timer kind `removal-resume` that it
registers in `Mondo.Workers.Timers`.

The fact must be delivered before its outbox row is dropped. Order the worker so that
`beginRemoval` for a withdrawal runs only after the outbox reports the `response.withdrawn`
fact for that response as delivered or dead.

**Milestone 5: retention.** Add the timer kind `response-retention`, whose payload is the
response and the time it was scheduled for. Extend `Mondo.Removal.Worker` with a
subscription over `ResponseOpened`, `ResponseSubmitted`, and `ResponseExpired` that
schedules one such timer at the event's time plus the instrument's retention period. The
handler removes the response only when the retention period has in fact passed since the
response's newest change of state, and otherwise does nothing; it calls `beginRemoval` with
the cause retention.

Add `tests/api/removal.hurl` as the suite `removal`. Add a section "Removal and what it
does not reach" to `README.md`: what is removed, the role the second connection needs, that
a running rebuild delays completion, and that database backups and write-ahead logs are
outside the routine and are bounded by the operator's own backup retention. Write the ADR.


## Concrete Steps

For the early check:

```bash
nix develop -c cabal test mondo-workers:mondo-workers-removal
```

The scan at the heart of that test, for one table and one needle, is of this form:

```sql
SELECT count(*) FROM mondo.responses AS t WHERE t::text LIKE '%' || $1 || '%';
```

The test builds the list of tables from `information_schema.tables` for the three schemas,
so a table added later is scanned without anyone remembering to add it.

After each change to a `.keiro` file:

```bash
nix develop -c just keiro-check
nix develop -c just keiro-scaffold
nix develop -c cabal test mondo-core:mondo-core-domain
nix develop -c just keiro-conformance
```

For the whole plan:

```bash
nix develop -c cabal test mondo-core
nix develop -c cabal test mondo-migrations:mondo-migrations-test
nix develop -c cabal test mondo-server:mondo-server-test
nix develop -c cabal test mondo-workers
nix develop -c just openapi
nix develop -c ./scripts/http-conformance
nix develop -c just check
```

Erasing a person by hand, with an operator's token:

```bash
curl -s -X POST http://127.0.0.1:8080/operator/erasures \
  -H "Authorization: Bearer $MONDO_OPERATOR_TOKEN" -H 'Idempotency-Key: erase-1' \
  -H 'Content-Type: application/json' -d '{"subject":"user:ada"}'
```

```text
{"removalId":"removal_01...","cause":"erasure","streams":2,"state":"pending"}
```

A moment later `GET /operator/removals/removal_01...` answers with `"state":"complete"`.
Field names are this plan's to settle; the OpenAPI document is the record.

Commit after each milestone with a Conventional Commit message and these trailers:

```text
MasterPlan: docs/masterplans/1-bootstrap-mondo-the-invited-spine-on-the-keiro-runtime.md
ExecPlan: docs/plans/7-remove-responses-by-retention-withdrawal-and-erasure.md
Intention: intention_01m9yp1pqterkam6e98prekvdy
```


## Validation and Acceptance

The plan is accepted when `nix develop -c just check` and `nix develop -c ./scripts/http-conformance`
exit zero, the `removal` suite passes, and these hold. Together they are acceptance scenario
8 of the specification.

- Erasure. Two subjects submit. An operator erases one. That subject's response answers 404
  to the owner, `GET /my/invitations` for that subject is empty, results count one response,
  and progress counts one invitation. The other subject's response is unchanged.
- Nothing comes back. After the removal completes, the test rebuilds every projection from
  history and the erased response is still absent.
- Nothing remains. The scan of Milestone 1, run after an erasure through the real routine,
  finds no row containing the answer, the subject's reference, the response's identifier, or
  the invitation's identifier in any table of the three schemas.
- The audit record exists and contains none of those four values.
- Interruption. A test stops the routine after the first of two streams is deleted and
  starts the worker again. The removal completes, and the audit row counts two streams.
- Lease. A test holds a history-retention lease and requests an erasure. The data is
  invisible at once, the removal reports that it is waiting, and it completes after the
  lease is released.
- Withdrawal. A respondent withdraws a submitted response. Results stop counting it, the
  webhook receives one `response.withdrawn` fact that contains no answer, and the response
  is then removed as above. A link holder can do the same with their link.
- Retention. With a retention period shortened for the test, a submitted response is removed
  without any request after the period passes. A response still within its period is not.
- A caller without the operator flag gets `403` on both operator routes.
- The catalog test fails when a table is added to the `mondo` schema and named in neither
  list, and passes when it is named.

Reconcile the initiative's other open item while here: `docs/initial-spec.md` section 16,
item 3, still says how erasure reaches Mondo is open. Leave the decision to the owner, and
record in the MasterPlan what was built.


## Idempotence and Recovery

Both halves of the routine can be run again. `beginRemoval` for targets that are already
gone finds nothing and records nothing. `finishRemoval` skips worklist rows that are marked,
treats an absent stream as deleted, and runs the drops again before it completes. A removal
that waits on a lease is retried by its timer and needs no operator. A hard delete cannot be
undone: the only recovery from a mistaken erasure is a database backup, which is why the
route needs the operator permission and why the request is audited. Migrations are
forward-only.


## Interfaces and Dependencies

Prerequisite: `docs/plans/5-collect-responses-along-condition-paths.md` is Complete. No new library.

What exists after this plan:

- `Mondo.Removal`: `removalDrops`, `removalExemptions`, `beginRemoval`, and `finishRemoval`.
  Any later change that adds a table to the `mondo` schema names it in one of the two lists.
- The `Removal` aggregate in `domain/mondo/removal.keiro`, and the tables
  `mondo.removal_audit` and `mondo.removal_streams`.
- The command behind `POST /operator/erasures`, which is the erasure port of the
  specification's section 14. A binding that receives erasure requests as messages calls the
  same function from an inbox consumer.
- The states `Withdrawn` on the `Response` and `Invitation` aggregates, and the fact
  `response.withdrawn`.
- The timer kinds `response-retention` and `removal-resume`.
