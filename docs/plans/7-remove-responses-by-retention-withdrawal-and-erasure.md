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
  reviews:
    - model: "gpt-6.3-astra"
      harness: "codex-cli"
      at: 2026-12-16T09:46:29Z
      verdict: "changes-requested"
      note: "Withdrawal depends on webhook delivery and cleanup permits unsupported runtime writes. Reconcile with results and replay."
  revisions:
    - model: "gpt-6.3-astra"
      harness: "codex-cli"
      at: 2026-12-16T09:56:45Z
      mode: "update"
      note: "Make suppression independent of delivery and test supported cleanup, interruption, leases and rebuilds after results."
    - model: "gpt-6.2-sol"
      harness: "codex-cli"
      at: 2026-12-16T19:38:08Z
      mode: "implement"
      note: "Record owner-approved removal policy and verify the pinned runtime hard-delete boundary."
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
and that names no person, no response, and no answer. If the invitation survives,
its single use remains spent. Erasing the person also removes that reservation.

A reader can see it work: submit a response with a distinctive sentence in it, erase the
respondent, and search every table of the database for that sentence and for the
respondent's reference. Nothing is found.


## Progress

- [x] M1 (2026-12-16): `mondo-workers-removal` uses a migrated database, real
      workers and a loopback webhook. It verifies that the synthetic answer,
      subject and stream identifiers are absent from all `kiroku`, `keiro` and
      `mondo` base tables after two audited hard deletes. The scan also checks
      the hexadecimal encoding PostgreSQL uses for byte columns.
- [x] M2 (2026-12-16): The worker used the shared audit, worklist and drop
      registry. A live Kiroku lease held physical deletion, and an interrupted
      two-stream job resumed and verified both deletions.
- [x] M3 (2026-12-16): The HTTP suite exercised operator erasure and replay
      with workers paused, then verified physical deletion, receipt cleanup,
      a surviving respondent and the separation of database privileges.
- [x] M4 (2026-12-16): A withdrawal hid the response immediately. The suite
      checked rollback, signed delivery, disabled delivery, the delivery
      deadline and priority for overlapping operator erasure.
- [x] M5 (2026-12-16): Retention removed unfinished, submitted and expired
      responses and preserved one still within its period. The worker test
      checked the append guard and stale timer. The `removal` Hurl suite and
      operator documentation are complete.


## Surprises & Discoveries

- A committed target can disappear before its worklist checkpoint is stored.
  Treating stream absence as a successful retry let the worker finish the
  second target and verify both before completing the audit.
- A history lease requires keeping the worklist after removing the application
  rows. Rebuilds use the worklist while the job is pending. After completion,
  delayed deliveries also check source-event existence.


## Decision Log

- Decision: Commit an application audit before hard deleting any stream from
  the resumable worklist. Withdrawal also records the decision in the Response stream.
  Rationale: The durable audit preserves authorization and completion after the
  target history is gone. See the precedent in
  `mori://shinzui/shiori/okf/adrs/concepts/ADR-7` and the runtime guidance in
  `mori://shinzui/keiro-runtime-patterns/docs/kiroku-lifecycle-and-deletion`.
  Date: 2026-12-16

- Decision: A removal is accepted at once and completed by the worker. The request makes the
  data invisible before it returns; the hard delete follows.
  Rationale: A retention timer and a respondent withdrawal both require immediate
  suppression. Kiroku may refuse a hard delete for as long as a rebuild runs. One
  asynchronous path serves all three causes.
  Date: 2026-12-16

- Decision (owner-approved): Erasing a person removes that person's invitations as well as
  their responses, and their request receipts. It does not touch instruments the person
  owns or drafted.
  Rationale: An invitation's stream holds the person's subject reference, so leaving it would
  leave the person. The specification's section 13 speaks of responses only; an author's
  record of what they published is a different question, which this plan flags and does not
  answer.
  Date: 2026-12-16

- Decision (owner-approved): The retention period runs from the moment a response was submitted
  or expired, and from the moment it was opened while it is still in progress.
  Rationale: The specification says a response past its retention period is removed and does
  not say from when. This rule leaves no response that retention never reaches.
  Date: 2026-12-16

- Decision: The audit record holds the cause, the times, the requesting role and
  a count of streams. The worklist that names the streams is deleted when the removal
  completes.
  Rationale: The specification requires an audit row that contains no target identifiers.
  Date: 2026-12-16

