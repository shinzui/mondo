---
title: "Mondo (問答) — Initial Specification"
type: service-spec
status: standalone attributed invited service implemented, Kikan boundary proposed
canonical: mori://shinzui/mondo/docs/initial-spec
---

# Mondo (問答) — Initial Specification

## 1. Purpose and status

Mondo asks typed questions of many respondents and keeps what they answer. It answers **what
did we ask, whom did we ask, and what did each of them say**. One service holds a readiness
check put to a team, a retrospective, the form behind a landing page, and a customer survey
whose later questions depend on earlier answers. The name 問答 means question and answer.

This document was drafted on 2026-12-16. The
[invited MasterPlan](masterplans/1-bootstrap-mondo-the-invited-spine-on-the-keiro-runtime.md)
implements standalone attributed instruments and immutable revisions, invitations
to subjects and link holders, saved and submitted responses along condition paths,
authorized results and progress, signed webhook facts, and removal by retention,
withdrawal and operator erasure. The [OpenAPI document](openapi.json) defines the
implemented HTTP contract. Public intake, confidential and anonymous policies,
model-driven paths and the Kikan binding remain planned.

The following decisions apply as of 2026-12-16.
`mori://shinzui/kikan/okf/research/concepts/RES-8` records the first two.

- Mondo is an independent project. Its core has no Kikan dependency, and it joins the Kikan
  platform (`mori://shinzui/kikan`) through a binding (section 14).
- A decision that chooses the next question runs on `mori://shinzui/shikumi`, linked
  in-process (section 8).
- Mondo is built on the Keiro runtime, `mori://shinzui/keiro` on `mori://shinzui/kiroku`
  (section 17).
- The [invited service](adr/mondo-bounded-context.md) has three aggregates.
  Instrument owns the definition, Invitation owns eligibility and Response owns
  participation. Progress totals overlap (section 11). Removal is a resumable
  procedure that preserves single use of a surviving invitation (section 17.2).

Other behavior remains proposed. Kikan has not accepted the boundary in section 2, and
section 16 lists the decisions that are still open.

### 1.1 Why a separate service

RES-8 read twelve Kikan projects on 2026-12-16 and found that none owns a set of typed
questions asked of many respondents, or the answers they give:

- A `mori://shinzui/rei` reflection is one person's text, with no respondent and no answer
  domain.
- `mori://shinzui/danwa` can mark a message as a question and as answered. The answers are
  messages that every participant sees.
- `mori://shinzui/kizashi` delivers a request for attention and holds neither questions nor
  answers.
- A `mori://shinzui/shikigami` approval parks one run for one decision.
- `mori://shinzui/kanmon` verifies a foreign provider's payload. A form the organization
  designs is not foreign, and a visitor's submission carries no provider signature.
- `mori://shinzui/jinmyaku` records the outside person and the fact of a touchpoint, and keeps
  raw content out.

If each of them grew its own forms, each would hold its own responses and its own rule for
confidentiality and erasure, and one instrument could not reach members and customers alike.

### 1.2 The first release

The intended first release covers:

- instruments made of typed questions, with immutable revisions;
- invitations to named respondents and to holders of a link, with a deadline;
- responses that are saved in part and submitted once;
- conditions over closed answers, and decision programs over free text;
- three identity policies;
- a public endpoint for instruments marked public, with which the owner can discard
  visitor responses that got through;
- facts published without answers, and results read through an authorized query;
- a core that builds and runs with no Kikan service, and a Kikan binding.

Later or separate work: a visual builder, file uploads, payments, signatures, scoring and
quizzes, translation of instruments, scheduling of recurring instruments, and analysis of
responses. Analysis is a program that reads responses through section 11. It is not part of
Mondo.

## 2. Ownership and exclusions

| Concern | Authority |
|---|---|
| Instruments and their revisions; questions and answer domains; conditions; decision programs pinned to a revision | Mondo |
| Invitations, links, deadlines, and who has been asked | Mondo |
| Responses, partial and submitted; the path asked; the evidence behind each model decision | Mondo |
| The identity policy of an instrument and its enforcement on every read and every published fact | Mondo |
| The consent text shown and the retention period | Mondo |
| The public endpoint and its limits | Mondo |

In a Kikan deployment these stay with their owners:

| Concern | Authority |
|---|---|
| Authentication of people and agents | `mori://shinzui/shomei` |
| Principals, and the teams an audience is resolved from | `mori://shinzui/meibo` |
| Authorization decisions and the relationship schema | `mori://shinzui/en`, `mori://shinzui/kikan-en` |
| Delivery of invitations, reminders, and escalation | `mori://shinzui/kizashi` |
| A conversation in which answers are collected or results discussed | `mori://shinzui/danwa` |
| Decision types and how an answer is derived from evidence | `mori://shinzui/shikumi` |
| Runs that analyze responses | `mori://shinzui/shikigami` |
| The outside person and the touchpoint | `mori://shinzui/jinmyaku` |
| Retrospective results as reflections and intentions | `mori://shinzui/rei` |
| Appraisal of reported evidence | `mori://shinzui/keiei` |
| Counts of views, starts, and submissions | `mori://shinzui/kansoku` |
| Activity history | `mori://shinzui/kawa` |
| Composition and member surfaces, including a builder | `mori://shinzui/madoguchi`, `mori://shinzui/hiroba` |
| The public endpoint's domain and network isolation | `mori://shinzui/nagare` |

