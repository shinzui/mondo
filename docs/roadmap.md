# Roadmap

This file lists the work that Mondo's [initial specification](initial-spec.md) promises
or mentions and that no finished plan has delivered. It was written on 2026-12-19 from
three sources: section 1.2 of the specification, which lists the first release and the
later work; section 16, which lists the decisions still open; and the exclusion lists of
the two finished MasterPlans,
[the invited spine](masterplans/1-bootstrap-mondo-the-invited-spine-on-the-keiro-runtime.md)
and
[the public endpoint](masterplans/2-serve-landing-pages-public-instruments-behind-an-abuse-resistant-endpoint.md).

The specification says what Mondo is. This file says only what is left and what each item
waits on. To keep it true:

- When a plan is written for an item, move the item under "Planned" with a link to the
  plan.
- When a plan completes, remove its item. The finished plan and the specification are the
  record.
- When the owner settles an open decision, update section 16 of the specification first,
  then the item here that waited on it.


## Where things stand

Mondo runs as a standalone service. An owner writes an attributed instrument, publishes
immutable revisions, invites named respondents or holders of a link, and reads submissions,
aggregate results and progress. Respondents save answers along conditional paths and
submit once. A separate process, `mondo-public`, serves public instruments to visitors as
JSON and as an HTML form behind rate limits, form tokens, a built-in automation check and a
daily cap.

The specification's first release has eight lines. Five are built in full. Three are
built in part, and what each lacks is: decision programs, the confidential and anonymous
identity policies, and the Kikan binding. Each waits on a decision that is still open.


## Gates open on finished work

These belong to work that is otherwise complete. Nothing new is built for them.

- **The boundary review of `mondo-public`.** The process is deployed nowhere until a
  reviewer who did not write it passes it. The first review,
  [REV-1](reviews/1-boundary-review-of-the-public-endpoint-before-first-exposure.md),
  requested changes, and
  [a later plan](plans/14-close-the-boundary-review-findings-before-first-exposure.md)
  closed its findings. A second review by a different model decides the gate. The gate is
  in the public endpoint MasterPlan's Progress.
- **The intake drill's checkbox.** The same Progress section shows the 4,000-attempt
  drill as unticked. Its note records passing evidence for every phase, and the section's
  summary says both halves pass. Someone should tick it or say what is missing.
- **Two decision records are still Proposed.**
  [ADR-19](adr/19-store-public-access-on-the-instrument.md) and
  [ADR-21](adr/21-drop-answers-to-skipped-questions-in-one-step.md) describe behavior that
  is built and that the owner approved in section 16. Their status should say so.
- **One friction entry is not triaged**:
  [a failed guarded response command reports no cause](friction-log/9-a-failed-guarded-response-command-reports-no-cause.md).
- **The public defaults are starting values.** Section 16, decision 2, approves the rate
  limits, token ages, proof-of-work cost and daily cap as defaults to revisit once the
  first public instrument has run. No instrument has.


## Planned

These have a plan, and no plan has started.

- **Rate limits that hold across replicas.** Today each `mondo-public` process counts
  alone, so two replicas give a client twice the allowance.
  [The plan](plans/15-share-the-public-rate-limiter-s-usage-between-replicas.md) has
  replicas exchange their usage through an interface with one PostgreSQL implementation,
  chosen by a setting and off by default.
- **A better public form.**
  [The MasterPlan](masterplans/3-improve-the-public-form-live-conditions-pages-and-translated-wording.md)
  has three children:
  - [questions that hide and reappear](plans/16-show-and-hide-conditional-questions-in-the-served-form.md)
    as earlier answers change;
  - [sections and pages](plans/17-group-questions-into-sections-and-page-through-them-in-the-served-form.md),
    which needs the first;
  - [the form's fixed wording in the owner's language](plans/18-serve-the-form-s-fixed-wording-in-the-owner-s-chosen-language.md),
    English and Japanese first.

The owner confirmed the plans' design decisions on 2026-12-19, so no milestone waits on
one. The Japanese wording ships as a checked draft; a fluent reader reviews it before any
instrument is served in Japanese, and that gate is in the MasterPlan's Progress.


## First release, not yet planned

### Decision programs

A decision program chooses the next question from a free-text answer by calling a model,
where a condition can only test a closed answer. The specification describes it in
sections 8.2 to 8.4 and tests it in acceptance scenario 6. It runs on
`mori://shinzui/shikumi`, linked in-process. The Kikan use case is
`mori://shinzui/kikan/okf/use-cases/concepts/UC-54`.

It waits on open decision 6: who supplies labelled example answers, and what result is
enough to publish a program.

What exists: a question's rule is stored with its kind, so a second kind can be added
without changing stored revisions. Two things the plan must carry:

- It must refuse a decision program on a public instrument. Whether a visitor's
  submission may ever cause a model call is the open half of decision 2.
- The served form checks a visitor's whole submission in one step. A path that a model
  decides has no such step, which is a second reason the public form stays out of it.

### Confidential and anonymous identity policies

