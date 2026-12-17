---
type: Friction Entry
title: "The worker runner silently skips removal without a destructive connection"
description: "runWorkers starts no removal worker unless MONDO_REMOVAL_DATABASE_URL is set and says nothing, so a worker test waiting on removal timed out with no sign of why."
generated:
  by: "claude-code/claude-opus-5-5"
  at: "2026-12-17T00:47:09Z"
frictionId: FRIC-8
status: "resolved"
impact: slowdown
kind: interface
origin: "mori://shinzui/mondo"
affects: "mori://shinzui/mondo"
affectedVersion: "unreleased"
plan: "docs/plans/8-accept-one-visitor-submission-as-one-response-on-a-public-instrument.md"
workaround: "Set MONDO_REMOVAL_DATABASE_URL to the fixture database URL immediately before the visitor case's runWorkers call."
tags:
  - "removal"
  - "workers"
resolution: "withRemovalWorker now writes a line to stderr when MONDO_REMOVAL_DATABASE_URL is unset, so a disabled removal worker is visible in test and process output."
amended:
  - by: "claude-code/claude-opus-5-5"
    at: "2026-12-17T00:49:14Z"
    change: "Resolved by logging the disabled removal worker; the silent no-op was the cost."
---
# The worker runner silently skips removal without a destructive connection

## Attempted

Waited in mondo-workers-removal for two visitor retention removals to complete with runWorkers config (eventually config (removalsCompleted targets)).

## Encountered

The wait timed out after twenty seconds with both removals pending and no log line. A diagnostic dump showed finishRemoval returned Right True when called directly; withRemovalWorker returns a no-op resume function and starts no sweep when MONDO_REMOVAL_DATABASE_URL is unset.

```text
user error (The proof worker did not settle the projection, outbox and timers.) [Right True,Right True]
```

## Workaround

Set MONDO_REMOVAL_DATABASE_URL to the fixture database URL immediately before the visitor case's runWorkers call.