A response says what a respondent answered. It does not say the answer is true, and it is not
a decision, an approval, or a measurement. Mondo delivers no notifications and keeps no copy of
a directory. It is not a page builder and hosts no site.

The interface comes before the builder. Agents author instruments and answer them, so Mondo is
an API first. A web form is one way to answer. A conversation with an agent is another.

## 3. Domain model

We use **instrument** in the sense of a data collection instrument. It defines the
questions to ask and the kinds of answers to accept. A landing page form asking for an email address and a survey with
conditional follow-ups use the same model. “Questionnaire” describes one use, and “form”
often describes how someone sees the questions. **Instrument** is the domain name across
all these uses, independent of how the questions reach the respondent.

An instrument has an owner, one identity policy and a state of `draft`, `open` or `closed`.
An open instrument accepts responses. A closed one accepts none.

A **revision** is one published state of an instrument: its questions, their answer domains,
its conditions, its decision programs with the model and settings pinned to them, and its
consent text. Revisions are numbered and never change. One revision is current.

A **question** has an identifier that is stable across revisions, a prompt, an answer domain,
and a flag that says whether an answer is required. The identifier names one meaning and one
answer domain, so that counts stay comparable across revisions. Changing either the meaning or the domain
requires a new question identifier.

An **invitation** asks one respondent to answer one instrument, usually by a deadline. It is
tied to the revision that was current when it was issued.

A **respondent** is whoever answers. There are three kinds:

| Kind | Who | How Mondo knows them |
|---|---|---|
| Subject | A signed-in person or agent | An opaque reference supplied by the authentication port, with a flag that separates agents from people |
| Link holder | A known person who does not sign in | The invitation link they hold |
| Visitor | Anyone, on a public instrument | Not at all |

A **response** is one respondent's answers to one revision. Its state is `in_progress`,
`submitted`, `expired`, or `withdrawn`. It records how it was collected: a form, the API, or a
conversation.

A **path** is the ordered list of questions the respondent was actually asked, with the reason
each branch was taken.

An **identity policy** is `attributed`, `confidential`, or `anonymous` (section 9).

The invited service has three aggregates. Each aggregate owns the decisions that must
agree for one identity. Instrument owns the definition and publication lifecycle.
Invitation owns eligibility for a particular revision. Response owns participation
and the answers. The [bounded-context decision](adr/mondo-bounded-context.md) explains
the boundaries. Aggregate identities are opaque. A revision is located by instrument
and revision number. Progress and paths have no independent identity.

A revision may group consecutive questions into sections with optional headings.
Sections preserve question order and do not affect paths, answer validation or results.

## 4. Questions and answer domains

A closed domain can be counted. An open domain cannot.

| Domain | Kind | An answer is |
|---|---|---|
| Yes or no | Closed | One of two values |
| Single choice | Closed | One of the authored options |
| Multiple choice | Closed | A set of the authored options, with authored bounds on its size |
| Scale | Closed | One level of an ordered scale with labelled ends |
| Number | Closed | A number within authored bounds |
| Date | Closed | A date within authored bounds |
| Text | Open | Short or long text within an authored length |
| Formatted text | Open | Text that matches a declared format: an email address, a URL, or a telephone number |

- Every answer is checked against its domain when it is saved and again at submission. A
  refusal names the question.
- A required question blocks submission. It does not block saving.
- A question that the path skipped has no answer, and that is different from an optional
  question left blank. Results distinguish the two.
- An instrument under the anonymous policy cannot contain a formatted-text question, because
  such an answer names the respondent.

## 5. Revisions

- A draft is edited freely. Publishing it makes the next revision.
- Drafting and publishing are separate permissions. A draft written by an agent stays a draft
  until a person with authority publishes it.
- A response belongs to one revision for its whole life and reads back with that revision's
  wording and answer domains.
- Publishing a revision while the instrument is open leaves responses in progress on their own
  revision. New invitations and new visits use the current one.
- A revision that carries a decision program cannot be published without a stored evaluation
  (section 8.3).

## 6. Invitations and respondents

- The caller supplies the audience as a list of subjects. The list is fixed when the
  invitations are issued. Someone who joins a team afterwards is not added silently.
- Only an invited respondent can open an instrument that is not public.
- A known respondent has at most one invitation to an instrument. A subject reference
  or a supplied recipient reference identifies the respondent for this rule. Without
  either, Mondo cannot recognize the same person across separately issued links.
- An invitation link is unguessable, expires, and can be revoked. It opens that invitation's
  response and nothing else. An unknown, an expired, and a revoked link all get the same
  answer. Mondo stores a digest of the link and not the link.
- Issuing the invitation means the respondent was asked. Opening a response marks the start
  of participation, even if no answer has been saved. Viewing the invitation or consent
  text does not count. Only a response can be submitted or withdrawn. On the attributed
  path a reader sees invitation status and participation together under the identity policy.
