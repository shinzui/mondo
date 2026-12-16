---
id: 6
slug: serve-results-and-progress-under-the-identity-policy
title: "Serve results and progress under the identity policy"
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
      note: "Cover small cells, voluntary progress, revision scope and direct reads during removal."
  revisions:
    - model: "gpt-6.3-astra"
      harness: "codex-cli"
      at: 2026-12-16T09:56:45Z
      mode: "update"
      note: "Test threshold and pagination rules on live submitted responses and supply the removal acceptance surfaces."
    - model: "gpt-6.2-sol"
      harness: "codex-cli"
      at: 2026-12-16T19:12:12Z
      mode: "implement"
      note: "Record owner-approved results disclosure and implement the results and progress slice."
---

# Serve results and progress under the identity policy

This ExecPlan is a living document. The sections Progress, Surprises & Discoveries,
Decision Log, and Outcomes & Retrospective must be kept up to date as work proceeds.
If durable project context changes, update or create ADRs in docs/adr/ in the same change.
Record friction met while implementing in the friction-log bundle as it occurs (see FRICTION.md).


## Purpose / Big Picture

After this plan the owner of an instrument can see what came back. They read progress: how
many respondents were asked, have started, and have submitted, and who. They read results:
for each countable question, how many gave each answer; for each text question, the answers;
and for every question, how many respondents were asked it and left it blank and how many
were never asked it because a condition skipped it. They read one response with its answers
and its path. A program, an agent acting for the owner, reads the submitted responses of one
revision in bounded pages. A result for a group smaller than the instrument's minimum group
size is withheld, and on a voluntary instrument nobody is reported as not having answered.

Every read is shaped by one function of the identity policy. Only the attributed policy can
be created in this initiative, and that function refuses every other policy, so a later
policy cannot be read through these routes by accident.


## Progress

- [x] M1 (2026-12-16): The response subscription writes answers and final path steps.
      The PostgreSQL test replayed both tables, redelivered an earlier save, and
      verified adoption rebuilt a fixture with pre-results rows. The live worker
      projected the branch changes and cleared expired drafts in the isolated
      HTTP fixture. Generated conformance passed with all three response targets.
- [x] M2 (2026-12-16): The isolated fixture verified single-revision and combined
      results, range summaries, and direct open-answer reads. A group of three
      was withheld at a minimum of five. Five equal answers were visible, and
      the 4/1 split withheld its cells and total.
- [x] M3 (2026-12-16): With workers paused, progress showed three asked, two
      started, and one submitted. The unfinished response still counted as
      started after expiry. Voluntary progress omitted the small remaining group
      and its members from totals and invitation pages.
- [x] M4 (2026-12-16): Owners could read individual attributed submissions below
      the minimum. A delegated agent read a fixed revision and continued after
      another revision was published. The typed client walked tied timestamps
      in both directions, and the undelegated agent was denied.
- [x] M5 (2026-12-16): Mounted routes, OpenAPI, the typed client, and the 17-request
      `results` Hurl suite passed the full check and isolated HTTP fixture.


## Surprises & Discoveries

- An existing response subscription may have checkpointed the saves needed to
  populate the new targets. The migration marks existing rows for replay.
  `mondo-server adopt-projections` rebuilds the catalog group before those rows
  can serve results, and retries resume an interrupted replay.


## Decision Log

- Decision: Results are computed by aggregation over one row per answered question. No
  counter is stored.
  Rationale: `docs/initial-spec.md` section 17.2 requires that removing a response corrects
  the counts. Deleting its rows corrects an aggregate with no further step, and a stored
  counter would be one more thing to repair.
  Date: 2026-12-16

- Decision: A question's results across revisions are added together under its identifier,
  with labels taken from the newest revision that contains it.
  Rationale: An earlier plan made a question identifier keep an equal answer domain across
  revisions, which is what makes the counts comparable.
  Date: 2026-12-16

- Decision (owner-approved): The minimum group size governs counts, breakdowns, and the read
  for a program. Under the attributed policy it does not hide an individual response from
  the owner. Its default is 1.
  Rationale: The specification's section 9 says the attributed reader sees each answer with
  its respondent, and that a count or breakdown for a smaller group is withheld. Both hold
  only if the rule applies to aggregates.
  Date: 2026-12-16