Every instrument today is attributed: the owner reads who answered what. The specification
defines two more policies in section 9. A confidential instrument records who has
submitted and keeps that apart from what they answered. An anonymous one keeps no link at
all. Section 17.3 describes the storage. The Kikan use cases that need the confidential
policy are `mori://shinzui/kikan/okf/use-cases/concepts/UC-52`, a team retrospective, and
`mori://shinzui/kikan/okf/use-cases/concepts/UC-55`, an agent that reads it.

It waits on open decision 1: how answers are stored with no readable link to the
respondent on a log that keeps order and time, what an operator can learn, and what a
confidential response may publish into Kikan. The specification forbids building a
confidential instrument before this is settled.

What exists: the identity-policy type carries all three values, and creating an instrument
with a policy other than attributed is refused. The minimum group size and small-cell
suppression of section 9 are built for results. A public instrument is attributed by rule,
so this work does not touch the public endpoint.

### The Kikan binding

Mondo's core has no Kikan dependency. Section 14 lists the ports it leaves open and the
binding that fills them in a Kikan deployment: authentication by `mori://shinzui/shomei`,
audiences from `mori://shinzui/meibo`, authorization by `mori://shinzui/en`, delivery of
invitations and reminders by `mori://shinzui/kizashi`, and facts that
`mori://shinzui/jinmyaku` and others consume. Acceptance scenarios 10 and 11 test it. The
use cases are `mori://shinzui/kikan/okf/use-cases/concepts/UC-51` to
`mori://shinzui/kikan/okf/use-cases/concepts/UC-55`.

It waits on Kikan more than on Mondo:

- Open decision 12: Kikan confirms Mondo's layer and accepts the ownership boundary in
  section 2.
- Open decision 4: the canonical reference to an instrument, a revision and a response.
- Open decision 3: how an erasure request travels from Kikan to a service that stores
  references. Kikan's request is
  `mori://shinzui/kikan/okf/improvement-requests/concepts/IR-21`.
- Open decision 13: the first real instrument chooses the first slice. A team
  questionnaire needs the binding from the start; a public form needs none.

What exists: the caller-identity port, the authorization port and the standalone
implementations of both. `just ports-boundary-check` checks the packages' declared and
resolved dependencies, so a Kikan dependency cannot enter the core unnoticed.


## Smaller work, not yet planned

None of these waits on a decision. Each is small enough for one plan.

- **Delivery of facts to a Kafka topic.** Facts leave Mondo today as signed webhooks. Both
  finished MasterPlans deferred the topic.
- **Continuous integration.** `just check` is the gate and runs on a contributor's machine.
  Nothing runs it on a push.
- **A typed Haskell client for the public routes.** `mondo-client` covers the
  authenticated API only.
- **An export of responses to a spreadsheet format.** Owners read responses as JSON.
- **The drop memory shared between replicas.** `mondo-public` remembers a discarded
  submission so that a retry is answered the same way. That memory is per process. The
  rate-limiter plan above shares the limiter's usage and deliberately leaves this out.
- **A second implementation of the usage exchange**, on Redis or Valkey, for a deployment
  that has one. The rate-limiter plan builds the interface it would implement.
- **More languages for the form's fixed wording.** The form wording plan ships English
  and Japanese. Each further language is one record of sentences and one review by a
  fluent reader.


## Later or separate

Section 1.2 of the specification names these as later or separate work. None has a design.

- A visual builder for instruments.
- File uploads as an answer domain.
- Payments.
- Signatures.
- Scoring and quizzes.
- Translation of instruments: an owner's prompts, options and consent text in more than
  one language. This is not the translation of the form's fixed wording, which is planned
  above.
- Scheduling of recurring instruments.

The public form MasterPlan above also leaves out restyling the page, saving a visitor's
answers between pages, and resizing an owner's frame as the form changes height.


## Decisions still open

From section 16 of the specification. The numbers are the specification's.

| # | Decision | What waits on it |
|---|---|---|
| 1 | How confidential answers are stored, what an operator can learn, and what may be published into Kikan | The confidential and anonymous policies |
| 2 | Whether a visitor's submission may ever cause a model call; the public defaults, to revisit after the first public instrument | Decision programs on public instruments; tuning |
| 3 | The binding that carries an erasure request from Kikan | The Kikan binding |
| 4 | The canonical reference to an instrument, a revision and a response | The Kikan binding |
| 6 | Who supplies labelled example answers, and what result is enough to publish | Decision programs |
| 10 | Whether a submitted response can be amended before the deadline | Nothing yet; a response is final today |
| 11 | Whether Mondo is published openly, and under what license | Publication |
| 12 | Mondo's layer in Kikan, and Kikan's acceptance of the boundary in section 2 | The Kikan binding |
| 13 | The first slice, chosen by the first real instrument | The order of everything above |


## Not on the roadmap

These were considered and left out on purpose. They are listed so that nobody plans them
by mistake.

- Analysis of responses. It is a program that reads responses through the results query,
  and not part of Mondo.
- Third-party challenge services on the public form. The owner chose the built-in check on
  2026-12-16.
- Confirmation messages and double opt-in. Mondo delivers nothing; the consumer of a
  submission fact that writes to a visitor's address owns that step.
- Recognizing two visitor submissions as the same person, and partial saves, resuming or
  withdrawal for a visitor. A visitor cannot be identified again.
- TLS termination, a content delivery network and protection against a network-level
  flood. The operator's reverse proxy owns those.
