---
type: Architecture Decision Record
title: Cap a public instrument's daily intake and announce the full cap
description: Acceptances from visitors are counted per instrument and UTC day in PostgreSQL inside the guarded append. A full cap refuses new submissions until midnight, and the acceptance that fills it saves an instrument.intake_limit_reached fact.
docId: ADR-24
status: Accepted
date: 2026-12-17
generated:
  by: claude-code/claude-opus-5-5
  at: 2026-12-17T02:21:37Z
timestamp: 2026-12-17T02:21:37Z
originatingPlan: docs/plans/10-bound-public-intake-with-limits-and-a-built-in-automation-check.md
---

# Cap a public instrument's daily intake and announce the full cap

## Context

Rate limits live in each process's memory
([ADR-23](23-check-public-submissions-for-automation-without-a-third-party.md)
covers the automation check). They reset on restart and are per replica, so
many senders, or one sender with many addresses, can still store an
unbounded number of responses and trigger as many webhook deliveries. The
owner needs a bound that holds across restarts and replicas and that they can
choose.

## Decision

Each public instrument has a daily cap, 1,000 by default, set with its public
access ([ADR-19](19-store-public-access-on-the-instrument.md)).
`mondo.public_intake_counts` holds counts by instrument, UTC hour and
outcome. Accepted submissions are one of the outcomes.

The visitor guard checks the cap inside the guarded append
([ADR-20](20-accept-a-visitor-response-as-one-command-without-an-invitation.md)),
in this order: take the instrument's advisory intake lock; look up the
receipt, so a retry of an admitted submission is still answered as received
and a conflicting one is still `409`; sum today's accepted count; claim the
receipt; add one to the hour's accepted row. When that acceptance fills the
cap, the same transaction saves `instrument.intake_limit_reached` with the
UTC date and the cap. Only the acceptance that brings the day's count to the
cap saves the fact, so raising the cap the same day can save another, and
lowering it below the count saves none. If any step fails, none of it is
stored.

A full cap is answered `429 rate_limited` with `Retry-After` set to the
seconds until the next UTC midnight. The response looks like a rate refusal,
because to a visitor it is one.

The count is not decreased when an owner discards a response. A discard
does not free room, so a flood cannot be let in again the same day.

The public process also counts every request's outcome in memory: reads,
drops, refusals by kind and replays. It writes them every ten seconds, in one
statement, only for instruments with public access on. At most 1,000
instruments are held in one interval. The owner, or an agent acting for
them, reads the counts at `GET /instruments/{instrumentId}/intake` for at
most 31 days at a time. Accepted counts follow the instrument's disclosure
policy
([ADR-16](16-disclose-results-from-submitted-response-projections.md)). The
worker removes whole UTC days older than `public.intake-count-days`, 90 by
default.

## Consequences

Under Kiroku, the guard already runs under the store-wide append lock, so
the advisory lock adds no ordering. It is kept so the cap stays correct if
appends to different streams ever run concurrently.

A restart loses at most ten seconds of buffered refusal and drop counts,
never an acceptance, since acceptances are written with the response. The
counter `mondo.public.intake_counts.lost` reports counts that could not be
written.

The cap is per UTC day and does not follow the owner's time zone. The day
starts at midnight UTC everywhere.

The public role may insert counts and update a count, and nothing else. It
cannot delete, truncate or re-key one.

## Evidence

`mondo-server-visitor` sends fifty concurrent submissions with a cap of
ten: exactly ten responses and one fact. It also checks raising and lowering
the cap, a full count on the previous day, and rollback when saving the fact
fails. `mondo-server-public` races identical retries for the last slot, and
`mondo-server-public-role` measures the grants. In
`tests/api/intake-drill.py`, four thousand submissions under a cap of 25
leave 25 responses, 25 receipts, 25 delivered facts and one limit fact. After
a restart the count is unchanged and the cap still refuses.