- Decision (owner-approved): On a voluntary instrument, progress lists the individuals who
  submitted and reports everyone else as one count, which is itself withheld when it is
  below the minimum group size and not zero.
  Rationale: Section 6 says declining or not answering is reported for no individual. A count
  of one would report it for an individual.
  Date: 2026-12-16

- Decision (owner-approved). Withhold a breakdown if it contains a nonzero cell
  below the minimum. Omit totals and page metadata that would reconstruct a
  suppressed cell. A disclosed group can show true zero counts.
  Date: 2026-12-16

- Decision: One function decides what a reader may see, and it withholds everything under a
  policy other than attributed.
  Rationale: The confidential and anonymous policies are not designed yet. A read path that
  fails closed cannot leak when they arrive.
  Date: 2026-12-16

- Decision: For a number question the result is the count, the minimum, the maximum, and the
  mean. For a date question it is the count, the earliest, and the latest. Every other closed
  domain gets a count per value.
  Rationale: A count per distinct number is unbounded and seldom what a reader wants.
  Date: 2026-12-16


Revision 2026-12-16 following the modeling review. Derive progress from invitations
and responses. Use overlapping totals because a respondent who submits was
also asked and started. Keep the current state of each row separate from totals.

Revision 2026-12-16. Supply real readers before deletion testing and enforce visibility
at the requested scope, including small cells, direct reads and subsequent pages.

## Outcomes & Retrospective

`nix develop -c just check` passed on 2026-12-16. The isolated HTTP fixture at
`.artifacts/http-conformance/run.eIGJro` released its database lease after all
six suites and the typed pagination walks passed. The server test interrupted
a catalog rebuild and verified a fenced reader withheld partial data. Resuming
the rebuild restored the same submitted answer and path rows. The active-worker
test repeatedly read results while a saved response awaited submission and
verified the draft never contributed to the group.

The owner-approved visibility and the snapshot boundary are recorded in
[ADR-16](../adr/16-disclose-results-from-submitted-response-projections.md). Wide
scales represent zero-valued levels as inclusive `zeroRanges` to keep a large
authored interval from producing an unbounded list in the response. EP-7 can use
the real result, progress, invitation and response readers for removal tests.


## Context and Orientation

See the [bounded-context decision](../adr/mondo-bounded-context.md).
Results are derived from the submitted path and its pinned revision.

The repository root is the working directory for every command. This plan is the sixth child
of
[`docs/masterplans/1-bootstrap-mondo-the-invited-spine-on-the-keiro-runtime.md`](../masterplans/1-bootstrap-mondo-the-invited-spine-on-the-keiro-runtime.md)
and starts only when
[`docs/plans/5-collect-responses-along-condition-paths.md`](5-collect-responses-along-condition-paths.md)
is complete. This plan delivers the results and progress queries, their projection
targets and the rebuild proof required by
[the removal plan](7-remove-responses-by-retention-withdrawal-and-erasure.md).
That plan must exercise the actual readers and register both new tables.

What exists when this plan starts, and what this plan uses of it:

- The `Response` aggregate, one stream per response, with the events `ResponseOpened`,
  `AnswersSaved`, `ResponseSubmitted` (which carries the path), and `ResponseExpired`.
- `Mondo.Response.Answer` (`Answer`), `Mondo.Response.Path` (`Path`), and
  `Mondo.Instrument.Definition` (`Definition`, `Question`, `AnswerDomain`, `isClosedDomain`).
- The table `mondo.responses`, a read model written by a subscription over response events:
  response, instrument, revision, respondent kind, subject, state, times, and the submitted
  path. Its projection writer and rebuild group are declared in
  `domain/mondo/read-side.keiro`.
- The invitation view `mondo.invitations`, current eligibility in
  `mondo.invitation_identity` and EP-5's `Mondo.Response.Participation` over
  `mondo.response_identity` and `mondo.response_state`.
- `mondo.revisions` and `mondo.instrument_state`, which holds each instrument's identity
  policy, minimum group size, and voluntary flag.
- `Mondo.Subject.Caller`, which carries a subject, its kind, and the person an agent acts
  for; `Mondo.Authorization` with the permission `ReadResults`; `Mondo.Api.Problem`; and
  `scripts/http-conformance`.

The service contract is [`docs/initial-spec.md`](../initial-spec.md). Sections 4, 6, 9, and
11 govern this plan. Terms:

