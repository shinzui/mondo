---
id: 12
slug: discard-visitor-responses-singly-and-in-bulk
title: "Discard visitor responses singly and in bulk"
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
      note: "Scope the audit, bound the physical drops and test discard races and retry suppression."
    - model: "claude-opus-5-5"
      harness: "claude-code"
      at: 2026-12-17T03:44:06Z
      mode: "implement"
      note: "EP-5 implemented: discard in the removal routine, routes, operator erasure, proof"
  reviews:
    - model: "gpt-6.3-astra"
      harness: "codex-cli"
      at: 2026-12-17T00:05:25Z
      verdict: "approved"
      note: "The cleanup branch can run after visitor support alone and checks the real recovery and delivery fences."
---

# Discard visitor responses singly and in bulk

This ExecPlan is a living document. The sections Progress, Surprises & Discoveries,
Decision Log, and Outcomes & Retrospective must be kept up to date as work proceeds.
If durable project context changes, update or create ADRs in docs/adr/ in the same change.
Record friction met while implementing in the friction-log bundle as it occurs (see FRICTION.md).


## Purpose / Big Picture

After this plan the owner of a public instrument can get rid of spam. Limits and automation
checks stop most unwanted submissions, and some will still get through. Without this plan
they would sit in the owner's results until the retention period ran out.

A person who owns the instrument can discard one visitor response, or every visitor response
submitted in a time window, through the authenticated API. So can the operator. A discarded
response leaves the results at once and is then hard-deleted, stream and all, by the removal
routine that already handles retention, withdrawal and erasure. An audit record says that a
discard happened, by which kind of authority, on which instrument and how many responses,
and holds nothing of what was removed. The operator can also erase one visitor response by
its identifier when a person asks for their submission to be removed.

A reader can see it work by running the suite this plan adds: it creates visitor responses,
discards a window over HTTP, watches the count in results drop, and then scans every table
for what was removed.


## Progress

- [x] M1: The removal routine accepts a discard of visitor responses on one instrument, with
      one audit record and one worklist for any number of targets, and a discard of 1,000
      responses finishes in bounded transactions.
      (2026-12-17: `mondo-workers-removal` submits 1,000 visitor responses and checks the
      refusals. An agent for the owner and another person are refused. A future end and an
      end before the start are invalid windows. A limit of 999 is too large, an expected
      999 is a changed count, and a refused claim writes no audit. One response is
      discarded by its owner (audit `discard`/`owner`, the instrument, count 1) and is
      then missing. The operator discards the other 999 in one transaction: preview 0 and
      `visitorSubmissions` 0 at once. Changing the audit's `instrument_id` fails, and an
      empty window returns nothing and writes no audit. The first `finishRemoval` deletes
      exactly 100 streams. The rest finish 100 or fewer per step, then complete with
      `verified_count` 999. The audit's columns are only the decision, the day's admitted
      count stays 1,000, and a flood key is refused. Races: retention taking a response
      makes a discard with the old count `409`-worthy (`RemovalCountChanged`) until a
      fresh preview. Two concurrent discards of one response give one owner and one
      missing, and a window raced against a single discard of its response has one
      worklist owner. After the workers finish every removal and both response groups
      rebuild, the scan of `kiroku`, `keiro` and `mondo` finds no sentence, address or
      identifier.)
