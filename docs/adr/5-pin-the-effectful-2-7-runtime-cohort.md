---
type: Architecture Decision Record
title: Pin the Effectful 2.7 runtime cohort
description: Keiro 0.28.0.0 builds with Effectful 2.7 within the verified Hackage snapshot.
docId: ADR-5
status: Superseded
supersededBy: ADR-27
date: 2026-12-16
generated:
  by: codex-cli/gpt-6.2-sol
  at: 2026-12-16T13:00:12Z
timestamp: 2026-12-16T13:00:12Z
supersedes: ADR-2
originatingPlan: docs/plans/2-stand-up-the-runtime-walking-skeleton-with-one-instrument-command-end-to-end.md
amended:
  - by: claude-code/claude-opus-5-5
    at: "2026-12-17T14:50:34Z"
    change: "Superseded by ADR-27, which moves the cohort to pg-migrate 1.3.0.0 at a later snapshot."
---

# Pin the Effectful 2.7 runtime cohort

## Context

The initial [cohort decision](2-pin-the-runtime-cohort-to-published-releases.md)
verified that Cabal could solve the release set. The first consumer build
selected `effectful-core` 2.6.1.0 within the published bounds of
`mori://shinzui/keiro/packages/keiro`. Keiro 0.28.0.0's
`Keiro.Workflow.Recording` takes a one-parameter `LocalEnv`. In 2.6.1.0 that
type takes two parameters, so GHC rejected the released Keiro library.

## Decision

Keep the compiler, Hackage snapshot, and 21 release constraints from ADR-2.
Add `effectful ==2.7.1.0` and `effectful-core ==2.7.1.2` to that cohort.
Both versions are published on Hackage and have upstream release tags in
`mori://effectful/effectful`. The one-parameter type appears in the released
2.7.1.2 source. Cabal solved and compiled Keiro 0.28.0.0 at the existing
snapshot with both constraints. The DSL remains exactly 0.28.0.0.