- Decline, revocation and expiry end outstanding eligibility. A submission that commits
  first stands. Revoking a link can still prevent future access through that credential.
  Removing the response never entitles the invitation holder to start again.
- A repeat issuance for a subject whose invitation ended returns that invitation.
  A bulk request can be retried with the same key to finish after an interruption.
  Previously accepted members remain accepted.
- An instrument can be marked voluntary. Declining it, or not answering, is then reported for
  no individual respondent. Owners can issue the initial link. Owner replacement
  is unavailable for the life of a voluntary invitation.
- Mondo does not deliver an invitation. It records the invitation, returns the link, and
  publishes a fact. The caller or the binding delivers it and sends reminders.
- The sender may select a published questionnaire from facts it already holds, such as
  membership type at cancellation. It can send a link to the service’s fixed `/link/form`
  page with the credential in the URL fragment. JavaScript removes the fragment and
  previews the pinned invitation. The visitor service has a separate endpoint.
- When the sender omits the link expiry, the effective invitation deadline or a configured
  finite default determines the expiry, subject to the maximum lifetime. Outstanding
  participation requires both the credential and any invitation deadline to be valid.
  Possession lets a link holder act for the recipient and does not verify identity.

## 7. Responses

- A response is saved in part and can be resumed on another device by the same subject or the
  same link. The served invitation shows consent before Start or Resume. It saves the
  active question against the server’s current answer path and shows the saved answers
  for review before an explicit submission.
- A response can be submitted once. Repeating submission changes nothing. The
  answers and path are then fixed. Withdrawal remains possible.
- A response that is not submitted by the deadline expires and is left out of results.
- A response from an agent names the agent as respondent and the agent's run as provenance. It
  is never counted as a person's.
- A respondent who can be identified may withdraw a response. A withdrawn response is removed
  from results and then erased (section 13).
- On a public instrument each accepted submission is one response.

## 8. Adaptive paths

A model decides only where a condition cannot.

### 8.1 Conditions

A condition shows or skips a question from earlier closed answers. It is evaluated without a
model. The same answers always produce the same path.

### 8.2 Decision programs

A decision program chooses the next question from a free-text answer. It is a typed decision
from `Shikumi.Decision` (`mori://shinzui/shikumi/okf/capabilities/concepts/CAP-39`), linked
in-process because it runs while a respondent waits.

- Its output is closed: a yes or no that asks or skips one follow-up, or a choice among the
  instrument's own question identifiers. The output type admits nothing else, so a model
  selects among the questions an author wrote and cannot write one.
- A model never writes text that a respondent reads, and never writes an answer.
- Shikumi separates the model's probability evidence from the local setting that derives an
  answer: a threshold, a cut, or a set of weights. The program, the model, and the settings are
  part of the revision. Changing a setting publishes a new revision and needs no model call.
- Every program has a time limit and an authored default path. When the program fails or
  passes its limit, the respondent continues on the default path.
- An instrument bounds the decision calls one response may cause, and the total for the
  instrument. When the total is spent, branches take the default path and the owner is told
  once.
- A visitor's submission to a public instrument causes no model call in the first release
  (section 10).

### 8.3 Evaluation before publication

Shikumi states that probability evidence is range-checked and is not guaranteed to be
calibrated. A threshold therefore means little until it has been tried on example answers for
that instrument. Publishing a revision with a decision program requires a stored evaluation
over labelled example answers. The revision records the program, the model, and the settings
that were evaluated.

The capability Mondo depends on is shipped and marked experimental. Mondo follows its released
versions and keeps decision programs optional: an instrument that uses only conditions needs no
model and no Shikumi program.

### 8.4 What a response records

For each response the path lists the questions asked, in order. For each branch a model chose
it keeps the revision of the program, the probability evidence, and the setting that derived
the answer. A later change to a setting affects later responses and leaves recorded paths as
they were.

## 9. Identity policy

| Policy | Mondo records | A reader of results sees |
|---|---|---|
| Attributed | Who answered and what they answered | Each answer with its respondent |
| Confidential | Who was invited and who submitted, and the answers with no readable link between them | Who has submitted, and answers with no respondent |
| Anonymous | The answers only | Answers and a count |

- An instrument has one policy for its whole life. The respondent reads it before the first
  question. Changing it after a response has been saved is refused.
- The text a respondent reads must say what the policy protects against. If an operator with
  access to the store can undo a confidential policy, the text says so.
- Under the confidential and anonymous policies, no published fact, no measurement, and no
  read that leaves Mondo carries a respondent's identity together with an answer.
- Under the confidential policy, the record that a respondent submitted and the record of
  what was answered cannot be joined inside the store either: not by an identifier, not by
  their order, and not by their times (section 17.3).
- An instrument has a minimum group size. A count or a breakdown for a smaller group is
  withheld from results, from a program's read, and from published facts.
- In the invited service, the minimum defaults to 1. Attributed owners can read individual
  submitted responses. A disclosed group may show its true zero counts. Withhold breakdowns
  containing small nonzero cells and any totals that could reveal them.
