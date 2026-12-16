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

- [ ] M1: Answers and path steps of responses are projected into two tables, and a rebuild of
      the projection produces the same rows.
- [ ] M2: The results query returns counts, open answers, and blank and skipped counts, for
      one revision and across revisions, and withholds a group below the minimum size.
- [ ] M3: The progress query and the invitation list work, and a voluntary instrument reports
      no individual as not having answered.
- [ ] M4: The owner reads one response, and a program reads the responses of one revision in
      bounded pages under the authority of the person it acts for.
- [ ] M5: The routes, the OpenAPI document, the typed client, and the `results` Hurl suite are
      complete.


## Surprises & Discoveries

(None yet.)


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

- Decision (provisional): The minimum group size governs counts, breakdowns, and the read
  for a program. Under the attributed policy it does not hide an individual response from
  the owner. Its default is 1.
  Rationale: The specification's section 9 says the attributed reader sees each answer with
  its respondent, and that a count or breakdown for a smaller group is withheld. Both hold
  only if the rule applies to aggregates.
  Date: 2026-12-16

- Decision (provisional): On a voluntary instrument, progress lists the individuals who
  submitted and reports everyone else as one count, which is itself withheld when it is
  below the minimum group size and not zero.
  Rationale: Section 6 says declining or not answering is reported for no individual. A count
  of one would report it for an individual.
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


## Outcomes & Retrospective

(To be filled during and after implementation.)


## Context and Orientation

The repository root is the working directory for every command. This plan is the sixth child
of
[`docs/masterplans/1-bootstrap-mondo-the-invited-spine-on-the-keiro-runtime.md`](../masterplans/1-bootstrap-mondo-the-invited-spine-on-the-keiro-runtime.md)
and starts only when
[`docs/plans/5-collect-responses-along-condition-paths.md`](5-collect-responses-along-condition-paths.md)
is complete. It shares one artifact with
[`docs/plans/7-remove-responses-by-retention-withdrawal-and-erasure.md`](7-remove-responses-by-retention-withdrawal-and-erasure.md):
the list of tables that removal must clean. If that plan is already implemented when this one
starts, add a drop for each table this plan creates to `Mondo.Removal.removalDrops` in
`mondo-core` in the same change, and its catalog test will fail until you do. If it is not,
that plan inventories these tables when it runs.

What exists when this plan starts, and what this plan uses of it:

- The `Response` aggregate, one stream per response, with the events `ResponseOpened`,
  `AnswersSaved`, `ResponseSubmitted` (which carries the path), and `ResponseExpired`.
- `Mondo.Response.Answer` (`Answer`), `Mondo.Response.Path` (`Path`), and
  `Mondo.Instrument.Definition` (`Definition`, `Question`, `AnswerDomain`, `isClosedDomain`).
- The table `mondo.responses`, a read model written by a subscription over response events:
  response, instrument, revision, respondent kind, subject, state, times, and the submitted
  path. Its projection writer and rebuild group are declared in
  `domain/mondo/read-side.keiro`.
- The table `mondo.invitations`, a read model of invitations with their state, and
  `mondo.response_identity`, which joins an invitation to its response.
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
  events; a **rebuild** empties it and fills it again from the whole history.

Standards to read, resolved with `mori path <uri>`:
`mori://shinzui/keiro-runtime-patterns/docs/keiro-read-models-and-projections`,
`.../docs/keiro-projection-catalogs`, `.../docs/keiki-exact-projection-domains`,
`.../docs/kiroku-transactions-and-projections`, and
`mori://shinzui/haskell-jitsurei/docs/api-relay-pagination`. The Keiro guide for the read
side of the DSL is `docs/user/keiro-dsl-queues-and-read-models.md` in `mori://shinzui/keiro`;
no document URI is registered for it yet.

ADRs in `docs/adr/` when this plan starts cover the cohort pin, the ports boundary, caller
identity, authorization, request receipts, the three streams, revisions and question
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
it deletes the response's rows from both tables. Every query in this plan joins
`mondo.responses` and takes only responses whose state is submitted, so the working answers
of a response in progress are never counted.

Add a workers test that drives several responses through saving, changing answers,
submitting, and expiring, records both tables, rebuilds the group, and compares.

