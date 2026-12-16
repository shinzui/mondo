---
type: Architecture Decision Record
title: Store accepted command receipts with the append
description: A receipt claimed inside the event transaction recovers the accepted result after a lost response.
docId: ADR-9
status: Accepted
date: 2026-12-16
generated:
  by: codex-cli/gpt-6.2-sol
  at: 2026-12-16T13:32:00Z
timestamp: 2026-12-16T13:32:00Z
originatingPlan: docs/plans/2-stand-up-the-runtime-walking-skeleton-with-one-instrument-command-end-to-end.md
---

# Store accepted command receipts with the append

Scope each idempotency key to the authenticated actor and kind. Sign the
canonical operation, verified owner, target, and input with HMAC-SHA256.
Store a key identifier alongside the fingerprint to verify live receipts
across rotations. Keep the previous fingerprint keys through the configured
retry window.

Claim the receipt in Keiro's guarded append callback. The inline authority
writer stores the accepted event's global position. Both writes commit with
the event. A competing attempt can recover the winning receipt even when
its own command produced a silent refusal. A change in input or delegation
conflicts with a live receipt.

Retry a matching receipt by reading at its committed position. If the view
has yet to reach that position when the deadline elapses, return
`503 view_pending`. PostgreSQL decides when a receipt expires. The worker
removes expired rows in bounded batches, and a request can reuse its key
after expiry. The owner approved a configurable retry window with a 24-hour default.
