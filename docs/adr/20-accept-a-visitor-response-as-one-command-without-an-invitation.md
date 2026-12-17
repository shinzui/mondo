---
type: Architecture Decision Record
title: Accept a visitor response as one command without an invitation
description: A visitor submission is one SubmitVisitorResponse command that creates a submitted response stream, flagged as a visitor's on its authority row.
docId: ADR-20
status: Accepted
date: 2026-12-16
generated:
  by: claude-code/claude-opus-5-5
  at: 2026-12-17T00:45:04Z
timestamp: 2026-12-17T00:45:04Z
originatingPlan: docs/plans/8-accept-one-visitor-submission-as-one-response-on-a-public-instrument.md
---

# Accept a visitor response as one command without an invitation

## Context

An invited response is reserved through its invitation
([ADR-15](15-reserve-one-response-per-invitation.md)), opened, saved and then
submitted. A visitor has no invitation and no identity, and the public
endpoint must not create anything for a submission it refuses.

## Decision

A visitor submission is one `SubmitVisitorResponse` command on a new response
stream. Its only event, `VisitorResponseSubmitted`, carries the instrument,
the acknowledged revision, the normalized answers and the stored path, and
moves the stream from missing straight to submitted. Every later command on
that stream is a no-op.

Admission is checked inside the append transaction under the instrument's
shared row lock: the instrument must still be open, public, attributed, on the
acknowledged revision and on the same access settings. No delayed projection
admits a visitor. The inline authority writer inserts the
`mondo.response_state` row with `visitor` true and schedules its retention
timer in the same transaction. There is no row in `mondo.response_identity`.

The respondent kind `visitor` exists only on the read side, in
`mondo.responses.respondent_kind` and the owner's reads. Adding it to the
shared `RespondentKind` enum would change the stored `ResponseOpened`
payload and make replay `affected`.

The `response.submitted` fact for a visitor carries no `subject`, and its
delivery records the response so removal can block and purge it. The receipt
is scoped to the instrument with an HMAC digest of the visitor's key under
`MONDO_VISITOR_LOOKUP_KEY`; without that secret no visitor is admitted.

## Consequences

The visitor flag is the only proof a response is a visitor's. Results
([ADR-16](16-disclose-results-from-submitted-response-projections.md)),
retention and removal select visitors by that flag, never by the absence of a
reservation. Progress reports visitor submissions as a total separate from the
invitation totals.
