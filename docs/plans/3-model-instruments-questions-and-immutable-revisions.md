---
id: 3
slug: model-instruments-questions-and-immutable-revisions
title: "Model instruments, questions, and immutable revisions"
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

# Model instruments, questions, and immutable revisions

This ExecPlan is a living document. The sections Progress, Surprises & Discoveries,
Decision Log, and Outcomes & Retrospective must be kept up to date as work proceeds.
If durable project context changes, update or create ADRs in docs/adr/ in the same change.
Record friction met while implementing in the friction-log bundle as it occurs (see FRICTION.md).


## Purpose / Big Picture

After this plan an author can build a real instrument. They save a draft with typed
questions, each with one of eight answer domains, and with conditions that skip a question
depending on earlier answers. A person with authority publishes the draft as revision 1.
The author edits the draft again and publishes revision 2, and revision 1 still reads back
exactly as it was published. The owner sets a retention period, opens the instrument with a
deadline, and later closes it. An agent may draft and may not publish. A webhook the operator
configures receives one fact when a revision is published, when the instrument is opened, and
when it is closed.

No one can answer yet. This plan produces the definition that invitations point at and that
responses are validated against.


## Progress

- [ ] M1: `Mondo.Instrument.Definition` exists with its validation, and one representative
      definition round-trips through the generated domain harness as a command and event
      field.
- [ ] M2: A draft is saved and read, a revision is published and read, and a published
      revision never changes.
- [ ] M3: Settings, the identity policy, opening, closing, and the deadline work, and
      `mondo.instrument_state` is written in each command's transaction.
- [ ] M4: The fact contract, the outbox publisher, and the webhook sink deliver three facts
      to a test receiver, each once.
- [ ] M5: The routes, the OpenAPI document, the typed client, and the `authoring` Hurl suite
      are complete.


## Surprises & Discoveries

(None yet.)


## Decision Log

- Decision: A draft edit replaces the whole draft and is an event on the instrument's stream.
  Rationale: Every write then goes through one command cycle and one receipt seam, and the
  record shows whether a person or an agent wrote each draft. The cost is one event of up to
  the request size limit for each save. Revisit if a client saves on every keystroke.
  Date: 2026-12-16

- Decision: The publish command carries the definition and the revision number. The
  aggregate accepts it only when the number is the next one and the draft has not changed
  since the handler read it.
  Rationale: In the Keiro DSL an event declared as `fields(Command)` is an exact copy of its
  command, and that is the form with no hand-written output. The published event must hold
  the definition, because the event is the durable record of a revision.
  Date: 2026-12-16

- Decision: A question identifier that appeared in an earlier revision must keep an equal
  answer domain. Labels and the prompt may change; the kind, the option identifiers, and the
  bounds may not.
  Rationale: `docs/initial-spec.md` section 3 says the identifier names one meaning and one
  answer domain so that counts stay comparable, and that changing the domain makes a new
  question.
  Date: 2026-12-16

- Decision: A condition is a boolean expression over earlier questions with closed domains.
  A test on a question that has no answer is false.
  Rationale: The specification's section 8.1 requires evaluation without a model and the same
  path for the same answers. A two-valued rule is the simplest that is deterministic.
  Date: 2026-12-16

- Decision (provisional): Settings and the identity policy are fixed once the instrument has
  been opened. Opening requires a retention period. A closed instrument is not reopened. The
  instrument's deadline is the default for invitations issued afterwards and closes nothing
  by itself.
  Rationale: Respondents are told the policy, whether answering is voluntary, and how long
  answers are kept before they start. The specification's open decision 9 leaves reopening
  unsettled; closing expires outstanding work, which cannot be undone.
  Date: 2026-12-16

- Decision: Facts are delivered to one webhook. Each delivery is signed and carries a stable
  event identifier.
  Rationale: Keiro's outbox ships a Kafka sink only. The specification's section 12 allows a
  webhook or a topic alone, and a webhook needs no broker.
  Date: 2026-12-16


## Outcomes & Retrospective

(To be filled during and after implementation.)


## Context and Orientation

The repository root is the working directory for every command. This plan is the third child
of
[`docs/masterplans/1-bootstrap-mondo-the-invited-spine-on-the-keiro-runtime.md`](../masterplans/1-bootstrap-mondo-the-invited-spine-on-the-keiro-runtime.md)
and starts only when
[`docs/plans/2-stand-up-the-runtime-walking-skeleton-with-one-instrument-command-end-to-end.md`](2-stand-up-the-runtime-walking-skeleton-with-one-instrument-command-end-to-end.md)
is complete.