- [x] M2: The owner previews, discards one, discards a window and reads the status over
      HTTP. An agent is refused, an invited response cannot be discarded, and a retry under
      the same key starts nothing new.
      (2026-12-17: `mondo-server-discard` mounts the application with four bearer tokens
      (the owner, an agent for the owner, another person and the operator). No worker
      runs: it projects nine responses with a rebuild of `response_views` and leaves their
      facts undelivered. A worker would break the ports boundary, under which
      `mondo-server` may not depend on `mondo-workers`.
      The owner's single discard answers `202` with count 1. Results then count five
      responses and progress four visitor submissions, before any worker runs. The same
      key returns the same removal; the same key with another response is
      `409 request_key_conflict`. The invited response is `409 response_not_discardable`,
      and another instrument's response is `404 response_not_found`. The agent gets
      `403 discard_requires_person` and the other person `404 instrument_not_found` on the
      preview, both discards and the status. A preview of three, a stale expected count
      (`409 discard_count_changed`), then the window's `202` with count 3 leave two
      responses. A future end is `400` for the preview and the discard. With the limit at
      2, a window of three is `422 discard_too_large`. An empty window answers `200`
      `{"count":0}` twice under one key and writes no audit. A later submission
      survives, and the outbox gains only its own fact. Its undelivered fact is blocked
      by its discard. With the projection caught up, a claimed send holds the deletion back,
      and the deletion proceeds once the send ends. The status is
      `pending` with cause `discard` and count 1, then `complete` with counts 1 and 3, after the test runs `finishRemoval` over every pending
      removal as the worker would. A
      retry after completion recovers the same removal and count. A discarded visitor's
      key is refused during and after removal, and the retention removal of another
      instrument and this instrument's discard are `404 removal_not_found` from the other
      instrument's status route. The scan of the three schemas finds none of the six discarded identifiers.)
- [x] M3: An operator can use the same routes on any instrument, and can erase one visitor
      response by its identifier.
      (2026-12-17: In `mondo-server-discard` the operator discards a response on an
      instrument it does not own, recorded `discard`/`operator`. `POST /operator/erasures`
      with `{"responseId": ...}` answers `202`, recorded `erasure`/`operator`. Erasing a
      response already discarded answers `200`, as no target data remains.)
- [x] M4: After a discard completes, the scan of every `kiroku`, `keiro` and `mondo` table
      finds nothing of the discarded responses, and the ADR and README are written.
      (2026-12-17: Both scans are in place: `mondo-workers-removal` (M1) and
      `mondo-server-discard` (M2) each find nothing of the discarded responses. The intake
      drill gained three phases, and conformance run `run.FpOEqx` passed with them.
      `discard`: a fresh preview counts 25, a stale count is
      `409 discard_count_changed`, and the other owner's preview is `404`. The discard
      answers `202` with count 25, and its retry answers the same. Progress and
      `response_state` show no visitor submission at once, the status reaches `complete`,
      and no stream remains. All 25 tokens that were answered `200` are retried, and all
      25 are `409`, creating nothing. Admissions and the intake report still count 25,
      no fact is delivered for the discard, and the second form keeps its response.
      `rewind`: with the worker stopped, the response projection's checkpoint returns to
      0. `replayed`: once it catches up, the form has no submission and withheld results,
      the second form still counts one, and none of the 25 identifiers is in any of the 57
      tables. There is no deployed rebuild command, and the response view deduplicates a
      replay, so the full rebuild stays proven by `mondo-workers-removal`. ADR-26, the
      README's "Discarding spam from a public form" and section 13 of the specification
      are written.)


## Surprises & Discoveries

A discard of the default limit takes 10,000 transaction-scoped advisory locks, one per
target, as every removal does. Against PostgreSQL's defaults (64 locks per transaction
and 100 connections) a single transaction took 10,000 such locks without error, since the
shared lock table has slack. The fence stays per target, taken in one statement in
identifier order (`Mondo.Removal.Fence.lockRemovalTargets`). A server with less slack
should lower `limits.discard-responses`.

Visitor retention took a response's row lock before its target lock, and a discard takes
the target locks before the rows. Visitor retention now takes the target lock first, in
`Mondo.Response.Retention` and in `beginRemoval`, so the two cannot deadlock.

Physical cleanup no longer runs over the whole worklist. Each step drops the application
rows of at most 100 targets and deletes their streams. Completion checks that no
application table still names a target, sends any such target through another batch, and
otherwise drops only what the job names by subject. This applies to every cause.

A batch is ready only once no fact for a target is being sent. A test that stops the
workers while deliveries are in flight must wait out the send lease, or wait for
`mondo.fact_deliveries` to drain before stopping.

The ports boundary check forbids any `mondo-server` component, tests included, to depend
on `mondo-workers`. A server suite that needs worker effects projects with a catalog
rebuild and calls `finishRemoval` itself. Removal waits until the response view's
checkpoint passes every target, so the rebuild has to run before each removal step.

A visitor submission counts toward progress (`visitorSubmissions`) as soon as it is
admitted, but toward results only once the projection worker has run. A test that pauses
the workers sees the two counts differ for a new submission.

