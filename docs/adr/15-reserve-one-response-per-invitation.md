---
type: Architecture Decision Record
title: Reserve one response per invitation
description: A durable reservation binds the snapshot-free response stream to the invitation throughout replay.
docId: ADR-15
status: Accepted
date: 2026-12-16
generated:
  by: codex-cli/gpt-6.2-sol
  at: 2026-12-16T17:04:33Z
timestamp: 2026-12-16T19:00:56Z
originatingPlan: docs/plans/5-collect-responses-along-condition-paths.md
---

# Reserve one response per invitation

Opening a response locks the invitation authority, rechecks the authenticated
respondent and effective deadline, and reserves one response in the same
transaction as its first event. The reservation records the invitation,
response, instrument and pinned revision. Its data cannot be rebuilt from the
streams, which omit the opposite stream's identifier. It therefore has no
rebuild owner and must survive rebuilds.

The respondent supplies the revision from the invitation preview to open or
resume. The opening guard checks that acknowledgement against the pinned
revision before writing the reservation or returning the existing response.

The inline response authority records the state and save count. The response
stream takes no snapshots and owns the answer history. Read the invitation,
reservation and response authority under the same lock to determine which
operation is still allowed. An existing reservation with missing response
state fails closed until the state is recovered from the stream.