- Decision: Every table in the `mondo` schema is either in the drop registry or on a list of
  exemptions with a reason, and a test fails for a table that is in neither.
  Rationale: The failure this prevents is a table added later that silently keeps answers.
  Date: 2026-12-16

- Decision (owner-approved): Alone, erasure is a route for the operator. No inbox consumer is built.
  Rationale: How erasure reaches Mondo is open decision 3 of the specification. The command
  behind the route is the port; a binding can later call it from a message.
  Date: 2026-12-16

- Decision (owner-approved). Withdrawal immediately hides the response. A
  configured webhook has at most one minute to deliver the answer-free notice.
  Operator erasure takes priority over delivery.
  Date: 2026-12-16

Revision 2026-12-16 following the modeling review. Withdrawal is a Response
decision. Policy or operator authority supplies the other causes. Use a durable
audit and resumable worklist for the shared procedure. Remove the duplicate stream
and invitation transitions. Preserve the one-use rule when an invitation survives.

Revision 2026-12-16. Require the actual results routes. Separate immediate suppression
from resumable deletion and bound delivery independently of the deletion worklist.

## Outcomes & Retrospective

All three removal causes share the application audit and worklist. Erasure
removes subject invitations and receipts. Withdrawal and retention spend the
invitation's reservation, which still counts as asked. The worker uses a
separate database role for physical deletion, as recorded in
[ADR-17](../adr/17-suppress-and-hard-delete-responses-from-a-worklist.md).

The worker acceptance test held a real Kiroku history lease, rebuilt all six
catalog groups with a removal pending and again after completion, and
redelivered captured events. It simulated interruption between the first
physical delete and its worklist update. The two-target job completed and the
scan of the `mondo`, `kiroku` and `keiro` schemas found none of the fixture's
answer, subject, invitation or response markers.