MP-1 limits stream selection to 100, but `drops` locks the entire worklist
both before deletion and at completion. Its audit trigger also predates
instrument-scoped status reads.


## Decision Log

- Decision: A receipt for an empty window records the resource `no-discard`. A retry
  under its key answers `200` with a count of zero.
  Rationale: The receipt needs a resource, and no removal exists to name.
  Date: 2026-12-17

- Decision: The operator's erasure takes a visitor response as a third target,
  `responseId`, beside a subject and a link holder. An identifier that is not a live
  submitted visitor response, or one already being removed, answers the no-target
  result, as for the other targets.
  Rationale: A visitor who asks for their submission to be removed has no subject to
  name. The answer must not tell the caller whether the identifier was ever a response.
  Date: 2026-12-17

- Decision: Authorization reads the instrument's owner before any discard route runs.
  The operator passes; another caller or a missing instrument gets
  `404 instrument_not_found`; an agent of the owner gets `403 discard_requires_person`.
  Rationale: The status route and the preview must refuse the same callers as the
  discards, and another owner must not learn that the instrument exists.
  Date: 2026-12-17

- Decision: `beginRemoval`'s claim takes `Maybe RemovalId`: the new removal, or `Nothing`
  for a discard of an empty window. The handler claims that case with a fixed marker in
  the same transaction.
  Rationale: An empty window must answer a retry under its key with zero, and the claim
  has to be atomic with the selection that found nothing.
  Date: 2026-12-17

- Decision: A single discard of a response that is already due for retention answers
  `response_not_found`, like a window, which excludes such responses.
  Rationale: Retention removes it within one worker pass. One predicate for both forms
  keeps the preview's count and the discard's selection the same.
  Date: 2026-12-17

- Decision (owner-approved on 2026-12-16): The owner can discard one visitor response or
  every visitor response in a time window, and the operator can do the same.
  Rationale: Spam that passes the checks should not have to wait for retention, and the
  owner is the one who sees it.
  Date: 2026-12-16

- Decision (provisional): A discard needs the owner as a person. An agent acting for the
  owner is refused.
  Rationale: A hard delete cannot be undone. The service already keeps publishing, the
  other irreversible act, from agents.
  Date: 2026-12-16

- Decision: Only a visitor response can be discarded. A response that came from an
  invitation cannot.
  Rationale: An invited respondent is identified and can withdraw their own response. An
  owner who could delete an invited response could remove an answer they disliked from
  attributed results.
  Date: 2026-12-16

- Decision: A discard is its own removal cause, `discard`, recorded with the authority
  `owner` or `operator`.
  Rationale: The audit should let an operator tell cleanup by an owner from retention and
  from erasure on a person's request.
  Date: 2026-12-16

- Decision: A discard of a window states the number of responses it expects, taken from a
  preview, and is refused when the number differs. One request removes at most a configured
  number of responses.
  Rationale: The window is the only thing between a typing mistake and the loss of a day's
  real submissions.
  Date: 2026-12-16

- Decision (provisional): A discard publishes no fact. A fact for a discarded response that
  has not yet been delivered is withheld.
  Rationale: Retention and erasure publish nothing. A consumer that stored a reference
  learns of the removal when it reads the response and gets `404`.
  Date: 2026-12-16

- Decision: A discard does not lower the day's intake count.
  Rationale: The daily cap also bounds webhook deliveries. Room freed by a discard could be
  filled by the same flood on the same day.
  Date: 2026-12-16


## Outcomes & Retrospective

Revision 2026-12-16. Matched the audit, receipt, delivery and worklist rules at
MP-1 completion and distinguished bounded deletion from atomic suppression.

2026-12-17, complete. An owner, as a person, or the operator can discard one visitor
response or a previewed window of them, and the operator can erase one visitor response on
a visitor's request. A discard is the removal cause `discard`
([ADR-26](../adr/26-let-the-owner-discard-visitor-responses-as-a-removal-cause.md)).
Every acceptance case passes in `mondo-server-discard`, `mondo-workers-removal` and the
intake drill's discard half.

Changes outside the plan's original scope:

- Physical cleanup is now batched at 100 targets for every removal cause, not only for
  discards.
