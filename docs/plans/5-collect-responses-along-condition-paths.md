---
id: 5
slug: collect-responses-along-condition-paths
title: "Collect responses along condition paths"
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
      note: "Enforce the pinned revision, consent before questions and link authority at commit. Protect the invitation join on replay."
  revisions:
    - model: "gpt-6.3-astra"
      harness: "codex-cli"
      at: 2026-12-16T09:56:45Z
      mode: "update"
      note: "Require consent and reviewed versions, preserve the durable reservation and cover branch changes and races."
    - model: "gpt-6.2-sol"
      harness: "codex-cli"
      at: 2026-12-16T16:56:57Z
      mode: "implement"
      note: "Implement pure answer validation and response path computation."
---

# Collect responses along condition paths

This ExecPlan is a living document. The sections Progress, Surprises & Discoveries,
Decision Log, and Outcomes & Retrospective must be kept up to date as work proceeds.
If durable project context changes, update or create ADRs in docs/adr/ in the same change.
Record friction met while implementing in the friction-log bundle as it occurs (see FRICTION.md).


## Purpose / Big Picture

After this plan a respondent can answer. An invited subject, or a person holding an
invitation link, opens a response and reads the questions of the revision their invitation is
tied to. They save two answers, leave, come back on another device, and find both. An answer
outside its question's domain is refused, and the refusal names the question and never
repeats the answer. A condition over earlier answers decides which later questions are asked:
a respondent who scores 9 or 10 is not asked the follow-up for low scores, and the same
answers always give the same path. Submitting works once, and a second submission changes
nothing. When an invitation is revoked, declined, or expires, its unfinished response expires
with it. The webhook receives a fact when a response is submitted.

Each response is its own event stream, so that the last plan of this initiative can remove
one response and nothing else.


## Progress

- [x] M1 (2026-12-16): Typed answer validation and deterministic path computation passed
      the definition suite, including 100 cases checking that skipped answers cannot
      affect later path steps. The suite also checked clearing on branch changes,
      deliberate blanks, required questions and atomic patch rejection.
- [x] M2 (2026-12-16): The guarded opening command established participation
      under the invitation. Fifty concurrent opens elected one Response stream.
      Delegation could not impersonate the invited subject. A missing
      authoritative row failed closed, and replay recovered the existing
      reservation. The generated harness passed all three opening witnesses.
- [x] M3 (2026-12-16): A valid patch committed and folded into the response's
      answer book. The PostgreSQL test verified an invalid save left it unchanged
      and a stale save count could not overwrite it. Generated conformance
      passed all six opening and saving witnesses.
- [x] M4 (2026-12-16): The guarded submission retained the path and refused a stale
      save count. PostgreSQL verification found one fact with neither answers nor
      path and confirmed an ended invitation expired an unfinished response once.
      Generated conformance passed all 20 Response witnesses.
- [x] M5 (2026-12-16): Subject and link routes expose pinned consent, opening, reads,
      partial saves, and submission. Opening and resuming require acknowledgement.
      The 33-request Hurl workflow, worker-paused HTTP tests and answer-free view
      rebuild passed. The isolated PostgreSQL lease was released after the run.


## Surprises & Discoveries

- The response reads its bounded history at the authoritative save count and
  rechecks authorization and that count before returning the folded document.
  The answer patch has one explicit opaque v1 codec boundary in the generated
  coverage ledger.
- A save that loses to a concurrent submission can be rejected by the response
  stream before its relational guard runs. For a terminal rejection, recheck
  live respondent access and return the resulting ended or unavailable state.


## Decision Log

- Decision (owner-approved, 2026-12-16). Respondents open or resume with the
  `acknowledgedRevision` displayed before questions in the invitation preview.
  The guarded opening checks it against the invitation's pinned revision. A
  missing acknowledgement or mismatch leaves the reservation untouched.

- Decision: Each response is its own event stream with a TypeID of prefix `response`. The
  stream takes no snapshot.
  Rationale: `docs/initial-spec.md` section 17.2 requires that a response can be removed
  alone by a hard delete of its stream, and that no snapshot outlives it.
  Date: 2026-12-16

- Decision: A partial save is an event on the response's stream. The current answers are
  read by folding that stream; they are not held in the aggregate's registers or in a table
  written with the append.
  Rationale: The specification leaves the choice open. An event is removed with the stream,
  the aggregate stays a small state machine, and a read after a save is always current.
  Date: 2026-12-16