The isolated HTTP acceptance exercises the operator and runtime roles, immediate
read suppression with workers paused, rollback after the withdrawal decision,
credential and receipt retries, signed answer-free webhook delivery, a failing
receiver with erasure priority and budget exhaustion, and disabled delivery.
It checks the opening, submission and expiry retention clocks and preserves a
response whose retention is still in effect. The [README](../../README.md#removal)
documents role setup and storage scope. On 2026-12-16, the standalone HTTP
conformance run and the full `nix develop -c just check` gate both passed and
released their disposable database leases.


## Context and Orientation

See the [bounded-context decision](../adr/mondo-bounded-context.md).
Removal is the application procedure shared by the three causes. Its audit survives deletion.

The repository root is the working directory for every command. This plan is the seventh
child of
[`docs/masterplans/1-bootstrap-mondo-the-invited-spine-on-the-keiro-runtime.md`](../masterplans/1-bootstrap-mondo-the-invited-spine-on-the-keiro-runtime.md)
and starts only when
[the results plan](6-serve-results-and-progress-under-the-identity-policy.md)
is complete. Its real progress, results, response and program queries and their rebuild
group are essential to prove the removal guarantee.

What exists when this plan starts:

- Three aggregates, each one event stream per instance: `Instrument`, `Invitation`, and
  `Response`, declared under `domain/mondo/`. A response's stream holds its answers. An
  invitation's stream holds its respondent's subject reference. Neither holds the other's
  identifier.
- Tables in the `mondo` schema. About instruments: `instruments`, `instrument_drafts`,
  `instrument_state`, `revisions`. About invitations: `invitation_identity`,
  `invitation_links`, `invitations`. About responses: `response_identity`, the live reservation joining
  invitation and response, `response_state`, `responses`, `response_answers` and
  `response_path_steps`. Also `command_receipts`, `timer_targets` and `fact_deliveries`.
  The last two map opaque runtime identities to removable Mondo data.
- `mondo.instrument_state.retention_days`, the retention period of each instrument.
- `Mondo.Workers.Registry`, which composes the timer handlers in `mondo-worker`; the fact contract
  for channel `mondo.v1` with
  `Mondo.Integration.Producer`; `Mondo.Authorization` with the permission `Operate`, held by
  a caller whose token marks it as an operator; `Mondo.Api.Auth` and the link marker in
  `Mondo.Invitation.Api`; and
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
  one respondent’s invitations, responses and associated records. **Retention** is the period after
  which a response is removed
  without anyone asking.

Runtime facts, checked on 2026-12-16 against the sources in `mori://shinzui/kiroku` and
`mori://shinzui/keiro`. Confirm each against the pinned release.

- `Kiroku.Store.Lifecycle.hardDeleteStream :: (HasCallStack, Store :> es) => StreamName -> Eff es (Maybe StreamId)`
  removes the stream and the events it originated, when no surviving stream retains a link.
  Prohibit linked copies and snapshots of both removable stream types. It fails with `HistoryRetentionActive`
  before changing anything while a lease is live. It writes no audit record. The capability
  is `mori://shinzui/kiroku/okf/capabilities/concepts/CAP-8`, and leases are
  `mori://shinzui/kiroku/okf/capabilities/concepts/CAP-21`.
- The standard `mori://shinzui/keiro-runtime-patterns/docs/kiroku-lifecycle-and-deletion` says
  the normal application role should not hold `DELETE` on Kiroku's tables, and that an
  application-level decision event is appended before a hard delete.
- Keiro keeps delivered outbox rows until garbage collection. See
  `mori://shinzui/keiro/okf/user-documentation/concepts/DOC-16`. Retained framework
  records must hold only opaque delivery identities and safe metadata.
- `Keiro.Timer.cancelTimerTx` cancels a pending timer inside a transaction.

Also read `mori://shinzui/keiro-runtime-patterns/docs/kiroku-history-retention`,
`mori://shinzui/keiro-runtime-patterns/docs/kiroku-operational-invariants`,
`mori://shinzui/keiro-runtime-patterns/docs/messaging-process-managers`, and
`mori://shinzui/keiro-runtime-patterns/docs/messaging-inbox`, which a later binding will use to
deliver erasure requests.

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
the outbox, timers, and receipts have all written what they write. It records the authorized test decision in a fixture audit before deletion,
clears the derived application rows and calls `hardDeleteStream` on the response's stream and the
invitation's stream.

Then it scans. For every table in the schemas `kiroku`, `keiro`, and `mondo`, it counts the
rows whose text form contains the sentence, the subject's reference, the response's
identifier, or the invitation's identifier. The test passes when every count is zero.

Exercise a non-author subject with a unique reference. Decode binary and encoded
payloads and inspect metadata, indexes and any staged projection targets as well as
text. Include pending, fired and dead timers and unsent, claimed and sent deliveries.
Inspect runtime data through supported APIs or read-only qualified SQL. Never mutate
framework tables directly. If any target survives, correct the source mapping or use
a supported lifecycle operation and rerun before expanding. Report a runtime gap if
neither suffices. Follow `mori://shinzui/keiro-runtime-patterns/docs/keiro-two-schema-arrangement`.

**Milestone 2: the routine.** Define `RemovalId` with prefix `removal` in the
shared identifier vocabulary. It identifies a job for retries and operator lookup.
Use an application function and a SQL transaction. There is no further business
decision for an aggregate or event-sourced process manager to make.

Add a migration with these constraints.

- `mondo.removal_audit` has one row per job. Append the application-level decision
  event by inserting the row before any hard delete. Make the ID, cause, authorization
  source and database timestamp immutable. Derive authority from the verified
  respondent, authenticated operator role or applicable retention policy. Record
  the authority without storing the target, credential, answer or personal identity.
  Only the final count and completion timestamp may be filled in later, together
  and once. Require a committed decision for every deletion.
- `mondo.removal_streams` holds temporary targets, their job, any invitation key
  needed to discover overlapping work and deletion checkpoints. Enforce one active
  claim per stream. Remove this identifying data on verified completion.
- Constrain `mondo.response_identity` to a live row or a spent row. For a spent
  row only the invitation key remains. Clear response, instrument and revision
  together. No timestamp, cause or response state survives on that row.

Add `mondo-core/src/Mondo/Removal.hs`. It exports `removalDrops`, a list in which each entry
names one table and defines its cleanup for the target invitations and responses.
Register cleanup for `invitation_identity`, `invitation_links`, `invitations`,
`response_identity`, `response_state`, `responses`, `response_answers`,
`response_path_steps`, `timer_targets`, `fact_deliveries` and `command_receipts`.
Invalidate affected issuer receipts and batch entries by target as well as respondent
scope. For a single response preserve unrelated receipts and its invitation. Cancel
pending timers through Keiro. Purge the lookup even for fired or dead timers. It also exports
`removalExemptions`, naming `instruments`,
`instrument_drafts`, `instrument_state`, `revisions`, `removal_audit`, and `removal_streams`,
each with its reason.

Serialize target selection with live issuance, opening, submission and competing
removals. Recheck the current reservation and expected state at commit. Use a single
winning worklist claim per stream. A person erasure must also find unfinished removals
of their responses and wait for those to finish. Do not lose the association before
recording that dependency. A later action on an erased target cannot recreate it.

`beginRemoval` verifies the authority and cause, inserts the decision and worklist,
records any request receipt and suppresses every target in one transaction. A failed
insert rolls all of it back. Use the worklist as an exclusion on all reads and writes,
including progress, link resolution, direct stream folds, receipts, timers and delivery.
The only delivery exception is the bounded withdrawal notice in Milestone 4. Suppress
an entire affected batch on retry. Keep the synchronous step short.

For withdrawal or retention spend the reservation in that transaction. The worklist
now holds the temporary association for cleanup. A surviving invitation keeps its
state, counts as asked and cannot open a second response. Show `unavailable` under
EP-6's disclosure rules, with no reason. Remove the response from started and
submitted counts immediately. Erasing an invitation suppresses it too and deletes
its reservation, including any spent row. Clean derived rows in resumable batches.
A single withdrawal must leave other responses by the same person intact.

`finishRemoval` resumes incomplete work on startup and on the removal timer. Fence
projection writes against removal, including in-flight, staging and replay writers.
Use a shared per-target serialization check for writers and cleanup. Drain each
affected subscription to its own captured source head. Compare each cursor only to
its own source. Prevent delayed delivery after worklist retirement
by checking that the source still exists before applying old events. Rebuild from
the catalog without recreating reservations, receipts, timers or webhook effects.

After drops, call `hardDeleteStream` for each unmarked stream. Treat absence as
success, mark progress and retry `HistoryRetentionActive` later without bypassing
the lease. Repeat drops and verify absence. In one transaction set the audit
completion time and count of distinct original targets once and discard temporary
names. Keep the worklist while any check is outstanding.

Follow the deletion standard on privileges: the role that serves requests holds no `DELETE`
on Kiroku's tables. Use a dedicated deletion connection restricted to `finishRemoval`. Prove
the ordinary role cannot delete, including in the migrated test fixture.

Add the catalog test: it lists the tables of the `mondo` schema from the database and fails
for any that is in neither `removalDrops` nor `removalExemptions`.

**Milestone 3: erasing a person.** Add `Mondo.Removal.Api` and `Mondo.Removal.Handler`.
`POST /operator/erasures` needs the `Operate` permission and takes either a subject
reference or, for a link holder, an invitation identifier. For a subject match both kind and opaque
reference. The handler finds the person's
invitations in `mondo.invitation_identity` and their responses through
`mondo.response_identity`, and calls `beginRemoval` with the cause erasure. It answers `202`
with the removal's identifier. A fresh key that finds nothing to remove answers `200` and
records no removal, which is what makes a repeat harmless. `GET /operator/removals/{id}`
returns the cause, the times, the count, and whether the removal is complete or waiting on a
lease. While pending, count distinct targets in the worklist. Once complete, read
the verified count from the audit.

Store a keyed fingerprint only. The request log records no body, and the audit records only the
requesting role. Match a repeated operator key to
the original removal id using the receipt seam without persisting the request body.

**Milestone 4: withdrawal.** Add `WithdrawResponse` to `domain/mondo/response.keiro`, with
the state `Withdrawn`, accepted from in progress and from submitted for an
authorized respondent with a live response. Add the routes
`POST /my/invitations/{id}/response/withdraw` and `POST /link/response/withdraw`.

Map `ResponseWithdrawn` to `response.withdrawn`. In the same guarded append
transaction update `mondo.response_state`, enqueue the notice and invoke
`beginRemoval` for withdrawal using the existing transaction. Claim the target
before clearing the live association. A rollback leaves no withdrawal, suppression
or notice. A committed withdrawal needs no invitation transition or second consumer
to start cleanup. Return acceptance without waiting for delivery. Fence the response
writer and both results tables. Register `Mondo.Removal.Worker` in
`Mondo.Workers.Registry` to resume committed work. Retention and operator erasure
never emit a withdrawal.

The approved delivery policy gives a configured sink up to one minute to
deliver the withdrawal fact before dropping its body. Keep it
unavailable to ordinary readers throughout. On disabled delivery, permanent failure
or budget exhaustion, discard the mapping, record only an anonymous disposition and
finish removal. Suppress stale pending facts and coordinate in-flight sends with
cleanup. An operator erasure takes priority. Never retain a response indefinitely for
a webhook. External copies already delivered are outside the removal guarantee.
Register `removal-resume` for all incomplete work, including requests committed just
before a worker crash.

**Milestone 5: retention.** Schedule `response-retention` in the live transaction of
`ResponseOpened`, `ResponseSubmitted` and `ResponseExpired`. Bind the target, state
version and due time only in `mondo.timer_targets`. Compute due time from the state
transition and retention days. Saves never reset it. Recheck the deadline and state
under the same serialization as submit. A stale timer does nothing. If a worker is
late, deny reads, saves and submission after retention is due and resume cleanup
on restart. Call `beginRemoval` for retention, including for unfinished responses
even when the invitation has no deadline. The spent reservation prevents reuse.
Retention never issues an invitation expiry command.

Regenerate OpenAPI and the typed client. Add `tests/api/removal.hurl` as the suite `removal`. Add a
section "Removal and what it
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
  -H 'Content-Type: application/json' -d '{"subject":"user:ada","kind":"person"}'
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
- Pause projection workers and disable the webhook. Withdraw and immediately check
  owner, program, respondent, receipt and link reads. Restart, interrupt cleanup,
  redeliver old events and rebuild. The response stays invisible and deletion finishes.
  Repeat with a failing webhook and a concurrent operator erasure.
- Retain another response for the same person. Withdrawal preserves that response.
  An old timer, an old link and a delayed projection cannot reopen an invitation.
  With reporting allowed and one invitation in scope, verify that withdrawal moves
  the asked, started and submitted totals from (1, 1, 1) to (1, 0, 0) at commit.
  After rebuild verify only the invitation key survives in its reservation. The
  invitation stream is unchanged, the response ID is gone and a new open fails.
  Erase the person next and verify even the spent row is gone.
- Roll back after inserting the decision during withdrawal. Verify no partial
  change. Retry, then crash between hard delete and checkpoint. Prove one durable
  decision predates deletion, completion counts each target once and the worklist
  is empty. Repeat retention on an unfinished response with no invitation deadline.
  Neither retention nor person erasure publishes a withdrawal.
- Retention. With a retention period shortened for the test, a submitted response is removed
  without any request after the period passes. A response still within its period is not.
- A caller without the operator flag gets `403` on both operator routes.
- The catalog test fails when a table is added to the `mondo` schema and named in neither
  list, and passes when it is named.

The owner approved the standalone operator route in `docs/initial-spec.md`
section 16. The Kikan binding remains open. Record in the MasterPlan what was built.


## Idempotence and Recovery

Both halves of the routine can be run again. `beginRemoval` for targets that are already
gone finds nothing and records nothing. `finishRemoval` skips worklist rows that are marked,
treats an absent stream as deleted, and runs the drops again before it completes. A removal
that waits on a lease is retried by its timer and needs no operator. A hard delete cannot be
undone: the only recovery from a mistaken erasure is a database backup, which is why the
route needs the operator permission and why the request is audited. Migrations are
forward-only.


## Interfaces and Dependencies

Prerequisite: `docs/plans/6-serve-results-and-progress-under-the-identity-policy.md` is Complete.
No new library.

What exists after this plan:

- `Mondo.Removal`: `removalDrops`, `removalExemptions`, `beginRemoval`, and `finishRemoval`.
  Any later change that adds a table to the `mondo` schema names it in one of the two lists.
- The operational `RemovalId` and the tables
  `mondo.removal_audit` and `mondo.removal_streams`.
- The command behind `POST /operator/erasures`, which is the erasure port of the
  specification's section 14. A binding that receives erasure requests as messages calls the
  same function from an inbox consumer.
- The `Withdrawn` state on `Response` and the fact
  `response.withdrawn`.
- The timer kinds `response-retention` and `removal-resume`.