What exists when this plan starts: six packages (`mondo-core`, `mondo-api`, `mondo-server`,
`mondo-workers`, `mondo-migrations`, `mondo-client`); the executables `mondo-migrate`,
`mondo-server`, and `mondo-worker`; the domain workspace `domain/mondo.keiro-workspace` with
the members `shared.keiro`, `instrument.keiro`, and `read-side.keiro` under `domain/mondo/`;
the `Instrument` aggregate with one command, `CreateInstrument`, and states `Missing` and
`Draft`; the tables `mondo.instruments` and `mondo.command_receipts`; and these modules, which
this plan uses and does not redefine:

- `Mondo.Subject` (`Subject`, `SubjectKind`, `Caller`) and `Mondo.Authorization`
  (`Permission`, `authorize`) in `mondo-core`;
- `Mondo.Receipt` in `mondo-core` and `Mondo.Server.Seam` in `mondo-server`, the one way a
  handler runs a command under an `Idempotency-Key`;
- `Mondo.Api.Problem` and `Mondo.Api.Auth` in `mondo-api`;
- `Mondo.Workers.Registry` in `mondo-workers`;
- `scripts/http-conformance`, which runs the Hurl suites in `hurl-workbench.dhall` against a
  real server and worker.

The service contract is [`docs/initial-spec.md`](../initial-spec.md). Sections 3, 4, 5, 8.1,
9, 11, and 12 govern this plan. Terms:

- An **instrument** is a set of typed questions with an owner, one identity policy, and a
  state: draft, open, or closed.
- A **revision** is one published state of an instrument: its questions, their answer
  domains, its conditions, and its consent text. Revisions are numbered from 1 and never
  change. The newest is the current one.
- A **question** has an identifier that is stable across revisions, a prompt, an answer
  domain, and a flag that says whether an answer is required.
- An **answer domain** says what an answer may be. Six are *closed* and can be counted: yes
  or no, single choice, multiple choice with bounds on how many options, a scale with
  labelled ends, a number within bounds, and a date within bounds. Two are *open*: text
  within a length, and formatted text that must be an email address, a URL, or a telephone
  number.
- A **condition** decides from earlier closed answers whether a question is asked.
- The **identity policy** is attributed, confidential, or anonymous. Only attributed can be
  created in this initiative.
- A **fact** is a message Mondo publishes about something that happened. It carries
  references and never an answer.
- The **outbox** is a table that a fact is written to in the same transaction as the change
  that caused it. A worker delivers from it with retries.
- An **inline projection** writes a table in the transaction that appends the event. A
  **precondition** is a check that runs inside that transaction and can cancel it.

Runtime facts, checked against the Keiro source in `mori://shinzui/keiro` on 2026-12-16.
Confirm each against the pinned release.

- In the Keiro DSL an event is either `event E = fields(C)`, an exact copy of command `C`, or
  an explicit field block, which needs a hand-written output constructor. The guide is
  `docs/user/keiro-dsl-aggregates.md` in `mori://shinzui/keiro`; no document URI is registered
  for it yet.
- Types that the DSL does not define structurally are declared as mapped or nominal types
  with a Haskell binding. The guide is `docs/user/keiro-dsl-types-and-mappings.md` in the
  same project, and the standards are
  `mori://shinzui/keiro-runtime-patterns/docs/keiro-nominal-bindings` and
  `mori://shinzui/keiro-runtime-patterns/docs/keiro-mapped-consumer-surfaces`.
- `Keiro.Projection.runDomainCommandWithCatalogProjectionsGuarded` runs a command, its inline
  projections, and a precondition in one transaction.
- `Keiro.Outbox.enqueueIntegrationEventTx :: OutboxId -> IntegrationEvent -> Tx.Transaction ()`
  writes one fact inside a transaction. `Keiro.Outbox.publishClaimedOutbox` delivers claimed
  rows through a sink the caller supplies. Keiro bundles a sink for Kafka only.

