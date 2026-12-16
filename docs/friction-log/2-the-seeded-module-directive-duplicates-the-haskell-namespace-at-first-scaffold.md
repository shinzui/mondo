---
type: Friction Entry
title: "The seeded module directive duplicates the Haskell namespace at first scaffold"
description: "The base Keiro seed combines an explicit module root with the same context name, producing Mondo.Mondo.* when a real aggregate is added."
generated:
  by: "codex-cli/gpt-6.2-sol"
  at: "2026-12-16T12:49:31Z"
frictionId: FRIC-2
status: "accepted"
impact: detour
kind: tooling
origin: "mori://shinzui/mondo"
affects: "mori://shinzui/seihou-modules/seihou/modules/haskell-keiro-project"
affectedVersion: "0.4.1"
plan: "docs/plans/2-stand-up-the-runtime-walking-skeleton-with-one-instrument-command-end-to-end.md"
workaround: "Removed the redundant module root so the mondo context alone supplies Mondo in collocated layout."
resolution: "The local workspace derives the module root from its context and verifies byte-stable regeneration."
amended:
  - by: "codex-cli/gpt-6.2-sol"
    at: "2026-12-16T15:44:09Z"
    change: "Keep the verified context-derived module root in Mondo."
---
# The seeded module directive duplicates the Haskell namespace at first scaffold

## Attempted

Generated the first Instrument aggregate with just keiro-scaffold using the seeded module Mondo declaration.

## Encountered

Generated files used Mondo.Mondo.Instrument while consumer code belongs under Mondo.Instrument.

## Workaround

Removed the redundant module root so the mondo context alone supplies Mondo in collocated layout.
