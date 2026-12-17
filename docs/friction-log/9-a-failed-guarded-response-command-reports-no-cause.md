---
type: Friction Entry
title: "A failed guarded Response command reports no cause"
description: "Mondo.Response.Command.runResponseCommand turns every store or command failure into ResponseUnavailable without logging it, so a missing database privilege surfaced only as VisitorDependencyUnavailable and cost a temporary-instrumentation detour."
generated:
  by: "claude-code/claude-opus-5-5"
  at: "2026-12-17T01:25:19Z"
frictionId: FRIC-9
status: logged
impact: detour
kind: interface
origin: "mori://shinzui/mondo"
affects: "mori://shinzui/mondo/packages/mondo-core"
affectedVersion: "unreleased"
plan: "docs/plans/9-stand-up-the-isolated-public-endpoint-with-a-json-form-read-and-submission.md"
workaround: "Added temporary stderr output to runResponseCommand and submitVisitorResponse to print the Left value, granted the table, then restored both files."
tags:
  - "observability"
---
# A failed guarded Response command reports no cause

## Attempted

Running nix develop -c cabal test mondo-server-public-role while narrowing mondo-migrations/public-grants.sql.

## Encountered

submitVisitorResponse returned Left VisitorDependencyUnavailable for both the submission and its replay, and nothing in the test output or the logs named the refused statement.

```text
DEBUG command StoreFailed (UnexpectedServerError "42501" "permission denied for table keiro_projection_target_generations")
```

## Workaround

Added temporary stderr output to runResponseCommand and submitVisitorResponse to print the Left value, granted the table, then restored both files.