- Visitor retention takes the target lock first.
- `beginRemoval`'s claim takes a `Maybe` for an empty window.

The drill's "rebuild" is a replay of the response subscription, since a running deployment
has no rebuild command. The test suite proves the full rebuild.

Friction: EP-5 wrote its migration by hand to avoid FRIC-7
(`docs/friction-log/7-creating-a-migration-yields-an-unnamed-file-that-breaks-the-migrate-cli.md`),
recorded under EP-1. The entry stays `logged` until an issue is filed with pg-migrate. No
new friction was logged under EP-5.


## Context and Orientation

The repository root is the working directory for every command. This plan is the fifth child
of
[`docs/masterplans/2-serve-landing-pages-public-instruments-behind-an-abuse-resistant-endpoint.md`](../masterplans/2-serve-landing-pages-public-instruments-behind-an-abuse-resistant-endpoint.md)
and starts only when
[`docs/plans/8-accept-one-visitor-submission-as-one-response-on-a-public-instrument.md`](8-accept-one-visitor-submission-as-one-response-on-a-public-instrument.md)
is Complete. The public listener, abuse limits and HTML work may proceed in parallel.

Mondo is a Haskell service on the Keiro runtime, an event-sourcing framework over the Kiroku
event store in PostgreSQL. Its packages are `mondo-core` (domain), `mondo-api` (route
types), `mondo-server` (HTTP handlers), `mondo-workers` (projections, timers and fact
delivery), `mondo-migrations` and `mondo-client`.

What exists when this plan starts, and what this plan uses of it:

- Visitor responses. A *visitor* is someone who submitted to a public instrument with no
  account and no invitation. Their response is one event stream holding one event,
  `VisitorResponseSubmitted`. Its row in `mondo.response_state` has the flag `visitor` true,
  the state `submitted` and the time `submitted_at`. It has no row in
  `mondo.response_identity`, the table that joins an invitation to its response. The test
  suites create one by calling `Mondo.Response.Visitor.submitVisitorResponse` directly.
- `Mondo.Removal` in `mondo-core`, the removal routine built by
  [`docs/plans/7-remove-responses-by-retention-withdrawal-and-erasure.md`](7-remove-responses-by-retention-withdrawal-and-erasure.md)
  and extended by the visitor prerequisite at the start of this section.
  `beginRemoval` runs in one transaction: it records a row in `mondo.removal_audit`, writes
  the targets to the worklist `mondo.removal_streams`, suppresses the targets so that reads
  stop showing them, cancels their timers and withholds their undelivered facts.
  `finishRemoval` waits for subscription checkpoints and active delivery claims,
  drops derived data and uses `Kiroku.Store.Lifecycle.hardDeleteStream` under
  a separate login. It checkpoints each deletion and verifies absence before
  completing. `Mondo.Removal.Worker` scans pending jobs in addition to the
  `removal-resume` timer.
- `RemovalRequest`, with one constructor per kind of request (operator erasure, respondent
  withdrawal, retention, and `VisitorRetention`), and
  `RemovalCause`. `mondo.removal_audit` has a check on `cause`, a check on `authorized_by`,
  and a check on the allowed pairs of the two.
- `Mondo.Removal.Api` in `mondo-api` with `OperatorRemovalApi`, mounted at `/operator`: a
  route that starts an erasure and a route that reads a removal's status. Its handler is
  `Mondo.Removal.Handler` in `mondo-server`. An erasure answers `202` with a removal
  identifier, or `200` when no target data remains.
- `Mondo.Subject.Caller`, with the subject, its kind (person or agent), the owner an agent
  acts for, and an `operator` flag. `Mondo.Authorization.authorize` with the permission
  `Publish`, which the owner holds as a person and an agent never holds, and
  `authorizeOperator`.
- `Mondo.Server.Seam.withReceipt`, which makes a mutating route return its first result
  when it is retried under the same `Idempotency-Key`.
- `Mondo.Results.Reader`, `Mondo.Results.Responses` and `Mondo.Results.Progress`, the
  owner's reads, which include visitor responses and report `visitorSubmissions`.