Standards to read, resolved with `mori path <uri>`:
`mori://shinzui/keiro-runtime-patterns/docs/architecture-domain-design`,
`.../docs/keiro-aggregate-expressions`, `.../docs/keiki-collections-and-opaque-guards`,
`.../docs/keiki-json-event-codecs`, `.../docs/keiki-event-schema-evolution`,
`.../docs/kiroku-transactions-and-projections`, `.../docs/messaging-outbox`,
`.../docs/messaging-integration-events`, and `.../docs/architecture-vertical-slice-modules`.
For the API: `mori://shinzui/haskell-jitsurei/docs/api-servant-routes` and
`docs/api-rfc9457-problem-details`.

ADRs in `docs/adr/` when this plan starts cover the cohort pin, the ports boundary, caller
identity and standalone tokens, authorization by ownership, request receipts, and the
instrument stream. Read them; their file names are those the earlier plans wrote. No ADR yet
covers revisions or facts. This plan writes both.

User-level rules that apply: use `mori` to locate dependency sources, never search `/` or
`/nix/store`, write cross-repository references as `mori://` URIs, use Conventional Commits,
and commit on the current branch.


## Plan of Work

**Milestone 1: the definition, proven early.** Add `mondo-core/src/Mondo/Instrument/Definition.hs`.
It defines `Definition` (an ordered list of questions and the consent text), `Question`
(identifier, prompt, domain, required flag, and an optional branch rule), `AnswerDomain` with
the eight cases, `Option` (a stable key and a label), and `BranchRule`, which is a tagged
union with one case today, a condition. The tag exists so that a decision program can be
added as a second case without changing stored revisions. `Condition` has the forms all,
any, not, and a test on one earlier question: equals a value, includes an option, at least,
at most, and answered. Write the JSON encoding by hand with an explicit `kind` field on every
union, and pin it with golden files under `mondo-core/test/golden/definition/`.

Add `validateDefinition :: Limits -> IdentityPolicy -> Definition -> Either (NonEmpty DefinitionProblem) ValidDefinition`.
A problem names the question it concerns and has a stable code. The rules: at least one
question; unique question identifiers; non-empty prompts and consent text; unique option
keys; bounds in order; multiple-choice bounds within the number of options; a condition
refers only to questions earlier in the list whose domains are closed, with a test that fits
the domain; the configured limits on questions and options; and no formatted-text question
under the anonymous policy. `ValidDefinition` is a newtype with no public constructor.

Then prove the uncertain part before building on it. In `domain/mondo/shared.keiro` declare
`QuestionId` with prefix `question` and the definition as a type bound to the Haskell module.
Add a throwaway command to `instrument.keiro` that carries a definition, scaffold, and run
the domain harness with a definition that uses all eight domains and a nested condition. If
the DSL cannot bind the type as declared, record the finding in Surprises & Discoveries and
bind the definition as a nominal type over its JSON encoding, which keeps the Haskell type and
the golden files as the contract. Remove the throwaway command.

**Milestone 2: drafts and revisions.** Extend the `Instrument` aggregate in
`domain/mondo/instrument.keiro`. Add registers for the draft sequence and the current
revision number. Add the command `ReplaceDraft` (instrument, drafter, drafter kind,
definition, time) with the event `DraftReplaced`, accepted in the states `Draft` and `Open`.
Add `PublishRevision` (instrument, publisher, revision number, draft sequence, definition,
time) with the event `RevisionPublished`. It is rejected with `revision_conflict` when the
number is not the current number plus one, and with `draft_changed` when the sequence is not
the aggregate's.

Add a migration for `mondo.instrument_drafts` (instrument, definition as `jsonb`, sequence,
drafter, drafter kind, updated at) and `mondo.revisions` (instrument, number, definition as
`jsonb`, published by, published at, primary key on instrument and number). Both are written
by inline projections. Grant the application role no `UPDATE` on `mondo.revisions`; a
revision is immutable in the table as well as in the stream.

In `mondo-server` the draft handler mints an identifier for each question that arrives
without one, runs `ReplaceDraft` through the seam, and answers with the stored draft and the
list of problems that would block publication. A draft with problems is still saved. The
publish handler reads the draft and its sequence, validates it, checks question identity
against every earlier revision of the instrument, and runs `PublishRevision`. On
`revision_conflict` or `draft_changed` it reads again and retries once. Publishing requires
the `Publish` permission, which `Mondo.Authorization` refuses to an agent.

