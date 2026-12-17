---
type: Architecture Decision Record
title: Let the owner discard visitor responses as a removal cause
description: The owner, an agent acting for the owner, or the operator discards one visitor response or every visitor response in a submission window with a previewed count, through the removal worklist under its own cause, with no fact and no change to the day's intake count.
docId: ADR-26
status: Accepted
date: 2026-12-17
generated:
  by: claude-code/claude-opus-5-5
  at: 2026-12-17T04:08:27Z
timestamp: 2026-12-17T15:28:51Z
originatingPlan: docs/plans/12-discard-visitor-responses-singly-and-in-bulk.md
---

# Let the owner discard visitor responses as a removal cause

## Context

A public form takes answers from anyone. Submissions that pass the rate
limits, the form token and the automation check can still be spam, and
before this decision they stayed in results until retention removed them.
The owner is the one who sees them. Removal already has one mechanism,
[the worklist](17-suppress-and-hard-delete-responses-from-a-worklist.md):
an audit row, immediate suppression, then verified hard deletion in the
background. A visitor's key must not recreate a removed response
([ADR-18](18-prevent-visitor-replays-after-removal.md)).

## Decision

- A discard is a removal with the cause `discard` and the authority `owner`,
  `owner-agent` or `operator`. The authority is a role; the audit names no
  caller. Its audit row names the instrument, and a constraint
  requires the instrument for a discard and forbids it for every other cause.
- The owner of the instrument may discard, and so may an agent acting for
  the owner, with the same rights: one response, or a window up to the same
  limit. Another owner, an agent acting for another owner, and a missing
  instrument get `404 instrument_not_found`. The operator may discard on any
  instrument.
- Only a visitor response can be discarded. An invited respondent is
  identified and can withdraw; an owner who could delete an invited response
  could remove an attributed answer they disliked.
- The owner discards one response by its identifier, or every submitted
  visitor response in a window of submission times. The window ends no
  later than now. The request states the count a preview returned, and is
  refused with `409 discard_count_changed` when the window now holds another
  number. One request removes at most `limits.discard-responses` (10,000 by
  default), or `422 discard_too_large`. An empty window answers `200` with a
  count of zero and writes no audit.
- Selection, suppression and the worklist are one transaction. It locks the
  instrument's state row, then each target's removal lock in identifier
  order, then the response rows. Visitor retention takes a target's lock
  before its row, so the two cannot deadlock. A response already on a
  worklist or due for retention is not selected.
- Physical cleanup runs at most 100 targets per step, for every cause.
- A discard publishes no fact, and a fact not yet delivered for a discarded
  response is withheld. A consumer that stored a response reference treats
  `404 response_not_found` as removal.
- A discard does not lower the day's intake count. The daily cap also bounds
  webhook deliveries, and room freed by a discard could be filled by the
  same flood on the same day.
- The operator's erasure takes a visitor response identifier as a target,
  recorded as `erasure` by `operator`, for a visitor who asks for their
  submission to be removed.

## Amendment

On 2026-12-17 the owner replaced the provisional rule that only a person
could discard, which refused an agent with `403 discard_requires_person`.
A triage agent should be able to clear a flood. The previewed count still
guards a window, only visitor responses can be removed, and the agent's
discards are recorded as `owner-agent`, so the audit stays free of
identities as [ADR-17](17-suppress-and-hard-delete-responses-from-a-worklist.md)
requires. The code `discard_requires_person` was retired. Built under
[the agent discard plan](../plans/13-let-an-agent-acting-for-the-owner-discard-visitor-responses.md).

## Consequences

- Each discard takes one transaction-scoped advisory lock per target. The
  default limit fits PostgreSQL's default lock table with room to spare; a
  server with less room should lower `limits.discard-responses`.
- A spent visitor key stays a conflict after its response is discarded, so a
  replayed token creates nothing.
- The status route of a discard is scoped to the instrument and the cause;
  any other removal is `404 removal_not_found` there.
- No rebuild can restore a discarded response, since its streams and every
  row naming it are deleted.