- The test suite `mondo-workers-removal`, whose scan looks through every table of the
  `kiroku`, `keiro` and `mondo` schemas for traces of a removed response, and the fixture
  module `mondo-server/test/ResponseHttpFixture.hs`, which runs the authenticated server in
  process.
- If [the intake plan](10-bound-public-intake-with-limits-and-a-built-in-automation-check.md)
  is complete, use `mondo.public_intake_counts` and the route
  `GET /instruments/{instrumentId}/intake`, which shows an owner the hours in which a flood
  arrived.

The service contract is [`docs/initial-spec.md`](../initial-spec.md), sections 10 and 13.
Terms:

- To **discard** is to remove a visitor response for good because the owner or the operator
  does not want it kept.
- A **hard delete** removes a stream and its events from the event store. It cannot be
  undone.
- A **window** is a half-open range of submission times, from a start up to but not
  including an end.
- **Suppressed** means that reads no longer show a response although its data is not yet
  deleted.

Decisions that bind this plan:

- [Suppress and hard delete responses from a worklist](../adr/17-suppress-and-hard-delete-responses-from-a-worklist.md).
  Read it first. One transaction records the audit, writes the worklist and suppresses
  reads and receipt replays. The worker waits for the affected subscriptions to pass the
  recorded positions, deletes the application data named in the drop registry, hard-deletes
  each stream with a dedicated database login, and finishes only after verifying that every
  target stream is absent. The audit keeps the cause, the requesting role, the times and
  the verified count, and its temporary identifiers are cleared. Every table of the `mondo`
  schema is named in `removalDrops` or `removalExemptions`.
- [Proposed visitor retry rule](../adr/18-prevent-visitor-replays-after-removal.md).
  Use the same spent keys as visitor retention. Never reuse a live key for a
  new response after discard.
- [Authorize instrument operations by ownership](../adr/8-authorize-instrument-operations-by-ownership.md):
  a missing instrument and another owner's instrument get the same `404`.
- [Store accepted command receipts with the append](../adr/9-store-accepted-command-receipts-with-the-append.md).
- [Deliver committed facts through a signed webhook](../adr/11-deliver-committed-facts-through-a-signed-webhook.md).
- [Disclose results from submitted response projections](../adr/16-disclose-results-from-submitted-response-projections.md).

The platform's expectation for erasure that reaches every store is described in
`mori://shinzui/kikan/okf/improvement-requests/concepts/IR-21`. Hard deletion in the event
store is described in `mori://shinzui/keiro-runtime-patterns/docs/kiroku-lifecycle-and-deletion`; resolve it with
`mori path <uri>`.

User-level rules that apply: use `mori` to locate dependency sources, never search `/` or
`/nix/store`, write cross-repository references as `mori://` URIs, use Conventional Commits,
commit on the current branch, and stop a process only by the PID you saved when you started
it.


## Plan of Work

**Milestone 1: discard in the removal routine.** Add a migration that widens the three
checks on `mondo.removal_audit`: the cause may be `discard`, the authority may be `owner`,
and the allowed pairs gain `discard` with `owner` and `discard` with `operator`. Add a nullable
`instrument_id` required exactly for discard. Include it among immutable
decision fields in `mondo.keep_removal_decision` and test that completing an
audit cannot change its scope. Extend `causeDetails` to distinguish owner
and operator and include the scope in the status query. Keep existing rows valid.

Add to `RemovalRequest` the constructor `VisitorDiscard`, holding the caller, the
instrument and a `DiscardTarget`: one response, or a window with the count the caller
expects. Add `Discard` to `RemovalCause`. In `beginRemoval`:

1. Check the serving state of the instrument and response authority groups. Lock the instrument's row in `mondo.instrument_state` for update. A visitor's submission
   holds a shared lock on that row while it appends, so no submission for the instrument is
   able to commit inside the selection. Define membership at this lock point.
2. Decide the authority. An operator is permitted. Otherwise the caller must be the
   instrument's owner as a person. Anything else is `RemovalForbidden`.
3. Choose the targets from `mondo.response_state`: the instrument's rows with `visitor`
   true, state `submitted` and an unexpired retention clock, excluding pending removals.
   Lock targets in identifier order with `lockRemovalTarget` and recheck live eligibility
   before committing. Ensure visitor retention and erasure use the same lock order. For one response, that
   response. For a window, those whose `submitted_at` is at or after the start and before
   the end.