- A **closed** answer domain can be counted: yes or no, single choice, multiple choice,
  scale, number, and date. An **open** one, text or formatted text, cannot.
- A question is **skipped** for a response when its condition was not met and it was never
  asked. It is **blank** when it was asked, is optional, and has no answer.
- The **minimum group size** is a number each instrument sets. A count or breakdown for
  fewer responses than that is withheld.
- A **voluntary** instrument is one where declining or not answering is reported for no
  individual.
- A **program** is an agent that acts for a person. It reads with that person's authority.
- A **read model** is a table that queries read; a **projection writer** fills it from
  events; a **rebuild** regenerates a whole group through the projection catalog.

Standards to read, resolved with `mori path <uri>`:
`mori://shinzui/keiro-runtime-patterns/docs/keiro-read-models-and-projections`,
`mori://shinzui/keiro-runtime-patterns/docs/keiro-projection-catalogs`,
`mori://shinzui/keiro-runtime-patterns/docs/keiki-exact-projection-domains`,
`mori://shinzui/keiro-runtime-patterns/docs/kiroku-transactions-and-projections`, and
`mori://shinzui/haskell-jitsurei/docs/api-relay-pagination`. The Keiro guide for the read
side of the DSL is `mori://shinzui/keiro/okf/user-documentation/concepts/DOC-30`.

ADRs in `docs/adr/` when this plan starts cover the cohort pin, the ports boundary, caller
identity, authorization, request receipts, the three business streams, revisions and question
identity, the fact contract, link tokens, and validating answers outside the aggregate. Read
them. This plan writes an ADR for results by aggregation and for the read rules of the
identity policy.

A rule from the MasterPlan binds this plan: an answer may exist only in a response's stream
and in tables that the removal registry names. Both tables this plan adds hold answers or
what follows from them, so both are named there. Logs, spans, and error bodies carry
identifiers only.

User-level rules that apply: use `mori` to locate dependency sources, never search `/` or
`/nix/store`, write cross-repository references as `mori://` URIs, use Conventional Commits,
and commit on the current branch.


## Plan of Work

**Milestone 1: the tables.** Add a migration for `mondo.response_answers`: response,
instrument, revision, question, and the answer as `jsonb`, with the primary key on response
and question and an index on instrument, revision, and question. Add
`mondo.response_path_steps`: response, instrument, revision, question, and whether it was
asked, with the same key and index.

Declare both as targets of the existing response projection writer in
`domain/mondo/read-side.keiro`, in the same rebuild group as `mondo.responses`. On
`AnswersSaved` the writer upserts or deletes one row per entry. On `ResponseSubmitted` it
inserts the path steps and deletes the answer rows of skipped questions. On `ResponseExpired`
it deletes the response's rows from both tables. Every answer read requires both a submitted
`mondo.responses` view and a live
`mondo.response_identity` reservation with submitted `mondo.response_state`.
Use one consistent database snapshot for authorization, selection, threshold and data.
Progress starts from all live invitations, including those without responses.
Honor catalog fencing and ordered, idempotent delivery. Never checkpoint failed writes.

Add a workers test that drives several responses through saving, changing answers,
submitting, and expiring, records both tables, rebuilds the group, and compares. Redeliver an older
save after submission. It cannot restore a skipped answer or move a cursor backward.

**Milestone 2: results.** Add `mondo-core/src/Mondo/Results/Policy.hs`. It defines what a
reader may see as a function of the identity policy, the minimum group size, and the size of
the group in question. Under the attributed policy it allows individual answers with their
respondent and allows aggregates for a group at or above the minimum, subject to the cell rule
below. Under any other policy
it allows nothing. Every handler in this plan calls it and none decides visibility itself.

Add `mondo-core/src/Mondo/Results/Query.hs` and the read model declarations for the queries.
`instrumentResults` takes an instrument and an optional revision. With a revision it reads
that revision's responses; without one it reads all revisions. For each question it returns
the number of submitted responses in which it was asked and answered, asked and left blank,
and skipped, and then by domain: a count per value for yes or no, single choice, multiple
choice, and scale, with every authored value present even at zero; count, minimum, maximum,
and mean for a number; count, earliest, and latest for a date; and for an open question only
the number of answers. When the number of submitted responses in scope is below the minimum
group size the whole result is marked withheld and carries no counts. When the number of
responses in which one question was asked is below it, that question is marked withheld.

