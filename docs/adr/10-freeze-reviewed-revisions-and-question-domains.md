---
type: Architecture Decision Record
title: Freeze reviewed revisions and question domains
description: Publication binds a reviewed draft sequence to an immutable numbered revision and preserves each question's first published domain.
docId: ADR-10
status: Accepted
date: 2026-12-16
generated:
  by: codex-cli/gpt-6.2-sol
  at: 2026-12-16T16:17:00Z
timestamp: 2026-12-16T16:17:00Z
originatingPlan: docs/plans/3-model-instruments-questions-and-immutable-revisions.md
---

# Freeze reviewed revisions and question domains

Publication accepts the exact draft sequence and expected current revision
reviewed by the caller. The Instrument fold checks sequence and revision
concurrency. The guarded SQL transaction verifies the saved definition and
checks each question against its first published domain. A question can
disappear from a revision and keep its original domain when it returns.
Authors allocate a new identifier when a question's meaning changes.

The inline projection inserts each immutable revision under its Instrument
and revision number. The runtime role can select and insert revisions. The
migration role owns the tables and carries out explicit rebuilds. Draft
versions remain addressable by sequence so live receipts can recover the
saved version after a later edit.

Opening fixes policy and settings and requires a published revision and a
positive retention period. The default deadline applies to later invitations.
An open Instrument can publish a new revision. Closing is final and repeating
the close produces no second event.
