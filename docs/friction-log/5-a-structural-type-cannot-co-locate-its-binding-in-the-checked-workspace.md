---
type: Friction Entry
title: "A structural type cannot co-locate its binding in the checked workspace"
description: "Keiro 0.28 raises HaskellSelfImport during check when the optional deadline type and binding share a module."
generated:
  by: "codex-cli/gpt-6.2-sol"
  at: "2026-12-16T15:56:44Z"
frictionId: FRIC-5
status: "accepted"
impact: detour
kind: tooling
origin: "mori://shinzui/mondo"
affects: "mori://shinzui/keiro/packages/keiro-dsl"
affectedVersion: "0.28.0.0"
plan: "docs/plans/3-model-instruments-questions-and-immutable-revisions.md"
workaround: "Keep the domain type in its Instrument module and put the total binding and fixtures in the existing Mondo.Bindings module."
resolution: "Keep the structural type in its domain module and the total binding in Mondo.Bindings."
amended:
  - by: "codex-cli/gpt-6.2-sol"
    at: "2026-12-16T16:19:06Z"
    change: "Continued with the released compiler after verifying generation and conformance with a separate binding module."
---
# A structural type cannot co-locate its binding in the checked workspace

## Attempted

Check a mapped structural value over Optional Time with the domain type, binding and fixtures in Mondo.Instrument.Schedule.

## Encountered

The checker raised an uncaught HaskellSelfImport exception in its validated import planner.

## Workaround

Keep the domain type in its Instrument module and put the total binding and fixtures in the existing Mondo.Bindings module.