Across revisions count only responses whose definition contained the question.
Keep the actual revision on each row. Count multiple choice once per selected option.
Apply the threshold before pagination to each requested group, including answer
buckets, blank and skipped counts, number and date summaries and progress states.
Withhold the whole affected breakdown if any nonzero cell is below
the minimum. Omit totals and page metadata that would reconstruct a suppressed cell.
A withdrawn response must change the threshold decision on the next read.

`openAnswers` returns the answers to one open question in pages, each with its response
and, under the attributed policy, its respondent. Apply the same revision,
question and minimum checks even on a direct call. Use Relay connections with stable
ordering and queries scoped to the authorized instrument and revision filter. Use explicit revision
parameters on continuation requests. Validate scope
independently on each request. Use a unique tie-breaker and walk duplicate sort
values both ways through `relay-pagination-conformance`. Exempt only pagination
400s from problem details, using `RelayPageError`. Across revisions the set of
distinct questions can grow without bound, so page these results as well. Distinguish person, agent
and link holder in attributed reads.

**Milestone 3: progress.** Add `Mondo.Results.Progress`. Start with one row per
visible invitation in `mondo.invitation_identity`. Left join the reservation and
current response state in the same snapshot. Apply EP-5's `Mondo.Response.Participation`.
Never depend on the timing of an answer projection. `instrumentInvitations` pages
these rows with the permitted respondent, `invitationState` and `participation`.
`instrumentProgress` computes three overlapping totals before pagination.

| Total | Count once per invitation |
|---|---|
| `asked` | Every invitation in scope, including declined, revoked and expired invitations |
| `started` | A visible response in progress, submitted or expired, even with no saved answers |
| `submitted` | A visible submitted response |

Always require `submitted ≤ started ≤ asked`. In EP-7 a withdrawn or removed
response contributes to neither response count. A surviving invitation still counts
as asked. Exclude a suppressed or erased invitation from all three counts.

Apply the visibility policy to both totals and pages. For a voluntary instrument
name only submitted respondents. Replace the other detail, including the started
total, with one count of those who have not submitted. Withhold a small nonzero
count and any totals or breakdowns that would reveal it by subtraction. Never leak
the unfiltered count in page metadata.

**Milestone 4: one response, and the read for a program.** `GET /responses/{id}` returns one
response to a caller with `ReadResults` on its instrument: the revision's questions as
published, the answers to asked questions, the path, the respondent, how it was collected,
and the run reference when the respondent is an agent. A response in progress or expired is
`404 response_not_found` on this route; a respondent reads their own unfinished response
through the routes of `docs/plans/5-collect-responses-along-condition-paths.md`.

`GET /instruments/{id}/responses` is the bounded read. It requires a revision, or fixes the
current one on the first page and requires that revision on subsequent pages, and names the
revision it read in its answer. It returns submitted responses of
that revision in pages of at most 200, each with its answers and path. Authority comes from
`Mondo.Subject.callerOwner`: an agent that acts for a person reads with that person's
permission, and an agent that acts for no one reads only instruments it owns. When the
number of submitted responses of that revision is below the minimum group size the read is
withheld as a whole. The answer marks each response as a person’s, an agent’s or a link holder’s, so that a
program never counts an agent's response as a person's.

**Milestone 5: the HTTP slice.** Add `Mondo.Results.Api` and `Mondo.Results.Handler` with:

- `GET /instruments/{id}/progress` and `GET /instruments/{id}/invitations`
- `GET /instruments/{id}/results` with an optional `revision` parameter
- `GET /instruments/{id}/results/questions/{questionId}/answers`
- `GET /instruments/{id}/responses` and `GET /responses/{id}`

Each needs `ReadResults` and answers `404 instrument_not_found` or `404 response_not_found`
to a caller without it, so that a member who does not own an instrument learns nothing about
it. Report freshness from the durable cursor of each participating view. A timestamp
alone cannot establish that multiple projections have caught up. Regenerate `docs/openapi.json`,
extend `mondo-client`, add
`tests/api/results.hurl` as the suite `results`, and write the ADR.


## Concrete Steps

After each change to a `.keiro` file:

