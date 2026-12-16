---
type: Architecture Decision Record
title: Suppress and hard delete responses from a worklist
description: A durable worklist coordinates immediate suppression, verified hard deletion and bounded withdrawal delivery.
docId: ADR-17
status: Accepted
date: 2026-12-16
generated:
  by: codex-cli/gpt-6.2-sol
  at: 2026-12-16T20:12:00Z
timestamp: 2026-12-16T20:12:00Z
originatingPlan: docs/plans/7-remove-responses-by-retention-withdrawal-and-erasure.md
---

# Suppress and hard delete responses from a worklist

Record the authorized removal in an application audit and put the affected
streams in a temporary worklist. In the same transaction, suppress reads and
receipt replays using live invitation and response authority. A surviving
invitation keeps a spent reservation consisting of its own identifier. Operator
erasure also removes invitations, credentials and subject receipts. Instruments
and authored revisions are preserved.

Fence projection replay and redelivery by checking the worklist and whether the
source event still exists. The worker waits for the affected subscriptions to
pass their recorded category positions, removes the application data named in
the drop registry, and calls Kiroku's supported `hardDeleteStream` with a
dedicated database login. An active history lease delays physical deletion.
Resume from the worklist after restart, including when a stream disappeared
before its checkpoint was recorded. Finish only after verifying that every
target stream is absent. The audit keeps the cause, requesting role, timestamps
and verified count. Temporary subject and stream identifiers are cleared.

Compute retention from opening while a response is in progress, then from
submission or expiry. A save preserves the due time. Treat a due response as
unavailable even when workers are paused. Durable timers and the worker scan
check the current stage and due time before starting removal.

Commit one answer-free withdrawal fact with the response decision. When a
webhook is configured, allow up to 60 seconds for delivery. Operator erasure
ends the delivery opportunity and the worker waits for any already claimed
send to settle before deleting its associated data. Retention and erasure
publish no withdrawal notice.

The hard-delete and lease contracts are
`mori://shinzui/kiroku/okf/capabilities/concepts/CAP-8` and
`mori://shinzui/kiroku/okf/capabilities/concepts/CAP-21`.