- An attributed link-holder submission can expose the supplied recipient reference on
  authorized individual and paged response reads. The signed-in subject is null. The
  reference is omitted from aggregates, answer history, progress, facts and respondent reads.
- Voluntary progress identifies submitters and reports everyone else in one count, subject
  to the same suppression rule.
- An instrument states whether free-text answers may be quoted to a reader of results under
  the confidential and anonymous policies. Wording can identify its author.
- A public instrument whose questions ask for contact details is attributed, because the
  answers name the person.

## 10. The public boundary

A public instrument accepts a submission from a caller with no identity. Nothing verifies such
a write, so the boundary is narrow.

- An instrument is public only when its owner marks it so. A submission is accepted for the
  current revision of a public instrument and for nothing else.
- The public endpoint is a separate origin. It receives no session cookies. It offers two
  operations, reading the form and submitting it, and no read of any response or result.
- Limits on rate, size, and number of fields apply before storage and before any other work.
  A refused submission creates no response in the store (section 17.4).
  A caller over a limit gets the same refusal whether or not the instrument exists.
- A submission carries an idempotency key. A replay is recorded once.
- A submission that fails the automation check is dropped and counted. It becomes no response
  and publishes no fact. A genuine visitor is not asked for an account.
- Mondo serves the form for embedding in a page hosted elsewhere, from origins the owner
  allows. It accepts the same submission as a plain HTML form post from a static page. Both
  are validated against the answer domains, and errors are reported per field.
- A visitor's submission causes no model call.
- The fact published for a visitor's submission names the instrument as its source and no
  person as its actor.

The domain side of this boundary is settled. Public access is one versioned settings value
on the instrument, set only by a person who owns it
([ADR-19](adr/19-store-public-access-on-the-instrument.md)). An accepted visitor submission
is one command that creates one submitted response stream with no invitation, admitted under
the instrument's lock in the append transaction
([ADR-20](adr/20-accept-a-visitor-response-as-one-command-without-an-invitation.md)). The
whole form is checked in one step, and an answer to a question the path skips is dropped
rather than refused ([ADR-21](adr/21-drop-answers-to-skipped-questions-in-one-step.md)).
After removal the visitor's key stays spent until its receipt expires
([ADR-18](adr/18-prevent-visitor-replays-after-removal.md)).

The endpoint is settled as a separate process
([ADR-22](adr/22-serve-visitors-from-a-separate-process-under-a-restricted-role.md)). It
reads the form and accepts a JSON submission. An unknown, malformed, draft, closed or
withdrawn form is one refusal on every method. A browser's origin must be one the owner
allowed. The size and field limits are checked before any lookup. Its database role may
write a new response stream with its one visitor event and read only open instruments.
Its additional writes include short-lived rate usage when exchange is enabled
([ADR-28](adr/28-confine-the-public-role-per-row-and-accept-the-residual-boundary-risks.md)).

The limits and the automation check are settled. Each process limits submissions and reads
per client, per IPv6 /48 and submissions in total, in memory and before any lookup; a
client is named by `X-Forwarded-For`, read from the right, only behind a configured proxy.
This accounting is local by default. Replicas can opt in to exchanging admitted usage
through an unlogged PostgreSQL table. The table holds temporary keyed client and network
pseudonyms and counts, with no form identifier or raw address. Equal digests link activity
within the hour. A running worker or exchanger can delete rows once they are two minutes
old. Removal depends on successful cleanup and backlog. Replicas continue to admit
in memory and can overshoot their shared targets during exchange delays or outages.
[ADR-32](adr/32-exchange-limiter-usage-between-public-replicas.md) describes the exchange.
Each form read issues a signed, single-use token, and a submission that fills the hidden
decoy field, comes sooner than the minimum fill time or lacks a required proof of work is
answered as accepted and stores nothing; a retry of its token is answered as a retry of an
acceptance would be. A token that is missing, expired or for an old revision is refused so the page can
read the form again. No third-party service is called
([ADR-23](adr/23-check-public-submissions-for-automation-without-a-third-party.md)). Each
public instrument accepts at most its daily cap of responses in a UTC day, counted in
PostgreSQL in the append transaction, and the acceptance that fills it publishes a fact
([ADR-24](adr/24-cap-a-public-instruments-daily-intake-and-announce-the-full-cap.md)). The
owner reads hourly counts of every outcome.

The endpoint serves each public form as an HTML page that loads nothing, sets no cookie
and escapes every value. The owner chooses the language of its fixed wording through
public access. Owner-written text stays as supplied, and uniform refusal pages use the
process's language. Its content security policy lets only the allowed origins frame it. The form hides skipped questions as
answers change when scripts run. The script displays sections one at a time,
skipping sections with no asked questions. Without scripts all sections appear
on one page. The page posts form-encoded answers
with the endpoint's own origin. A static page on an allowed origin may post its own form
without a token when the owner turns plain posts on; its key is `mondo_key` or its answers
within the hour. Invalid answers come back as the form, with a message beside each question
and the entered values; a static page gets the failing questions by prompt and no value. A
stale form gets the current one with a new token. A field that names no question is refused
and never echoed. An accepted form goes to the owner's success page, which no request can
choose, or to a confirmation
([ADR-25](adr/25-render-the-public-form-as-html-and-let-only-allowed-origins-frame-it.md)).