4. For a window validate start before end and end no later than database time.
   Select at most the configured limit plus one. Refuse oversized requests before
   comparing `expectedCount`. Add positive `limits.discard-responses` to
   `Mondo.App.Settings` (`MONDO_LIMIT_DISCARD_RESPONSES`, default 10,000).
5. An empty window with expected count zero returns zero without an audit.
   An absent single target returns 404. An invited response on this instrument
   gets 409. Check for a winning receipt before returning any of these outcomes.
6. For new work, atomically claim the receipt, create one audit row and insert
   the worklist, suppress, cancel timers, block sends and schedule resumption.
   Preserve the spent visitor keys. Use set operations for large selections,
   retaining one atomic decision bounded by the configured maximum.

Add the failures this needs to `RemovalFailure`, for a count that changed and a window that
is too large, in whatever shape the type has by then.

In `mondo-core/src/Mondo/Removal.hs` the existing `LIMIT 100` applies only to
stream selection. For discard, scope the physical drops to the next 100 worklist
targets before deleting those streams. Keep every target fenced through completion.
Use the existing per-stream checkpoints, lease wait and pending-job scan. A restart
between physical deletion and marking the row must still verify the missing stream.
Avoid a second unbounded physical drop in `completeRemoval`. Verify the whole job
before clearing temporary rows and committing the verified count. Immediate
suppression and final worklist cleanup are bounded by the request limit. The
100-target bound applies to physical cleanup. Preserve existing causes.

Add `countDiscardable` using the same time and eligibility predicates. Preview
does not lock in a set of responses. The count detects a changed total only.
Prove the distinction by racing retention and a fresh preview against discard.
Before adding routes, interrupt a 1,000-response job after one batch, resume it
and inspect the batch sizes, audit and absence of every selected stream.

**Milestone 2: the owner's routes.** Add `Mondo.Response.DiscardApi` to `mondo-api` and
mount it in `Mondo.Api.ServiceApi` under `/instruments/{instrumentId}/visitor-responses`:

- `GET discards/preview?submittedFrom=…&submittedTo=…` returns `{"count": n}`.
- `POST discards` with an `Idempotency-Key` and the body below starts a window discard.

  ```json
  {"submittedFrom": "2026-12-16T02:00:00Z", "submittedTo": "2026-12-16T05:00:00Z", "expectedCount": 3412}
  ```

- `POST {responseId}/discard` with an `Idempotency-Key` starts the discard of one response.
- `GET discards/{removalId}` returns the cause, the state (`pending`, `waiting_on_lease` or `complete`), the
  start and completion times and the number of responses.

A discard that found targets answers `202` with the removal identifier and the count.
An empty window with expected count zero answers `200` with a count of zero. Reuse the response shapes of the
operator's erasure route where they fit.

The handler, in `Mondo.Removal.Handler`, checks `authorizeOperator` first for the
explicit operator path in M3. Otherwise it loads the instrument and applies the
ownership rule, so that an unknown instrument and another owner's instrument are the same
`404 instrument_not_found`. It then requires the owner to be a person, and answers an agent
with `403 discard_requires_person`. After authorization, run mutations through `withReceipt`.
Bind the fingerprint to actor, instrument, operation and response or exact window
and expected count. Use the removal ID as receipt resource. Recover the same ID
and count from `readRemoval` even after the target disappears. For a successful
empty window, claim a receipt with a fixed no-target marker and recover zero.
A failed claim must roll back and recover the winner. An expired key follows
ordinary expiry rules. Map the
failures: a response that does not exist on this instrument is `404 response_not_found`; a
response that came from an invitation is `409 response_not_discardable`; a changed count is
`409 discard_count_changed`; too large a window is `422 discard_too_large`; a window that
ends in the future, or whose start is not before its end, is `400 invalid_request`. The
status route answers only for a removal whose audit row names this instrument and the cause
`discard`, and otherwise `404 removal_not_found`.

Extend `Mondo.Server.RequestLog.routeFor` and the conformance log assertions.
Add the four new problem codes to `Mondo.Api.Problem`. Regenerate `docs/openapi.json`. Add
the client functions to `mondo-client` in the way the other owner routes have them.

