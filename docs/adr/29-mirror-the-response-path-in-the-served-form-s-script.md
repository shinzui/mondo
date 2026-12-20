---
type: Architecture Decision Record
title: Mirror the response path in the served form's script
description: The browser shows questions asked by the response path, and the server decides which answers are stored.
docId: ADR-29
status: Accepted
date: 2026-12-20
generated:
  by: codex-cli/gpt-6.2-sol
  at: 2026-12-20T03:21:52Z
originatingPlan: docs/plans/16-show-and-hide-conditional-questions-in-the-served-form.md
---

# Mirror the response path in the served form's script

The form embeds the revision's conditions as escaped data attributes. The
script walks questions in order, using only answers to earlier asked questions.
It hides and disables skipped controls, keeping their values in the page
so that a change can restore an answer and its dependents together. It
publishes the asked identifiers on the form as a `mondo:path` event.

The server remains responsible for the stored path and answers
([ADR-21](21-drop-answers-to-skipped-questions-in-one-step.md)). With scripts
off, all questions are visible and the server drops skipped answers. When
proof of work is required, the page explains why Send needs JavaScript.

The browser compares decimal condition values from text, using significant
digits and exponents without floating-point rounding. The Haskell decoder
and path computation generate a checked-in corpus that the browser script
replays. Changing either implementation can expose a mismatch through
`just conditions-check`. A real browser verifies visibility, restoration and
the accepted response. The script is allowed by its exact hash under
[ADR-25](25-render-the-public-form-as-html-and-let-only-allowed-origins-frame-it.md).
