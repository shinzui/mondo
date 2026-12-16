---
type: Architecture Decision Record
title: Separate instrument authority and query projections
description: Instrument command authority and the query view have distinct projection owners and rebuild groups.
docId: ADR-6
status: Accepted
date: 2026-12-16
generated:
  by: codex-cli/gpt-6.2-sol
  at: 2026-12-16T13:10:36Z
timestamp: 2026-12-16T13:10:36Z
originatingPlan: docs/plans/2-stand-up-the-runtime-walking-skeleton-with-one-instrument-command-end-to-end.md
---

# Separate instrument authority and query projections

An accepted Instrument command appends its events and updates
`mondo.instrument_state` in one transaction. Later aggregates use this state
for live authority and admission. The separate `mondo.instruments` view is
owned by the Instrument subscription and can be rebuilt while the command
authority remains available. Read-after-write paths wait for the actual
append position with a configured deadline. Each group is registered from
the generated catalog before Mondo starts accepting or processing requests.

The live authority writer updates the receipt's position using the recorded
event, inside the append transaction. The replay handler rebuilds authority
from events and leaves request receipts outside the projection group.
