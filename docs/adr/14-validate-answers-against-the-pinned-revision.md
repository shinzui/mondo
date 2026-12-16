---
type: Architecture Decision Record
title: Validate answers against the pinned revision
description: Pure answer validation and path computation check each save against immutable question domains.
docId: ADR-14
status: Accepted
date: 2026-12-16
generated:
  by: codex-cli/gpt-6.2-sol
  at: 2026-12-16T16:58:14Z
timestamp: 2026-12-16T16:58:14Z
originatingPlan: docs/plans/5-collect-responses-along-condition-paths.md
---

# Validate answers against the pinned revision

Response answers use an explicit tag for their kind. The core checks that
each tag and value belongs to the domain of its question in the pinned
revision. Problems identify the question and rule. The answer's diagnostic
representation contains its kind, with the value redacted.

Evaluate branching in authored order, using only answers to earlier questions
that were themselves asked. A missing or deliberately blank answer never
satisfies an atomic condition. Record a deliberate optional blank separately
from a missing answer so the respondent can advance.

Normalize a patch as a whole. Reject duplicate, unknown or invalid entries
and explicit answers to skipped questions. If the candidate answers remove a
question from the path, include a clearing edit for any prior answer or blank
in the same patch. A later branch change cannot revive that value. At
submission, check all asked required questions and persist the computed path.