What gets through can be taken back. The owner, or an agent acting for the owner, discards
one visitor response or a previewed window of them, and the removal leaves results at once
([ADR-26](adr/26-let-the-owner-discard-visitor-responses-as-a-removal-cause.md), section
13). A discard does not reopen room under the day's cap.

## 11. Logical commands and queries

Wire shapes, routes, and storage are implementation decisions. The first implementation must
support these operations. Every command is idempotent under a caller-supplied key.

Authoring:

- create an instrument and edit its draft;
- attach a decision program to a draft and store its evaluation;
- publish a revision;
- open and close an instrument, and set its deadline;
- mark an instrument public and set the origins allowed to embed it, its daily cap, its
  success page and whether a static page may post without a token;
- discard one visitor response, or every visitor response submitted in a window, stating
  the count a preview returned.

Asking:

- issue invitations to a list of subjects;
- issue an invitation link;
- revoke an invitation or a link, and extend a deadline.

Answering:

- open a response and read the next question on its path;
- save answers;
- submit, decline, or withdraw.

Queries:

- **Definition**: an instrument and any of its revisions.
- **My invitations**: the authenticated subject's invitations, with eligibility and
  participation shown separately.
- **Progress**: how many were asked, how many of those started and how many of those
  submitted. The totals overlap. With three invitations, one unfinished
  response and one submitted response, the totals are three, two and one. On the
  attributed path count only retained, visible records. An expired response still
  counts as started. Withdrawal or removal excludes the response from started and
  submitted. A surviving invitation still counts as asked. Apply the identity, voluntary
  and minimum group rules before disclosing counts or names. Visitor submissions are a
  fourth, separate total: a visitor was not asked, so the three totals stay nested.
- **Intake**: for a public instrument, the hourly counts of reads, acceptances and every
  refusal, for at most 31 days.
- **Discard status**: the state and count of a discard of the instrument's visitor
  responses.
- **Results**: counts for each closed question and the answers to each open one, for one
  revision or across revisions, under the identity policy and the minimum group size.
- **One response**: its answers, its path, and the evidence behind each model decision.
- **Bounded read for a program**: the responses of one instrument, under the authority of
  whoever started the program and under the identity policy. It names the revision read.

A member who does not own an instrument reads only their own response.

## 12. Published facts

Mondo publishes a fact when a revision is published, an instrument is opened or closed, an
invitation is issued, revoked, or expires, a response is submitted or withdrawn, a public
instrument reaches its daily cap, and a model budget is spent.

- A fact carries references and no answer. A consumer that needs an answer reads it through
  section 11 under its own authority.
- A fact about a response names its respondent only under the attributed policy.
- A retried command publishes no second fact.
- A removal publishes no fact, except the answer-free notice of a withdrawal. A discard
  also withholds a submission fact not yet delivered for a discarded response.
- Alone, Mondo delivers facts to a webhook or a topic the operator configures. The Kikan
  binding publishes them as a first-class integration event under Kikan's contracts C2 and C11
  (`mori://shinzui/kikan/docs/cross-cutting-contracts`), with Mondo as the publisher.

## 13. Consent, retention, and erasure

- A revision carries the consent text. A response is tied to its revision, so it records the
  text the respondent saw. The invitation preview displays the pinned revision and its consent
  text before questions. Opening or resuming through that invitation requires the respondent
  to send the displayed revision in `acknowledgedRevision`.
- An instrument states a retention period. It starts at opening while a response is
  unfinished, and at submission or expiry once that transition occurs. Saving answers
  leaves the clock unchanged. A response past its retention period is removed.
- When the deployment tells Mondo that a person was erased, Mondo removes that person's
  responses. No later read or replay brings them back.
- A withdrawal hides the response immediately. A configured webhook has up to one minute
  to deliver the answer-free notice before cleanup proceeds. Operator erasure takes priority.
- Under the anonymous policy there is no link from a person to a response. The retention
  period is then the only removal, and the policy text says so.
- Responses hold personal data. Errors and logs never contain an answer.

Section 17.2 says how a response is removed from the store. The standalone operator erasure
route `POST /operator/erasures` removes the subject's invitations, responses and request
receipts and preserves instruments they owned or drafted. The removal identifier returned
by a job can be read at `GET /operator/removals/{removalId}`. An operator can also erase an
individual link holder by invitation ID. Respondents can withdraw an in-progress or submitted
response through the invitation or link response route. The operator can also erase one
visitor response by its identifier, for a visitor who asks. Erasure through a Kikan binding
remains open (section 16).

The owner of a public instrument, or an agent acting for the owner, can discard visitor
responses ([ADR-26](adr/26-let-the-owner-discard-visitor-responses-as-a-removal-cause.md)): one by
its identifier, or every visitor response submitted in a window that ends no later than
now, under `/instruments/{instrumentId}/visitor-responses`. A preview counts the window,
and the discard states that count and is refused when it changed. One request removes at
most `limits.discard-responses`. The audit records the role `owner`, `owner-agent` or
`operator` and no identity. A response from an invitation cannot be discarded, and the
operator can discard on any instrument. A discard is recorded
with the cause `discard`, leaves results at once, is hard-deleted like any removal,
publishes no fact, withholds any fact not yet delivered, and leaves the day's intake count
unchanged.

