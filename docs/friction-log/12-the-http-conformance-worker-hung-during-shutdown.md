---
type: Friction Entry
title: "The HTTP conformance worker hung during shutdown"
description: "The fixture runner waited more than two minutes for the worker process after signaling it at the response-phase boundary."
generated:
  by: "codex-cli/gpt-6.2-sol"
  at: "2026-12-27T04:33:20Z"
frictionId: FRIC-12
status: "accepted"
impact: slowdown
kind: tooling
origin: "mori://shinzui/mondo"
affects: "mori://shinzui/mondo"
plan: "docs/plans/19-serve-personalized-invitation-forms-without-sign-in.md"
resolution: "A second TERM to the fixture worker PID let the validation run continue. The harness kept its normal shutdown path."
amended:
  - by: "codex-cli/gpt-6.2-sol"
    at: "2026-12-27T04:35:55Z"
    change: "Keep the observed shutdown stall with its recovery for future conformance runs."
---
# The HTTP conformance worker hung during shutdown

## Attempted

Run MONDO_BROWSER with nix develop -c just http-conformance against a fresh fixture.

## Encountered

The response fixture was written, but stop_worker stayed in wait with the worker still alive and PostgreSQL sessions idle.

```text
The worker was still a child of run-instruments after the response fixture was written. A second TERM to that exact fixture PID ended the process.
```