- Decision: Answers are validated in the core command path against the response's revision, and the
  aggregate does not see the definition. The submit command carries the path the core
  computed and the number of saves it read; the aggregate rejects it when a save has landed
  since.
  Rationale: A revision never changes, so validating outside the aggregate is deterministic.
  The save count closes the gap between reading the answers and submitting.
  Date: 2026-12-16

- Decision: The link between an invitation and its response is one table,
  `mondo.response_identity`. Neither stream holds the other's identifier.
  Rationale: Section 17.3 of the specification will require, under the confidential policy,
  that the two records cannot be joined. Under the attributed policy the table is an ordinary
  lookup; confidentiality requires a new storage and timing design.
  Date: 2026-12-16

- Decision: A response has no deadline of its own. Saving and submitting check the
  invitation's row, including its deadline against the current time, inside the transaction.
  Rationale: One authority for the deadline avoids two timers that can disagree after an
  extension.
  Date: 2026-12-16

- Decision: The respondent of a response opened by a signed-in caller is the caller's own
  subject, never the person the caller acts for. An agent must supply a run reference.
  Rationale: The specification's section 7 says a response from an agent names the agent and
  its run, and is never counted as a person's.
  Date: 2026-12-16

- Decision: A condition is evaluated only over answers to questions that are themselves on
  the path. An answer saved for a question that the path now skips is ignored.
  Rationale: Otherwise an answer the respondent can no longer see would steer later
  questions.
  Date: 2026-12-16

- Decision: A refusal names the question and the rule that was broken and never includes the
  answer. A request receipt for a save is scoped to the respondent, so that the removal plan
  can delete it with the response.
  Rationale: Section 13 says errors and logs never contain an answer. A receipt holds a
  fingerprint of the request, and a fingerprint of a yes or no answer can be guessed.
  Date: 2026-12-16


Revision 2026-12-16 following the modeling review. Response owns participation.
Use the live reservation for admission and derive progress at read time. Keep only
the reaction that expires an unfinished response when eligibility ends.

Revision 2026-12-16. Make the invitation reservation survive rebuilds. Guard saves
and submits with current access and the reviewed version. Present consent before questions.

## Outcomes & Retrospective

The generated conformance suite passed all 20 Response witnesses, with 18
symbolically verified. The answer patch remains an opaque v1 codec boundary
covered by concrete validation and branching tests. The final candidate passed
the build, conformance, migration, PostgreSQL, and OpenAPI checks. The isolated
HTTP rerun at `.artifacts/http-conformance/run.wh98PD` passed with a disposable
database, followed by the formatter and strict OKF checks.

The paused-worker tests exercised fifty HTTP opens, participation without an
invitation event, a branch flip and deliberate blank, atomic patch rejection,
credential replacement between save preparation and append, and competing saves,
submissions, invitation ends and instrument close. The worker caught up to
submitted and expired responses, and the signed submission facts contained
neither answers nor path. The distinctive test answer was absent from HTTP logs
and recorded spans. Results and deletion can now build on the durable reservation
and the response projection.


## Context and Orientation

See the [bounded-context decision](../adr/mondo-bounded-context.md).
Invitation owns eligibility. Response owns participation and answers.

The repository root is the working directory for every command. This plan is the fifth child
of
[`docs/masterplans/1-bootstrap-mondo-the-invited-spine-on-the-keiro-runtime.md`](../masterplans/1-bootstrap-mondo-the-invited-spine-on-the-keiro-runtime.md)
and starts only when
[`docs/plans/4-issue-invitations-and-links-to-a-fixed-audience.md`](4-issue-invitations-and-links-to-a-fixed-audience.md)
is complete.

What exists when this plan starts, and what this plan uses of it:

- `Mondo.Instrument.Definition` in `mondo-core`: `Definition`, `Question`, `QuestionId`,
  `AnswerDomain` with eight cases, `Option`, `BranchRule`, `Condition`, and `ValidDefinition`.
  The table `mondo.revisions` holds one immutable definition per instrument and revision
  number.
- `mondo.instrument_state`, one row per instrument with its state, written in the
  transaction that changes admission state.
- The `Invitation` aggregate in `domain/mondo/invitation.keiro`, with events for
  revocation, decline, expiry at the deadline and expiry on close.