## 14. Ports and the Kikan binding

Every touchpoint with another service is a port that the core owns and validates by shape. A
binding outside the core supplies the concrete service. The core imports no Kikan binding
package, and a check over the build's dependencies enforces that. Jinmyaku set the precedent
in `mori://shinzui/jinmyaku/okf/adrs/concepts/ADR-8`.

| Port | Mondo core | Alone | Kikan binding |
|---|---|---|---|
| Authentication | An authenticated marker and an opaque subject reference | API tokens, pending section 16 | `mori://shinzui/shomei` identities and `mori://shinzui/meibo` principals |
| Audience | A list of subjects | Supplied by the caller | Teams resolved from `mori://shinzui/meibo` |
| Authorization | Ownership of an instrument | The same | Relations in `mori://shinzui/kikan-en` |
| Delivery | An invitation and its link | The caller sends the link | A `mori://shinzui/kizashi` signal, resolved on submission |
| Facts | Events that carry references | A webhook or a topic | Consumed by `mori://shinzui/kawa`; triggers in `mori://shinzui/shikigami` |
| References | A generic scheme and reference pair | Mondo's own identifiers | Kikan's C1 vocabulary |
| Erasure | A command that removes one person's responses | Called by the operator | Driven by the owner of the person |
| Surfaces | The response form and the public endpoint | The same | `mori://shinzui/madoguchi` and `mori://shinzui/hiroba` for members |

Where results go next is not a port. Carrying a retrospective into `mori://shinzui/rei`,
offering a finding to `mori://shinzui/keiei`, and recording an interaction in
`mori://shinzui/jinmyaku` are done by consumers of Mondo's facts and queries.

`mori://shinzui/shikumi` is a library. Linking it adds no dependency on a running service.

Alone, a deployment is Mondo, its database, and a model provider when an instrument uses a
decision program. It serves authors through the API, link holders and visitors through the
response form and the public endpoint, and consumers through a webhook.

## 15. Acceptance

The service is acceptable when these scenarios hold. The first nine need no Kikan service.
Kikan authors the composed scenarios as use cases `mori://shinzui/kikan/okf/use-cases/concepts/UC-51`
to `mori://shinzui/kikan/okf/use-cases/concepts/UC-55`.

1. An instrument with a yes or no, a single-choice, a one-to-five scale, and a text question
   is published as revision 1. Revising a question publishes revision 2. A response submitted
   against revision 1 reads back with revision 1's wording and answer domains.
2. A respondent answers two questions, leaves, returns on another device, and finds both
   answers. An answer outside its domain is refused with the question named. Submitting twice
   changes nothing.
3. With no other service running, a browser with no session submits a public instrument. The
   endpoint receives no cookies and offers no read. A caller over the rate limit gets the same
   refusal for an instrument that exists and one that does not. A replay is recorded once. The
   served form and a static page's own form are both validated, with an error per field.
4. A link opens only its own response. It expires. Revoking it stops new visits. An unknown
   and a revoked link get the same answer. A trial cancellation and a paid cancellation
   each open an emailed questionnaire without signing in. Preview leaves both invitations
   unstarted. The paid holder can change an answer to remove the price follow-up. Owner
   reads show one submitted response per invitation with the correct cancellation reference
   and pinned revision. Reopening or repeating delivery creates no extra response.
5. A respondent who scores 9 or 10 is not asked the follow-up for low scores. The same answers
   always produce the same path, and no model call is made.
6. A free-text answer about a billing problem leads to the authored billing follow-up, and one
   about a missing feature to the authored roadmap follow-up. When the program fails or passes
   its time limit, the survey continues on the default path. The author reads the probability
   and the setting behind each branch. Changing a setting afterwards leaves recorded paths as
   they were. A revision with a program cannot be published without an evaluation.
7. Under the confidential policy the owner sees that nine of eleven submitted and cannot read
   which answers belong to whom. Changing the policy after a response is saved is refused. A
   count for a group below the minimum size is withheld. No published fact names a respondent.
8. A response past its retention period is removed. Erasing a person removes their responses,
   and no later read or replay brings them back.
9. The core builds and its tests pass with no Kikan package among its dependencies.
10. With the Kikan binding, inviting a team of eleven and three agents records fourteen
    invitations resolved from the directory at that moment. Each respondent receives one
    signal and one reminder, and submitting resolves the signal.
11. With the Kikan binding, closing an instrument publishes one fact that names the instrument
    and its revision and contains no answer. A declared agent matched to it starts one run and
    reads that instrument's responses under its starter's authority and the identity policy.

## 16. Open decisions

1. **Confidentiality.** How answers are stored with no readable link to the respondent, on a
   log that keeps order and time (section 17.3), while Mondo still knows who has submitted
   and a respondent can still resume; what an operator can learn; and what a confidential
   response may publish into Kikan. Kikan has no rule for the last. No confidential
   instrument is built before this is settled.