**Milestone 3: lifecycle and settings.** Add the state `Open` and `Closed`, and the commands
`ChangeSettings` (voluntary, minimum group size, retention period in days),
`ChangeIdentityPolicy`, `OpenInstrument` (with an optional deadline), `SetDeadline`, and
`CloseInstrument`, each with its event. Rejections: `no_published_revision` and
`retention_period_required` on opening; `settings_fixed` and `identity_policy_fixed` once
opened; `identity_policy_not_supported` for a policy other than attributed;
`instrument_closed` for any change to a closed instrument. Opening an open instrument and
closing a closed one are no-ops.

Add a migration for `mondo.instrument_state`: instrument, owner, state, current revision,
identity policy, default deadline, voluntary, minimum group size, retention days, updated at.
An inline projection writes it in the transaction of every instrument command. Later plans
read this row inside their own transactions, with a shared row lock, to refuse an invitation
or an answer for an instrument that is not open. Keep the row narrow; the draft lives in its
own table so that saving a draft never waits on those locks.

Extend the subscription read model `mondo.instruments` with the state and the current
revision number.

**Milestone 4: facts.** Add the member `domain/mondo/contract.keiro` and register it. It
declares the contract `mondo.v1` with schema version 1 and the events `revision.published`,
`instrument.opened`, and `instrument.closed`. Every event carries a stable event identifier,
the time, the instrument identifier, the revision number where one applies, and the actor's
subject reference. It carries nothing else.

Add `mondo-core/src/Mondo/Integration/Producer.hs`: a function from a recorded domain event
to at most one fact, and the transaction step that enqueues it with an outbox identifier
derived from the source event's identifier, so that a retried command enqueues nothing new.
Wire it into the command path so that the fact is written in the transaction of the command.
Read `mori://shinzui/keiro-runtime-patterns/docs/messaging-outbox` first and follow the wiring
it prescribes.

In `mondo-workers` add `Mondo.Integration.Webhook`, a sink for `publishClaimedOutbox`, and
`Mondo.Integration.Worker`, registered in `Mondo.Workers.Registry`. The sink posts one fact
per request as JSON, with the event identifier in a `Mondo-Event-Id` header and an HMAC-SHA256
of the body, keyed by a configured secret, in a `Mondo-Signature` header. A 2xx answer
completes the row. Anything else, or a timeout, leaves it to be retried with the outbox's
backoff. Add the settings: webhook URL, signing secret as a mounted secret, and request
timeout. With no URL configured the worker leaves the outbox untouched and logs that once at
startup.

**Milestone 5: the HTTP slice.** Add the routes to `Mondo.Instrument.Api` and their handlers:

- `PUT /instruments/{id}/draft` and `GET /instruments/{id}/draft`
- `POST /instruments/{id}/revisions`, `GET /instruments/{id}/revisions`, and
  `GET /instruments/{id}/revisions/{number}`
- `PUT /instruments/{id}/settings` and `PUT /instruments/{id}/identity-policy`
- `POST /instruments/{id}/open`, `PUT /instruments/{id}/deadline`, and
  `POST /instruments/{id}/close`

Drafting needs the `Draft` permission, publishing `Publish`, and opening, closing, and the
deadline `Ask`. Every route answers `404 instrument_not_found` to a caller with no permission
on the instrument. Regenerate `docs/openapi.json`, extend `mondo-client`, and add
`tests/api/authoring.hurl` as the suite `authoring`. Write the ADRs named under Validation.


## Concrete Steps

After each change to a `.keiro` file:

```bash
nix develop -c just keiro-check
nix develop -c just keiro-scaffold
nix develop -c cabal test mondo-core:mondo-core-domain
nix develop -c just keiro-conformance
```

Paste the Cabal fragment into `mondo-core/mondo-core.cabal` after each scaffold. For the
whole plan:

```bash
nix develop -c cabal test mondo-core
nix develop -c cabal test mondo-migrations:mondo-migrations-test
nix develop -c cabal test mondo-server:mondo-server-test
nix develop -c cabal test mondo-workers:mondo-workers-test
nix develop -c just openapi
nix develop -c ./scripts/http-conformance
nix develop -c just check
```

A draft request has this shape. Field names are this plan's to settle; the OpenAPI document
is the record.

