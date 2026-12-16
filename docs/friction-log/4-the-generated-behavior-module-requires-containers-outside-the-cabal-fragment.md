---
type: Friction Entry
title: "The generated behavior module requires containers outside the Cabal fragment"
description: "The Keiro DSL 0.28 scaffold imports Data.Map.Strict for behavioral conformance while its Cabal fragment omits containers."
generated:
  by: "codex-cli/gpt-6.2-sol"
  at: "2026-12-16T12:59:27Z"
frictionId: FRIC-4
status: "accepted"
impact: detour
kind: tooling
origin: "mori://shinzui/mondo"
affects: "mori://shinzui/keiro/packages/keiro-dsl"
affectedVersion: "0.28.0.0"
plan: "docs/plans/2-stand-up-the-runtime-walking-skeleton-with-one-instrument-command-end-to-end.md"
workaround: "Add the missing direct dependency in the curated Cabal stanza while retaining the generated source bytes."
resolution: "The curated Cabal stanza declares containers and the generated source remains byte-stable."
amended:
  - by: "codex-cli/gpt-6.2-sol"
    at: "2026-12-16T15:44:11Z"
    change: "Keep the explicit direct dependency in Mondo."
---
# The generated behavior module requires containers outside the Cabal fragment

## Attempted

Folded the emitted Cabal fragment into mondo-core and compiled its generated modules.

## Encountered

GHC-87110: Data.Map.Strict is a member of hidden package containers-0.7.

## Workaround

Add the missing direct dependency in the curated Cabal stanza while retaining the generated source bytes.
