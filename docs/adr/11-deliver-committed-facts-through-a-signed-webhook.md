---
type: Architecture Decision Record
title: Deliver committed facts through a signed webhook
description: Public v1 facts have stable delivery identities and publish through a webhook using the Keiro outbox.
docId: ADR-11
status: Accepted
date: 2026-12-16
generated:
  by: codex-cli/gpt-6.2-sol
  at: 2026-12-16T16:17:11Z
timestamp: 2026-12-16T16:17:11Z
originatingPlan: docs/plans/3-model-instruments-questions-and-immutable-revisions.md
---

# Deliver committed facts through a signed webhook

The Language 6 contract produces the payload for channel `mondo.v1`. The
adapter supplies the dotted v1 event type and a delivery ID separate from the
private event ID. The guarded transaction saves the exact public body in
`mondo.fact_deliveries`, claims the command receipt, enqueues the opaque
reference, and commits together with the private event. Projection replay
reconstructs state without enqueuing a delivery.

The worker resolves bytes from the live delivery row and sends
`Mondo-Event-Id` and `Mondo-Signature`. A 2xx response completes the delivery.
Retries send the same signed bytes and identifier. Receivers deduplicate by
event ID. The worker suppresses purged mappings after a restart and records
terminal delivery failures through Keiro. Completed delivery bodies are
eligible for cleanup.
