---
type: Friction Entry
title: "Keiro 0.28 selects an Effectful release it cannot build against"
description: "The cohort solved with effectful-core 2.6.1.0 under Keiro’s published bounds, then the Keiro runtime failed to compile its workflow recorder."
generated:
  by: "codex-cli/gpt-6.2-sol"
  at: "2026-12-16T12:56:08Z"
frictionId: FRIC-3
status: "accepted"
impact: detour
kind: tooling
origin: "mori://shinzui/mondo"
affects: "mori://shinzui/keiro/packages/keiro"
affectedVersion: "0.28.0.0"
plan: "docs/plans/2-stand-up-the-runtime-walking-skeleton-with-one-instrument-command-end-to-end.md"
workaround: "Use the supported 2.7 branch of the published Effectful bounds, whose LocalEnv has one type argument."
resolution: "The released Effectful 2.7 cohort compiles and is pinned in ADR-5."
amended:
  - by: "codex-cli/gpt-6.2-sol"
    at: "2026-12-16T15:44:10Z"
    change: "Use the published runtime cohort that passes the build."
---
# Keiro 0.28 selects an Effectful release it cannot build against

## Attempted

Built mondo-core with Keiro 0.28.0.0 and the resolver-selected effectful-core 2.6.1.0.

## Encountered

Keiro.Workflow.Recording.hs:118: GHC-83865, expecting one more argument to LocalEnv localEs.

## Workaround

Use the supported 2.7 branch of the published Effectful bounds, whose LocalEnv has one type argument.