```json
{
  "consentText": "Your answers are kept for 90 days and read by the team lead.",
  "questions": [
    { "prompt": "How likely are you to recommend us?", "required": true,
      "domain": { "kind": "scale", "low": 0, "high": 10, "lowLabel": "Not at all", "highLabel": "Certainly" } },
    { "prompt": "What should we fix first?", "required": false,
      "domain": { "kind": "text", "maxLength": 2000 },
      "rule": { "kind": "condition",
                "when": { "kind": "atMost", "question": "<id of the first question>", "value": 8 } } }
  ]
}
```

A delivered fact:

```json
{ "eventId": "...", "type": "revision.published", "schemaVersion": 1,
  "occurredAt": "2026-12-20T10:00:00Z",
  "instrumentId": "instrument_01...", "revision": 1, "actor": "user:ada" }
```

Commit after each milestone with a Conventional Commit message and these trailers:

```text
MasterPlan: docs/masterplans/1-bootstrap-mondo-the-invited-spine-on-the-keiro-runtime.md
ExecPlan: docs/plans/3-model-instruments-questions-and-immutable-revisions.md
Intention: intention_01m9yp1pqterkam6e98prekvdy
```


## Validation and Acceptance

The plan is accepted when `nix develop -c just check` and `nix develop -c ./scripts/http-conformance`
exit zero and the `authoring` suite shows:

- A draft with a yes or no, a single-choice, a one-to-five scale, and a text question is
  saved and published as revision 1. Changing the wording of one question and publishing
  again makes revision 2. `GET .../revisions/1` still returns the first wording.
- Publishing a draft whose second question has a condition on a later question answers 422
  with a problem that names that question.
- Changing a published question from a scale to a number, under the same identifier, is
  refused at publication with `question_domain_changed`.
- A caller whose token marks it as an agent saves a draft and gets `403` with the code
  `publish_requires_person` when it publishes.
- Opening without a retention period answers 422 `retention_period_required`. After opening,
  a change of settings answers 409 `settings_fixed`, and a change of identity policy answers
  409 `identity_policy_fixed`.
- Publishing while the instrument is open makes the new revision current.
- Closing twice answers the same result and delivers one fact.

And these, outside the suite:

- A property test in `mondo-core` generates definitions, encodes and decodes each, and gets
  the same value back. Golden files pin the encoding of each answer domain and each condition
  form.
- A workers test starts a local HTTP receiver, publishes a revision, opens, and closes, and
  the receiver gets exactly three requests with valid signatures. Making the receiver answer
  500 once leads to one retry and no duplicate event identifier.
- A server test sends one publish request twice with one key. One revision and one outbox row
  exist afterwards.
- A database test confirms that the application role cannot update `mondo.revisions`.

Write two ADRs: revision immutability and question identity, and the fact contract with
webhook delivery.


## Idempotence and Recovery

Scaffolding is repeatable and byte-stable. Migrations are forward-only: change an applied,
uncommitted migration by dropping the development database and running `just create-database`.
Never edit a committed migration; add one. The definition encoding is a stored format once a
revision is published in any environment that matters: after that, change it only by adding
optional fields or a new `kind`, and add a golden file for the old form. Webhook delivery is
at least once; the event identifier is what a receiver uses to discard a repeat.


## Interfaces and Dependencies

Prerequisite: `docs/plans/2-stand-up-the-runtime-walking-skeleton-with-one-instrument-command-end-to-end.md` is Complete. New libraries, inside the pinned cohort:
`http-client` and `http-client-tls` for the webhook sink, and `crypton` for the signature.

What later plans depend on:

- `Mondo.Instrument.Definition`: `Definition`, `Question`, `QuestionId`, `AnswerDomain`,
  `Option`, `BranchRule`, `Condition`, `ValidDefinition`, `validateDefinition`, and
  `isClosedDomain :: AnswerDomain -> Bool`.
- `mondo.revisions`, read by instrument and number, immutable.
- `mondo.instrument_state`, written in each instrument command's transaction, with the
  columns listed in Milestone 3. `docs/plans/4-issue-invitations-and-links-to-a-fixed-audience.md` reads its state, current revision, and
  default deadline. The fifth reads its state. The sixth reads the minimum group size and
  the voluntary flag. The seventh reads the retention period.
- The contract `mondo.v1` in `domain/mondo/contract.keiro` and `Mondo.Integration.Producer`.
  A later plan adds a fact by adding an event to the contract and a case to the producer.
- `Mondo.Integration.Worker` and the webhook settings.
- The `Instrument` events `RevisionPublished`, `InstrumentOpened`, and `InstrumentClosed`,
  which later workers subscribe to.