- `mondo.invitation_identity`, one row per invitation with its instrument, respondent,
  revision, state, and deadline, written in the transaction of each invitation command.
- `Mondo.Invitation.Precondition` in `mondo-core`, the module that holds the in-transaction
  checks of every invitation command.
- `Mondo.Api.Auth` and the link marker in `Mondo.Invitation.Api`: route markers that yield a
  signed-in caller or the
  invitation a `Mondo-Link` header resolves to. A valid link identifies an issued invitation.
  The requested operation determines which response states allow access. Every refusal of a link is one response,
  `404 link_not_found`.
- `Mondo.Server.Seam` and `Mondo.Receipt`, the request receipt path; `Mondo.Api.Problem`;
  `Mondo.Integration.Producer` and the contract for channel `mondo.v1`; `Mondo.Workers.Registry`; and
  `scripts/http-conformance`.

The service contract is [`docs/initial-spec.md`](../initial-spec.md). Sections 4, 7, 8.1,
and 8.4 govern this plan. Terms:

- A **response** is one respondent's answers to one revision. Its state is in progress,
  submitted, expired, or withdrawn. This plan builds the first three.
- An **answer** is a value in the domain of its question. A *closed* domain can be counted; an
  *open* one, text, cannot.
- A **path** is the ordered list of the revision's questions with, for each, whether it was
  asked and why.
- A **required** question blocks submission and does not block saving.
- **Folding** a stream means reading its events in order and computing a value from them.
- A **precondition** is a check inside the transaction that appends an event and can cancel
  it.

Runtime facts to confirm against the pinned release: Kiroku's reading API is described in
`mori://shinzui/keiro-runtime-patterns/docs/kiroku-append-and-read`; subscriptions in
`mori://shinzui/keiro-runtime-patterns/docs/kiroku-subscriptions` and
`mori://shinzui/keiro-runtime-patterns/docs/messaging-kiroku-subscriptions`; reactions that
issue commands in `mori://shinzui/keiro-runtime-patterns/docs/messaging-process-managers`; and
reading a rejected command in
`mori://shinzui/keiro-runtime-patterns/docs/keiki-diagnosing-rejected-commands`. Resolve each with
`mori path <uri>`.

ADRs in `docs/adr/` when this plan starts cover the cohort pin, the ports boundary, caller
identity, authorization, request receipts, the instrument and invitation streams, revisions
and question identity, the fact contract, and link tokens. Read them. This plan writes ADRs
for the response stream and for validating answers outside the aggregate.

A rule from the MasterPlan binds every step here: an answer is written to the response's own
stream and nowhere else in this plan. No other stream links or copies it. Receipts, facts,
logs, spans, and error bodies carry identifiers only.

User-level rules that apply: use `mori` to locate dependency sources, never search `/` or
`/nix/store`, write cross-repository references as `mori://` URIs, use Conventional Commits,
and commit on the current branch.


## Plan of Work

**Milestone 1: answers and paths, pure.** Add `mondo-core/src/Mondo/Response/Answer.hs`. An
`Answer` is one of: a boolean, one option key, a set of option keys, a scale level, a number,
a date, or text. `validateAnswer :: Limits -> Question -> Answer -> Either AnswerProblem ()`
checks the answer's form against the question's domain and then its bounds. For formatted
text the rules are: an email address has one `@`, a non-empty local part, a domain that
contains a dot, no whitespace, and at most 254 characters; a URL parses, has the scheme
`http` or `https`, and has a host; a telephone number, after spaces, hyphens, and parentheses
are removed, is `+` followed by 8 to 15 digits. An `AnswerProblem` holds the question's
identifier and a code such as `answer_wrong_kind`, `answer_out_of_bounds`,
`answer_unknown_option`, or `answer_bad_format`. It has no field for the answer.

Add `mondo-core/src/Mondo/Response/Path.hs` with
`computePath :: ValidDefinition -> Map QuestionId Answer -> Path`. It walks the questions in
order. A question with no rule is asked. A question with a condition is asked when the
condition holds over the answers of earlier questions that are themselves asked. A `Path` is
a list of steps, one per question: the identifier, asked or skipped, and the reason
(unconditional, condition met, condition not met). The function takes no clock, performs no
effect, and calls nothing outside `mondo-core`. An atomic test on an absent answer is false. Apply
boolean connectives normally.
Track explicit optional blanks so `nextQuestion` advances past a deliberate blank.
Add `nextQuestion`, the first asked question still pending, and `submissionProblems`, which returns
every asked required question with
no answer and every answer on an asked question that fails validation.