**Milestone 3: the operator.** The same routes accept a caller with the operator flag for
any instrument, and the audit row then records the authority `operator`. Add to the
operator's erasure route a third kind of target, a response identifier. Extend
`Mondo.Removal.Api.ErasureRequest`, `parseErasure`, `targetFields` and `ErasureTarget`.
Accept exactly one target and keep the response ID only in the fingerprint input
and temporary removal data. Use the shared visitor lock and suppression path. It is accepted only
for a visitor response, starts a removal with the cause `erasure` and the authority
`operator`, and for any other identifier answers as the route does today when no target
data remains. This is the path for a person who asks the operator to remove their
submission: the owner finds the response in the results and gives its identifier to the
operator, or discards it directly.

**Milestone 4: proof and the record.** Add the test suite `mondo-server-discard`, built on
`ResponseHttpFixture`, for the HTTP cases. Extend `mondo-workers-removal` with a discard
case that uses a distinctive sentence and a distinctive email address as answers. Both
suites create visitor responses through the core function, so neither needs the public
endpoint.

Write the ADR for discarding as a removal cause held by a person who owns the instrument.
If [the intake plan](10-bound-public-intake-with-limits-and-a-built-in-automation-check.md)
is complete, extend `tests/api/intake-drill.py` to discard its 25 accepted responses
using a fresh preview, retry a spent token, verify unchanged counts, rebuild,
scan and check the untouched second instrument. Otherwise leave that combined
gate to the intake plan. Add to `README.md` how an owner finds a window (the intake report when it exists, the
submission times in the results otherwise), previews it and discards it, and that a
consumer of facts must treat `404 response_not_found` for a stored reference as removal.
Update section 13 of `docs/initial-spec.md`.


## Concrete Steps

```bash
nix develop -c just new-migration "allow discard as a removal cause"
nix develop -c just migration-plan
nix develop -c cabal test mondo-migrations:mondo-migrations-test
nix develop -c cabal test mondo-workers:mondo-workers-removal
nix develop -c cabal test mondo-server:mondo-server-discard
nix develop -c just openapi
nix develop -c ./scripts/http-conformance
nix develop -c just check
```

By hand against a running server, with a person's token for the owner:

```bash
BASE="http://127.0.0.1:8080/instruments/$INSTRUMENT/visitor-responses"
curl -s "$BASE/discards/preview?submittedFrom=2026-12-16T02:00:00Z&submittedTo=2026-12-16T05:00:00Z" \
  -H "Authorization: Bearer $MONDO_OWNER_TOKEN"
```

```json
{"count":3412}
```

```bash
curl -s -X POST "$BASE/discards" -H "Authorization: Bearer $MONDO_OWNER_TOKEN" \
  -H 'Idempotency-Key: discard-2026-12-16-night' -H 'Content-Type: application/json' \
  -d '{"submittedFrom":"2026-12-16T02:00:00Z","submittedTo":"2026-12-16T05:00:00Z","expectedCount":3412}'
```

```json
{"removalId":"removal_01…","count":3412}
```

```bash
curl -s "$BASE/discards/removal_01…" -H "Authorization: Bearer $MONDO_OWNER_TOKEN"
```

```json
{"removalId":"removal_01…","cause":"discard","state":"complete","startedAt":"2026-12-16T09:14:02Z","completedAt":"2026-12-16T09:14:31Z","count":3412}
```

Field names are this plan's to settle; the OpenAPI document is the record.

Commit after each milestone with a Conventional Commit message and these trailers:

```text
MasterPlan: docs/masterplans/2-serve-landing-pages-public-instruments-behind-an-abuse-resistant-endpoint.md
ExecPlan: docs/plans/12-discard-visitor-responses-singly-and-in-bulk.md
Intention: intention_01ma06vyhjeg8b0wqk3erey3n1
```


## Validation and Acceptance

The plan is accepted when `nix develop -c just check` exits zero and these hold.

In `mondo-server-discard`:

- With minimum group size one, project five visitor responses and one invited
  submission. Pause the worker before discard. The owner
  discards one visitor response. The answer is `202`. Before the worker resumes, results count
  five responses and progress reports four visitor submissions.
