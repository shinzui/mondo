---
type: Architecture Decision Record
title: Drop answers to skipped questions in one step
description: A whole-form submission keeps only answers to questions its path asks, and reports every other problem together.
docId: ADR-21
status: Proposed
date: 2026-12-16
generated:
  by: claude-code/claude-opus-5-5
  at: 2026-12-17T00:45:04Z
timestamp: 2026-12-17T00:45:04Z
originatingPlan: docs/plans/8-accept-one-visitor-submission-as-one-response-on-a-public-instrument.md
---

# Drop answers to skipped questions in one step

## Context

An invited respondent saves answers incrementally, and a save that answers a
skipped question is refused with `answer_question_skipped`
([ADR-14](14-validate-answers-against-the-pinned-revision.md)). A public form
shows every question on one page, so a visitor can fill in a question that a
later choice skips before the page can hide it.

## Decision

`normalizeSubmission` checks a whole submission in one step. It refuses a
duplicate question, a question the revision does not have and an entry that is
not an answer. It then computes the path over the answers to asked questions
only, so a skipped answer never decides a later condition, and drops any answer
to a question the path skips. An asked question is validated against its
domain, and an asked required question with no answer is `answer_required`.
Every problem is reported together.

The stored event, answers and path hold only the kept answers; the path marks a
skipped question as not asked.

## Consequences

The same definition and answers always produce the same kept answers and path,
so replay is deterministic. A visitor who answered a skipped question is not
refused for it. The incremental invited rule is unchanged.

## Status note

Implemented and tested under the originating plan, where dropping a skipped
answer is recorded as provisional. Accept this record once the owner confirms
it.