**Milestone 2: opening a response.** Add the member `domain/mondo/response.keiro`, register
it, and declare `ResponseId` with prefix `response` and the enums for the respondent kind
(person, agent, link holder) and for how the response is collected (form, API,
conversation). The aggregate `Response` has the states `Missing`, `InProgress`, `Submitted`,
and `Expired`, and a register that counts saves. Declare it with no snapshot policy. Its
first command, `OpenResponse`, carries the response, the instrument, the revision, the
identity policy, the respondent kind, the subject when the respondent is a subject, the
collection mode, an optional run reference, and the time. It does not carry the invitation.

Add `mondo.response_identity` with invitation as primary key. A live row holds a
unique response, instrument and pinned revision. Insert it with `ResponseOpened`.
A response event omits the invitation, so replay cannot reconstruct this relation.
Never truncate it in a rebuild. Maintain `mondo.response_state` keyed by response
inline with state and save count. EP-7 permits a spent reservation holding only
the invitation key. Missing state for a live reservation is an error. Fail closed.

For open, save and submit use the guarded append protocol. Serialize against close
and invitation changes in a consistent order using `mondo.instrument_state`,
`mondo.invitation_identity`, credentials, the reservation and `mondo.response_state`.
Lock the invitation even when no reservation exists. Match subject kind and reference
or recheck the current link digest, generation, expiry and revocation. Use database
time and the invitation's immutable revision even after republication. Never trust
the caller for identity, revision or path.

| Reservation and state | Authorized operation |
|---|---|
| No reservation | Only an issued invitation on an open instrument before its deadline can open a response. Concurrent opens return the same winner. |
| Live, in progress | Under the same admission conditions resume that response, save or submit it once. |
| Live, submitted | Allow respondent read and identical submit retry after authorization, even after close. EP-7 adds withdrawal. |
| Expired, withdrawn, suppressed, overdue for removal or spent | Deny further opens and answer access. Never allocate a replacement. |

Extend `Mondo.Invitation.Precondition` under the same lock. Only an issued invitation
with no reservation or a live unfinished response is outstanding. Enforce that on
decline, invitation revocation, expiry, deadline extension and link issue or rotation.
Revoking the existing credential remains possible after submission. If submit wins,
the timer and close handlers do nothing. If eligibility ends first, save and submit
fail even before the expiry worker runs. Check the deadline and instrument state
directly even when the invitation is still issued.

Add a pure function in `Mondo.Response.Participation` for `GET /my/invitations`,
the respondent detail routes in Milestone 5 and EP-6. Read current invitation state, reservation and response state in one
snapshot. Return `invitationState` separately from `participation`. No reservation
means `not_started`. A retained response supplies `in_progress`, `submitted` or
`expired`. EP-7 maps spent or suppressed responses to `unavailable` without a
reason and omits erased invitations. Never infer a missing response from projection
lag. Reading consent leaves participation unchanged. `ResponseOpened` starts it
with zero answers. No second command writes progress to Invitation.

**Milestone 3: saving and resuming.** Add `SaveAnswers`: the response, a list of entries,
each a question and an answer, clearing or optional blank, the expected save count
and the time. The core loads the revision's definition, refuses an entry for a question the
revision does not have with
`unknown_question`, validates each answer, and refuses the whole save with
`422 answer_invalid` and the list of problems when any fails. Reject duplicate entries. Fold the
candidate patch in question order.
Reject an explicit answer to a skipped question. Clear earlier answers and blank
markers that leave the path in the same event so they cannot reappear after a branch
changes back. Reject a stale count with `409 response_changed`. Accept only while in
progress. Repeat the admission checks of Milestone 2. Persist the normalized patch.

Add `mondo-core/src/Mondo/Response/Fold.hs`: `currentAnswers`, which folds a response's
events into a map from question to answer where a later entry replaces an earlier one and a
clearing removes it, and `saveCount`. Add a store function that reads one response's stream
and returns its state, answers, optional blanks and save count.