**Milestone 2: results.** Add `mondo-core/src/Mondo/Results/Policy.hs`. It defines what a
reader may see as a function of the identity policy, the minimum group size, and the size of
the group in question. Under the attributed policy it allows individual answers with their
respondent and allows aggregates for a group at or above the minimum. Under any other policy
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

`openAnswers` returns the answers to one open question in pages, each with its response
and, under the attributed policy, its respondent.

**Milestone 3: progress.** Add `Mondo.Results.Progress`. `instrumentProgress` counts the
instrument's invitations by state. `instrumentInvitations` lists them in pages with the
respondent and state. On a voluntary instrument the list contains only invitations whose
state is submitted, and the counts for every other state are replaced by one count of
respondents who have not submitted, withheld when it is below the minimum group size and
not zero.

**Milestone 4: one response, and the read for a program.** `GET /responses/{id}` returns one
response to a caller with `ReadResults` on its instrument: the revision's questions as
published, the answers to asked questions, the path, the respondent, how it was collected,
and the run reference when the respondent is an agent. A response in progress or expired is
`404 response_not_found` on this route; a respondent reads their own unfinished response
through the routes of `docs/plans/5-collect-responses-along-condition-paths.md`.

`GET /instruments/{id}/responses` is the bounded read. It requires a revision, or uses the
current one, and names the revision it read in its answer. It returns submitted responses of
that revision in pages of at most 200, each with its answers and path. Authority comes from
`Mondo.Subject.callerOwner`: an agent that acts for a person reads with that person's
permission, and an agent that acts for no one reads only instruments it owns. When the
number of submitted responses of that revision is below the minimum group size the read is
withheld as a whole. The answer marks each response as a person's or an agent's, so that a
program never counts an agent's response as a person's.

**Milestone 5: the HTTP slice.** Add `Mondo.Results.Api` and `Mondo.Results.Handler` with:

- `GET /instruments/{id}/progress` and `GET /instruments/{id}/invitations`
- `GET /instruments/{id}/results` with an optional `revision` parameter
- `GET /instruments/{id}/results/questions/{questionId}/answers`
- `GET /instruments/{id}/responses` and `GET /responses/{id}`

Each needs `ReadResults` and answers `404 instrument_not_found` or `404 response_not_found`
to a caller without it, so that a member who does not own an instrument learns nothing about
it. Each answer carries the time of the newest event the read model has applied, so a client
can tell how current it is. Regenerate `docs/openapi.json`, extend `mondo-client`, add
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

Results for an instrument with a scale question and a conditional text follow-up, after
three submissions:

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

- With three subjects invited, one submitted, one started, and one untouched, progress
  reports asked 1, started 1, and submitted 1, and the invitation list names each.
- On the instrument of the example above, a respondent who scored 9 counts as skipped for
  the follow-up, and one who scored 6 and left the optional follow-up empty counts as blank.
- Results for revision 1, for revision 2, and across both differ as the submissions do, and
  the totals across both are the sums.
- A response that expired is in no count.
- With the minimum group size set to 5 and three submissions, results answer
  `"withheld": true` with no counts, and so does the read for a program. After two more
  submissions both return data.
- On a voluntary instrument the invitation list names only those who submitted.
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

Every route here is a read. The two tables can be dropped and rebuilt from the streams at
any time with the rebuild the standard describes; while a rebuild runs, Kiroku holds a
history-retention lease, and the removal routine of `docs/plans/7-remove-responses-by-retention-withdrawal-and-erasure.md` waits for it.
Migrations are forward-only.


## Interfaces and Dependencies

Prerequisite: `docs/plans/5-collect-responses-along-condition-paths.md` is Complete. New library, inside the pinned cohort:
`relay-pagination`, if an earlier plan has not already added it.

What exists after this plan, for `docs/plans/7-remove-responses-by-retention-withdrawal-and-erasure.md` and for later work:

- `mondo.response_answers` and `mondo.response_path_steps`, both targets of the response
  projection writer and both to be named in `Mondo.Removal.removalDrops`.
- `Mondo.Results.Policy`, the one place where the identity policy shapes a read. The work
  that adds the confidential and anonymous policies changes this module and nothing else in
  the read path.
- The route group under `/instruments/{id}/results`, `/instruments/{id}/progress`,
  `/instruments/{id}/invitations`, `/instruments/{id}/responses`, and `/responses/{id}`.