2. **The public boundary.** The automation check is built in and calls no third party,
   approved on 2026-12-16 (section 10). It costs a visitor no cookie and no account, and
   stores no record tying a reader to a form. Opt-in sharing keeps short-lived, hourly
   client and network pseudonyms without form identifiers as described in section 10.
   The rate limits, exchange settings, token ages, proof of work and daily cap are
   configurable, and their defaults are provisional until the first public
   instrument runs. Whether a visitor's submission may ever cause a model call remains
   open. The answers below were built under
   `docs/masterplans/2-serve-landing-pages-public-instruments-behind-an-abuse-resistant-endpoint.md`
   and approved on 2026-12-17. The defaults are approved as starting values, to be revisited
   once the first public instrument has run:
   - Marking an instrument public needs the publish permission, which an agent never
     holds. Public access can change while the instrument is open.
   - A visitor's form is checked in one step, and an answer to a question the path skips
     is dropped (ADR-21).
   - A submission that fails a behavioral check is answered as accepted. A token problem
     is refused so the page can read the form again (ADR-23).
   - Defaults: 64 KiB for a public body; six submissions and sixty reads a minute for
     one client; twenty submissions a second for the process; a token valid from two
     seconds to two hours; 1,000 acceptances an instrument in a UTC day (ADR-23,
     ADR-24).
   - A plain post without a token is accepted only when the owner turns it on, never
     with proof of work. Without a key of its own it is recorded once for identical
     answers in one hour (ADR-25).
   - The public endpoint never shows an instrument's title.
   - Progress reports visitor submissions as a fourth, separate total.
   - Discarding needs the owner, an agent acting for the owner, or the operator. The
     provisional rule that an agent cannot discard was replaced on 2026-12-17. A discard
     applies only to visitor responses, states the previewed count, publishes no fact,
     and leaves the day's intake count unchanged (ADR-26).
3. **Erasure and withdrawal.** The standalone operator route, retention clocks and
   bounded withdrawal delivery in section 13 were approved on 2026-12-16. The binding
   that carries an erasure request from Kikan remains open. Kikan's request is
   `mori://shinzui/kikan/okf/improvement-requests/concepts/IR-21`.
4. **References.** The canonical reference to an instrument, a revision, and a response. Mondo
   introduces no private scheme. A scheme in Kikan's shared vocabulary needs Kikan's approval.
5. **One service or two.** Whether the public endpoint is a second deployable of one service
   or a separate service. Built provisionally as one service with two deployables: the
   executable `mondo-public`, from an internal library of the server package under its own
   database role (section 17.5, ADR-22). Approved on 2026-12-17.
6. **Evaluation.** Who supplies labelled example answers, and what result is enough to
   publish.
7. **Authentication alone.** The invited standalone service uses operator-configured bearer
   API tokens. A token identifies a person or an agent, and an agent token may name the
   owner it acts for. Approved on 2026-12-16.
8. **Tenancy.** The invited standalone service uses one deployment per organization. Its
   streams, tables and routes have no tenant key. Approved on 2026-12-16.
9. **Recurring instruments.** A closed instrument stays closed. Opening requires a
   retention period and fixes the settings and identity policy. The default
   deadline applies to later invitations. Approved for the invited service on
   2026-12-16.
10. **Amendment.** Whether a submitted response can be amended before the deadline.
11. **Distribution.** Whether Mondo is published openly and under what license.
12. **Place in Kikan.** RES-8 proposes Layer 3, beside Kanmon and Jinmyaku. Kikan confirms the
    layer and accepts the boundary in section 2.
13. **The first slice.** The first real instrument chooses it. A public form needs no binding.
    A team questionnaire needs the binding from the start.
14. **Limits.** The invited service has configurable defaults of 200 questions per
    revision, 100 options per choice question, 10,000 characters per text answer,
    1,000 subjects per issuance request, and a 1 MiB HTTP request body. Accepted
    receipts have a configurable retry window of 24 hours by default. Approved on
    2026-12-16.
15. **Revision acknowledgement.** The invited service requires an explicit acknowledgement of
    the invitation's pinned revision before opening or resuming a response. Approved on
    2026-12-16.
16. **Results disclosure.** The invited service applies the minimum group size and small-cell
    suppression rules in section 9. Approved on 2026-12-16.
17. **Invitation retries and voluntary links.** The invited service preserves
    accepted members of interrupted batches, returns the original invitation for
    a repeat invitation to a subject, and permits initial voluntary link issuance
    under the rules in section 6. Approved on 2026-12-16.

## 17. Implementation shape

### 17.1 Runtime

Mondo is a Haskell service on the Keiro runtime: `mori://shinzui/keiro`, an event-sourcing
framework and workflow engine, over the `mori://shinzui/kiroku` event store in PostgreSQL.
Linking Shikumi in-process already implied Haskell.

Keiro is a library under the BSD 3-Clause license. It is not a running service and not a Kikan
binding, so building on it keeps the core free of Kikan (section 14). Jinmyaku specifies its
standalone core on the same runtime (`mori://shinzui/jinmyaku/docs/initial-spec`, section 9).