**Milestone 4: submitting and expiring.** Add `SubmitResponse`: the response, the path, the
expected save count and the time. The core folds the stream, computes the path,
and refuses with `422 response_incomplete` and the list from `submissionProblems` when that
list is not empty. The aggregate rejects the command with `response_changed` when the count
differs from its register, and the handler returns 409 for review before a fresh submit. Submitting a
submitted response is a no-op that returns the same result. The precondition repeats the row
checks.

Add `ExpireResponse`, a no-op unless the state is in progress. Register
`Mondo.Response.Worker` in `mondo-workers` to consume the four invitation ending
events. Resolve the live reservation and issue `ExpireResponse` for an unfinished
response. Recheck under lock. Duplicate events and missing or spent reservations
do nothing.

Map `ResponseSubmitted` to `response.submitted` in the contract adapter and producer. It carries
the instrument, the
revision, the response, and the time. It names the respondent's subject only when the
identity policy is attributed and the respondent is a subject. It carries no answer and no
path, because a path reveals which way a condition went.

**Milestone 5: the HTTP slice.** Add `Mondo.Response.Api` and `Mondo.Response.Handler`. For a
signed-in subject, under `/my/invitations/{id}/response`: `POST` opens, `GET` reads,
`PUT .../answers` saves, and `POST .../submit` submits. For a link holder the same four
under `/link/response`, with the invitation taken from the `Mondo-Link` header. The subject
routes answer `404 invitation_not_found` unless the invitation's respondent is the caller's
own subject.

First expose the policy, what attribution means, voluntary flag, retention and
revision-specific consent text through `GET /my/invitations/{id}` and `GET /link/invitation`.
These return no questions. Require the displayed revision as an acknowledgement on
open and bind it to the invitation. A mismatch creates no response. The respondent
read returns the pinned wording and domains for asked questions only, visible answers,
the save count, asked path and next question. On submission return the stored path and
answers to asked questions. Every read, even a stream fold or receipt replay, checks
live authority. Never bypass it by guessing a response id.

An agent caller must send a run reference when it opens a response, or the answer is
`422 run_reference_required`. The receipt of every response command is scoped to the
respondent: the subject, or the invitation for a link holder.

Add the table `mondo.responses` as a subscription read model in
`domain/mondo/read-side.keiro`: response, instrument, revision, respondent kind, subject,
collection mode, run reference, state, opened at, submitted at, and the submitted path. It
holds no answer. Give its projection writer and rebuild group names that the next plan can
add a second table to.

Regenerate `docs/openapi.json`, extend `mondo-client`, add `tests/api/responses.hurl` as the
suite `responses`, and write the two ADRs.


## Concrete Steps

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
nix develop -c cabal test mondo-workers:mondo-workers-test
nix develop -c just openapi
nix develop -c ./scripts/http-conformance
nix develop -c just check
```

Saving by hand, against a server on port 8080, for a link holder:

```bash
curl -s -X PUT http://127.0.0.1:8080/link/response/answers \
  -H "Mondo-Link: $TOKEN" -H 'Idempotency-Key: save-1' -H 'Content-Type: application/json' \
  -d '{"expectedSaveCount":0,"answers":[{"question":"question_01aaa...","answer":{"kind":"scale","value":14}}]}'
```

```text
{"type":"about:blank","title":"Answer invalid","status":422,"code":"answer_invalid",
 "detail":"One answer is outside its domain.","retryable":false,
 "problems":[{"question":"question_01aaa...","code":"answer_out_of_bounds"}]}