```bash
nix develop -c just keiro-check
nix develop -c just keiro-scaffold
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

Result payload excerpt for a scale question and a conditional text follow-up after
three submissions, omitting the pagination envelope:

```bash
curl -s "http://127.0.0.1:8080/instruments/$INSTRUMENT/results?revision=1" \
  -H "Authorization: Bearer $MONDO_TOKEN"
```

```json
{ "instrumentId": "instrument_01...", "revision": 1, "responses": 3, "withheld": false,
  "questions": [
    { "question": "question_01aaa...", "answered": 3, "blank": 0, "skipped": 0,
      "counts": [ { "value": 6, "count": 1 }, { "value": 9, "count": 2 } ] },
    { "question": "question_01bbb...", "answered": 1, "blank": 0, "skipped": 2, "answers": 1 }
  ] }
```

The real answer lists every level of the scale, including those with a count of zero. Field
names are this plan's to settle; the OpenAPI document is the record.

Commit after each milestone with a Conventional Commit message and these trailers:

```text
MasterPlan: docs/masterplans/1-bootstrap-mondo-the-invited-spine-on-the-keiro-runtime.md
ExecPlan: docs/plans/6-serve-results-and-progress-under-the-identity-policy.md
Intention: intention_01m9yp1pqterkam6e98prekvdy
```


## Validation and Acceptance

The plan is accepted when `nix develop -c just check` and `nix develop -c ./scripts/http-conformance`
exit zero and the `results` suite shows:

- With disclosure allowed, invite three subjects. One submits, one opens without
  saving and one only reads consent. Assert `asked = 3`, `started = 2` and
  `submitted = 1`. All three invitations are issued. The rows show `submitted`,
  `in_progress` and `not_started`. Repeat with workers paused and after rebuild.
  Expire the unfinished response. It still counts as started and contributes no result.
- On the instrument of the example above, a respondent who scored 9 counts as skipped for
  the follow-up, and one who scored 6 and left the optional follow-up empty counts as blank.
- Results for revision 1, for revision 2, and across both differ as the submissions do, and
  the totals across both are the sums.
- An expired response contributes to no result. Its invitation can still count in progress.
- With the minimum group size set to 5 and three submissions, results answer
  `"withheld": true` with no counts, and so does the read for a program. After two more
  submissions both return data for an unsplit group of five. Split that group 4/1
  and withhold the breakdown including indirect totals. Exercise open answers,
  skipped and blank counts and pagination directly.
- On a voluntary instrument the invitation list names only those who submitted.
  No page, cursor or total exposes the suppressed group. A question introduced in
  revision 2 contributes neither a skip nor a blank for revision 1. Publish revision
  3 between program pages and verify the second page still reads revision 2.
- A caller who does not own the instrument gets 404 on every route here, and reads their own
  response through `/my/invitations/{id}/response`.
- A token marked as an agent acting for the owner reads `GET /instruments/{id}/responses`.
  The same agent with no person to act for gets 404. The answer names the revision read.

And these, outside the suite:

- The rebuild test of Milestone 1.
- A unit test of `Mondo.Results.Policy` for every identity policy: only attributed allows
  anything.
- A server test saves and submits responses while reading results repeatedly; a count never
  includes a response whose state is not submitted.

This demonstrates the results part of acceptance scenario 1 and the minimum-group-size part
of scenario 7 of the specification. The confidential part of scenario 7 is outside this
initiative.


## Idempotence and Recovery

Every route here is a read. Rebuild the response group through catalog operations. Keep the
durable invitation reservation intact. Test interrupted rebuild and promotion without
exposing partial rows. The removal plan exercises the lease and cleanup races.
Migrations are forward-only.


## Interfaces and Dependencies

Prerequisite: `docs/plans/5-collect-responses-along-condition-paths.md` is Complete. Reuse the four
Relay packages from the revision list.

What exists after this plan, for
`docs/plans/7-remove-responses-by-retention-withdrawal-and-erasure.md` and for later work:

- `mondo.response_answers` and `mondo.response_path_steps`, both targets of the response
  projection writer and both to be named in `Mondo.Removal.removalDrops`.
- `Mondo.Results.Policy`, the one place where the identity policy shapes a read. Future policies also
  require review of storage, timing, facts and authorization.
- The route group under `/instruments/{id}/results`, `/instruments/{id}/progress`,
  `/instruments/{id}/invitations`, `/instruments/{id}/responses`, and `/responses/{id}`.