- The same request under the same key returns the same removal identifier and starts
  nothing. The same key with another response is `409 request_key_conflict`.
- Discarding the invited response is `409 response_not_discardable`, and it stays in the
  results.
- A response identifier of another instrument is `404 response_not_found`.
- An agent acting for the owner without operator authority gets `403 discard_requires_person` for the preview, both
  discards and the status. A different owner gets `404 instrument_not_found`.
- The preview of a window that covers three of the remaining responses returns 3. A discard
  of that window with `expectedCount` 2 is `409 discard_count_changed` and removes nothing.
  With 3 it is `202`, and results count two responses, one of them the invited one.
- A window that ends in the future is `400`. With the limit set to 2 for the test, a window
  of three is `422 discard_too_large`.
- A window with no visitor response answers `200` with a count of zero, and
  `mondo.removal_audit` gains no row.
- An in-window response committed before the locked selection either changes the
  expected count or is removed. A submission admitted afterwards survives.
  Race retention, discard and erasure. Each response has at most one worklist owner.
- Replaying the discarded visitor's original key during removal or after completion
  cannot recreate a response or publish a fact. A repeated empty-window key still
  returns zero. A spent key conflicts until its original expiry.
- The status route returns `pending` and then `complete` with the count. It answers `404`
  for a removal of another instrument and for a removal with another cause.
- An operator discards a response on an instrument they do not own, and the audit row says
  `operator`. An operator erases a visitor response by identifier, and the audit row has
  the cause `erasure`.
- An unclaimed submission fact stays blocked after suppression. A send already
  claimed can finish. Verify that deletion waits for it and no new send starts.
  No fact is published for the discard.

In `mondo-workers-removal`:

- After a discard completes, the scan finds no row in any table of the three schemas that
  contains the distinctive sentence, the email address, or a discarded response's
  identifier. The audit row holds the instrument, the cause, the authority, the times and
  the count, and nothing else. A rebuild of every projection brings nothing back.
- A discard of 1,000 responses completes, each physical cleanup batch covers at most
  100 targets, and a worker stopped after the first batch finishes the rest when restarted.
- The catalog test passes: every table of the `mondo` schema is in `removalDrops` or
  `removalExemptions`.
- If `mondo.public_intake_counts` exists, its `accepted` counts are unchanged by a discard.

The early interaction check is the 1,000-response discard in Milestone 1.
It verifies bounded physical cleanup before any route is built on it.


## Idempotence and Recovery

A discard cannot be undone, and the plan's safeguards are the preview, the expected count,
the size limit, and the rule that only a person or an operator may start one. Starting a
discard is idempotent under its key. Finishing is resumable: a removal that stopped halfway
keeps its targets suppressed. The `removal-resume` timer and pending-job scan
resume work. Configure `MONDO_REMOVAL_DATABASE_URL` for the worker using the
separate removal login against the same store. Test the widened checks and replacement audit trigger against an existing audit. All destructive tests
run against the disposable databases the test support and the conformance script create.


## Interfaces and Dependencies

Prerequisite:
[`docs/plans/8-accept-one-visitor-submission-as-one-response-on-a-public-instrument.md`](8-accept-one-visitor-submission-as-one-response-on-a-public-instrument.md)
is Complete. Useful and not required:
[`docs/plans/10-bound-public-intake-with-limits-and-a-built-in-automation-check.md`](10-bound-public-intake-with-limits-and-a-built-in-automation-check.md),
whose intake report shows an owner which hours to discard. No new library.

What exists after this plan:

- `Mondo.Removal.RemovalRequest` with `VisitorDiscard`, `RemovalCause` with `Discard`, the
  type `DiscardTarget`, and `countDiscardable`.
- The routes under `/instruments/{instrumentId}/visitor-responses`: `discards/preview`,
  `discards`, `{responseId}/discard` and `discards/{removalId}`.
- A response identifier as a target of the operator's erasure route.
- The setting `limits.discard-responses`.
- The problem codes `discard_requires_person`, `response_not_discardable`,
  `discard_count_changed` and `discard_too_large`.
- A finishing routine that works through a large worklist in batches.

The MasterPlan's abuse drill uses these routes once both intake and discard are complete.
The last contributor to finish owns that integration check.