```

The body names the question and does not contain `14`. Field names are this plan's to
settle; the OpenAPI document is the record.

Commit after each milestone with a Conventional Commit message and these trailers:

```text
MasterPlan: docs/masterplans/1-bootstrap-mondo-the-invited-spine-on-the-keiro-runtime.md
ExecPlan: docs/plans/5-collect-responses-along-condition-paths.md
Intention: intention_01m9yp1pqterkam6e98prekvdy
```


## Validation and Acceptance

The plan is accepted when `nix develop -c just check` and `nix develop -c ./scripts/http-conformance`
exit zero and the `responses` suite shows these, which are acceptance scenarios 1, 2, 4, and
5 of the specification:

- Scenario 1. A response is submitted against revision 1. Revision 2 is then published with
  a reworded question. Reading the response returns revision 1's wording and domains.
- Scenario 2. A respondent saves two answers. A second client with the same credentials
  reads the response and finds both. A scale answer of 14 on a one-to-five scale is refused
  with the question named. A second submission answers the same result, and one
  `ResponseSubmitted` event exists.
- Scenario 4. A link's token reads and writes its own response. The same requests with
  another invitation's identifier in a `/my/` path, or with an unknown token, are refused.
  After the link is revoked, its token answers `link_not_found` on every response route.
- Scenario 5. On an instrument whose follow-up question has the condition "score at most 8",
  a respondent who answers 9 gets a path that skips the follow-up and can submit without it.
  One who answers 6 is asked it. Changing the answer from 6 to 9 after answering the
  follow-up gives a path that skips it, and the submitted response shows no answer for it.
- Submitting with a required asked question unanswered answers `422 response_incomplete` and
  names it.
- Saving after the instrument is closed, and after the invitation's deadline, is refused.

And these, outside the suite:

- A property test: `computePath` returns the same path for the same definition and answers,
  and a skipped question's answer never changes the path.
- `computePath` has a pure type, and `mondo-core/mondo-core.cabal` names no model client and
  no `shikumi` package. That is the evidence for "no model call is made".
- Open revision 1 after revision 2 is published. Read consent and policy before
  questions. Acknowledge the wrong revision, then the correct one. Validate against
  revision 1. An agent acting for an invited person cannot answer as that person.
- Pause workers. Rotate a link between resolution and save, race close with open and
  save with submit. No stale authorization or unreviewed save wins. Rebuild the views
  and resume the original response through the same reservation.
- Turn a branch off and back on. The old value stays cleared. Leave an optional question
  blank and advance to the next. A patch containing one invalid answer changes nothing.
- A server test sends fifty concurrent open requests for one invitation. One response stream
  exists afterwards.
- With workers paused, read consent, open and submit. The invitation stays issued
  and its stream version stays fixed. The caller sees `not_started`, `in_progress`
  and `submitted` in turn. Rebuild and compare. Expire another invitation with an
  unfinished response, resume workers and verify that the response expires.
- Race submit against decline, invitation revocation, expiry and close. Assert
  both orderings. A winning submit survives timers and disallows extension or a new
  credential. Revoke its existing link and deny read. A winning end blocks submit
  immediately. Redelivery never expires a submitted response.
- A test searches the server's log output and recorded spans of a full exchange for a
  distinctive text answer and finds nothing.
- The `response.submitted` fact contains no answer and no path.


## Idempotence and Recovery

An authorized repeat open resumes the existing unfinished response while eligible. A save with the same key is answered from its
receipt; a save with new content requires a new key and the current save count. A
second submission is a no-op. The worker resumes from its subscription position after a
restart, and every command it issues is a no-op when already applied. Migrations are
forward-only. A stale submit returns `409 response_changed` for a fresh review.


## Interfaces and Dependencies

Prerequisite: `docs/plans/4-issue-invitations-and-links-to-a-fixed-audience.md` is Complete. New
library, inside the pinned cohort:
`network-uri`, for URL validation.

What later plans depend on:

- The `Response` aggregate in `domain/mondo/response.keiro` and its events `ResponseOpened`,
  `AnswersSaved`, `ResponseSubmitted`, and `ResponseExpired`.
  `docs/plans/7-remove-responses-by-retention-withdrawal-and-erasure.md` adds a
  withdrawal command to it.
- `Mondo.Response.Answer` (`Answer`, `validateAnswer`), `Mondo.Response.Path` (`Path`,
  `computePath`), and `Mondo.Response.Fold` (`currentAnswers`).
- `mondo.response_state`, the synchronous state and save count, and
  `mondo.response_identity`, the one join between an invitation and a response.
  `docs/plans/7-remove-responses-by-retention-withdrawal-and-erasure.md` uses it to find the
  responses of a person's invitations. It preserves a spent reservation whenever
  the invitation survives.
- `Mondo.Response.Participation` for the respondent and owner reads.
- `mondo.responses`, with its projection writer and rebuild group.
  `docs/plans/6-serve-results-and-progress-under-the-identity-policy.md` adds the
  table `mondo.response_answers` to the same writer.
- The response stream's name, derived from the response identifier, which
  `docs/plans/7-remove-responses-by-retention-withdrawal-and-erasure.md`
  passes to the hard delete.
- The receipt scope of a respondent: the subject, or the invitation for a link holder.
