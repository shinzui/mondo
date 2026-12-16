---
type: Architecture Decision Record
title: Keep structured questioning in one Mondo bounded context
description: Instrument, Invitation and Response own separate invariants inside one service and one database.
docId: ADR-1
status: Accepted
date: 2026-12-16
generated:
  by: process:okf-adoption
  at: 2026-12-16T12:41:07Z
timestamp: 2026-12-16T12:41:07Z
originatingPlan: docs/masterplans/1-bootstrap-mondo-the-invited-spine-on-the-keiro-runtime.md
---

# Keep structured questioning in one Mondo bounded context

Accepted on 2026-12-16 for the [invited service](../masterplans/1-bootstrap-mondo-the-invited-spine-on-the-keiro-runtime.md).
The internal boundaries below apply to [the specification](../initial-spec.md), sections 2–9, 11, 13 and 17.
Kikan's acceptance of the composition remains open.

## Context

An author needs to know which questions someone saw, even after a later publication.
An invitation can end without an answer. A respondent can withdraw an answer without
rewriting the instrument or everyone else's history. These lifetimes determine what
can share an atomic decision.

## Decision

Mondo owns the act of asking, the invitation to answer and the answers given.
It accepts opaque identity and audience inputs. It owns no directory, delivery channel
for invitations, approval, assessment, analytics or platform policy. A binding translates
external contracts at a port. Consumers see authorized queries and versioned public facts
only. Neither private events nor database tables are interfaces to another service.
See `mori://shinzui/kikan/okf/research/concepts/RES-8` and
`mori://shinzui/keiro-runtime-patterns/docs/architecture-domain-design`.

### Three aggregates

**Instrument** means a data collection instrument. It defines the questions, allowed
answers and branching rules. A single email field for a landing page qualifies.
A questionnaire is one kind of instrument. A web form is one way to present it.
The same definition can guide a conversation or an API client. The owner confirmed
this term on 2026-12-16. Public access remains a later capability.

Instrument owns authoring, policy, opening and closing. A draft is editable even
while the instrument is open. A revision is an immutable value located by instrument and
number. Question identity preserves meaning and answer domain across revisions. A change
of meaning needs a new identifier even if the value type stays the same.

**Invitation** owns eligibility, its fixed revision, deadline and link versions. A link
is a replaceable credential for one invitation. A subject is a person or agent identified
by the authentication port. An agent's delegation affects author permissions only.
A link holder is identified through the invitation. No service can deduplicate unknown
people across independently issued, unlabelled links. Issue at most once per known
respondent and instrument. Decline, revocation and expiry end eligibility. Rotating
a credential invalidates its predecessor without changing who can answer.

**Response** owns participation. Opening starts it even with no answers. Only an
unfinished response accepts saves. Submission validates the current answers and
path against the pinned revision and commits once. Repeating it changes nothing.
Expiry ends an unfinished response. Withdrawal suppresses a response immediately.
One stream per response allows removal without destroying anyone else's answers.
The pinned definition and the latest response state decide validity. A path records
asked questions in order. A skipped step records the branch decision for reporting.
An absent question in another revision is neither skipped nor blank.

### Where participation belongs

A respondent may read the consent text and decline without ever participating.
Another may start, submit and later withdraw. Only the second needs a response
stream. Copying those transitions onto Invitation would require reconciling two
histories after a crash and would leave participation history after removal.

| What happened | Invitation state | Participation shown when permitted |
|---|---|---|
| Invitation issued, consent viewed | issued | not_started |
| Response opened, no answers saved | issued | in_progress |
| Response submitted | issued | submitted |
| Declined before opening | declined | not_started |
| Deadline passed during answering and expiry handled | expired | expired |
| Response alone removed | unchanged | unavailable |

`issued` does not grant a second attempt. The append transaction checks instrument,
invitation, credential, time and the single-use reservation. If submission wins,
invitation expiry, decline and revocation cannot undo it. The credential can still
be revoked. If eligibility ends first, further saves and submission fail immediately.
A worker can then expire the unfinished response safely.

Progress is a query. For the invited, attributed service, count visible invitations
as asked, retained visible responses as started and the submitted subset as submitted.
Apply disclosure policy before exposing rows or totals. A future confidential service
must revisit how it proves participation without linking identities and answers.

### Why removal is a procedure

The respondent decides to withdraw, an operator authorizes person erasure or the
retention policy falls due. Only withdrawal changes the business state of a response.
There is no separate request to adjudicate. A job ID lets an operator check progress.
A fourth aggregate would duplicate the decision and still need a temporary list of
targets for recovery. Reconsider that boundary if a case can be contested, approved
or placed on hold independently.

In one transaction record the authorized decision in an audit row, claim the
temporary worklist and suppress access. For withdrawal include the response append.
Keep the decision fields immutable. A privileged worker resumes after interruption
and records completion only after verifying deletion. Discard the target mappings.
This follows `mori://shinzui/shiori/okf/adrs/concepts/ADR-7` and the audit requirement
in `mori://shinzui/keiro-runtime-patterns/docs/kiroku-lifecycle-and-deletion`.

When only a response is removed, preserve the invitation key as a spent reservation.
This reveals prior use and prevents a second attempt. The reservation retains no
response identifier, outcome, time or reason. Erasing the invitation also removes
that key.

## Consequences

Separate streams let an author publish while respondents continue answering. They
also require synchronous reservations for subject uniqueness and one response per
invitation. Every writer consults current authority in the append transaction. No delayed
projection can grant admission. Removal overrides access,
including cached command results and delayed projection writes.

One large instrument stream would serialize unrelated answers and prevent independent
erasure. Separate services for each aggregate would move admission rules across
databases. Keep one private database and one domain workspace. The attributed join is
deliberate. Confidentiality would require a new storage and timing design before use.
