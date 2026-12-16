---
type: Friction Entry
title: "DSL check misses invalid projection dependency order"
description: "The checked workspace and scaffolder accepted a rebuild order rejected by the generated runtime catalogue during conformance."
generated:
  by: "codex-cli/gpt-6.2-sol"
  at: "2026-12-16T16:46:36Z"
frictionId: FRIC-6
status: "accepted"
impact: slowdown
kind: tooling
origin: "mori://shinzui/mondo"
affects: "mori://shinzui/keiro/packages/keiro-dsl"
affectedVersion: "0.28.0.0"
plan: "docs/plans/4-issue-invitations-and-links-to-a-fixed-audience.md"
workaround: "List invitation_identity first. Keiro truncates all clear targets in one statement so the SQL foreign key remains valid."
resolution: "Keep dependency-first target order and use generated conformance to validate the runtime catalogue."
amended:
  - by: "codex-cli/gpt-6.2-sol"
    at: "2026-12-16T16:54:00Z"
    change: "Verified the corrected order in conformance and exercised the foreign key across an Invitation authority rebuild."
---
# DSL check misses invalid projection dependency order

## Attempted

Check and scaffold an Invitation catalogue whose identity and link projections share a rebuild group.

## Encountered

Both CLI commands succeeded but the Haskell conformance harness failed with TargetOrderViolatesDependency.

```text
Catalog diagnostic: dependency invitation_identity must precede target in rebuild group.
```

## Workaround

List invitation_identity first. Keiro truncates all clear targets in one statement so the SQL foreign key remains valid.