The runtime supplies what several sections require. Each capability below is shipped and
marked experimental. Versions are chosen from current releases when implementation starts.

| Need | Section | Keiro capability |
|---|---|---|
| A command applied once, against the current state | 11 | The transactional command cycle, `mori://shinzui/keiro/okf/capabilities/concepts/CAP-3` |
| A fact recorded durably with the change that caused it, and delivered with retries | 12 | The transactional outbox, `mori://shinzui/keiro/okf/capabilities/concepts/CAP-9` |
| Deadlines, expiry, and retention periods | 6, 7, 13 | Durable timers, `mori://shinzui/keiro/okf/capabilities/concepts/CAP-7` |
| An erasure request from another service, handled once | 13 | The idempotent inbox, `mori://shinzui/keiro/okf/capabilities/concepts/CAP-10` |
| Progress and counts for each question | 11 | Registered read models, `mori://shinzui/keiro/okf/capabilities/concepts/CAP-5` |

### 17.2 Streams and removal

An append-only log does not forget on its own. Section 13 requires that a response past its
retention period, a withdrawn response, and an erased person's responses are removed and not
hidden. Three rules make that possible.

1. **Each response is its own stream.** Anything that must be removable alone has a stream of
   its own. The invited service also gives each instrument and each invitation
   its own stream.
2. **A response is removed by a hard delete of its stream.** Kiroku's
   `Kiroku.Store.Lifecycle.hardDeleteStream` purges the events a stream owns
   (`mori://shinzui/kiroku/okf/capabilities/concepts/CAP-8`, shipped and marked experimental).
   It removes only events that no other stream links, so no other stream links or copies an
   answer. A response stream takes no snapshot, or its snapshot is removed with it.
3. **Removal is a routine that can be resumed.** Kiroku refuses a hard delete while a
   history-retention lease is active, for example while a projection replays
   (`mori://shinzui/kiroku/okf/capabilities/concepts/CAP-21`). The routine first makes the data
   invisible to every query, then removes every row derived from the response and corrects the
   counts, then deletes the streams from a worklist. It can be run again after an interruption,
   and it leaves an audit row that names no removed data.

Shiori set this pattern on the same runtime in `mori://shinzui/shiori/okf/adrs/concepts/ADR-7`,
and verified that afterwards no row of a Kiroku or Keiro table held the erased text. Mondo
follows it.

In the invited service a partial save is an event removed with the response. Removal
is the common procedure for retention, withdrawal, person erasure and an owner's discard of
visitor responses. It uses an
application audit record and temporary worklist. A removal identifier lets the operator
check completion. A dedicated worker database role holds hard-delete privileges. The
[removal decision](adr/17-suppress-and-hard-delete-responses-from-a-worklist.md) records the
privilege, replay and delivery boundaries. Suppression is immediate for any number of
targets. The physical cleanup then runs at most 100 targets a step, so a large discard
deletes in bounded transactions. When an invitation
survives, keep its key as evidence that it cannot be used again.
That reveals prior use. No response reference, answers, outcome, dates or reason for
removal remain in the reservation. Erasing the invitation also
clears that reservation.

### 17.3 Confidentiality on an ordered log

An event store keeps a position and a time for every event, and the runtime keeps correlation
identifiers, source-event identity, and trace context beside them. Under the confidential
policy each of these is a second channel. If the event that marks an invitation as answered
and the events that hold the answers are written together, anyone who can read the store can
pair them and undo the policy.

For a confidential instrument the two records therefore:

- share no identifier, including a request key, a correlation identifier, and a trace context;
- are not written in one transaction;
- cannot be paired by their positions in the log or by their times.

How this is done is open decision 1. Delaying or batching one of the two writes, and a token
that only the respondent holds, are candidates. The attributed policy has nothing to keep
apart, and the anonymous policy records no respondent at all.

### 17.4 The public endpoint

The public endpoint is a separate executable. It applies the limits and the automation check
of section 10 before it issues a command, so a refused submission reaches no aggregate, creates
no stream, and publishes no fact. An accepted submission is one command that creates one
response stream.

`mondo-public` runs as its own database role, which can append a visitor's response but cannot
read any answer, and starts only against a catalog that `mondo-server` has already registered
([ADR-22](adr/22-serve-visitors-from-a-separate-process-under-a-restricted-role.md)). It
refuses, in order: a client over its rate, a body over its size limit, more answer entries
than its field limit, a form it will not serve, an origin the form does not allow, a
malformed body, and a missing, foreign, expired or stale form token. A submission that then
fails the automation check is answered as accepted and stores nothing. After that come
whatever the command itself refuses and, last, a full daily cap. The same rules hold for a
post of the HTML form, which answers with a page.

### 17.5 Packages

The expected packages are a domain core, an API contract, a server, workers, a client,
migrations, the public endpoint, and the Kikan binding. This repository records the actual
choices in its own plans and decision records.

The public endpoint is not a package of its own. It is the internal library
`mondo-server:public-endpoint` and the executable `mondo-public` in the server package,
sharing only `mondo-server:http-edge` with the authenticated server. The dependency check
keeps it from reaching the server's main library, the workers or the client.
