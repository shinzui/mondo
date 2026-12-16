---
type: Architecture Decision Record
title: Pin invitations to a fixed audience and revision
description: Each Invitation stream owns one respondent's eligibility and keeps the revision recorded at issuance.
docId: ADR-12
status: Accepted
date: 2026-12-16
generated:
  by: codex-cli/gpt-6.2-sol
  at: 2026-12-16T16:49:23Z
timestamp: 2026-12-16T16:49:23Z
originatingPlan: docs/plans/4-issue-invitations-and-links-to-a-fixed-audience.md
---

# Pin invitations to a fixed audience and revision

An invitation is one snapshot-free stream. Its inline authority reserves one
invitation per instrument and subject kind and reference. Link holders with a
recipient reference have the same uniqueness rule. Each successful append
pins the current published revision, policy and effective deadline to the
invitation. The append checks those fields and locks the instrument authority
so a concurrent publication or close cannot change the admitted decision.

A bulk operation stores the full canonical audience fingerprint before issuing
invitations. It records the disposition at each position in the sorted audience
in the same transaction as the corresponding append. A retry can finish the
original request and reports the existing disposition for any committed member.
Invitation-indexed receipt dependencies let erasure invalidate the parent batch.

Keiro timers contain an opaque timer identity. Mondo stores and removes the
mapping to the invitation and expected deadline. An old timer becomes obsolete
after an extension. The close subscription and each timer recheck eligibility
under the append transaction. The My Invitations read model derives from the
same events in its own rebuild group.
