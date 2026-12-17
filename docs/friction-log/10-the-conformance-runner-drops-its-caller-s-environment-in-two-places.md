---
type: Friction Entry
title: "The conformance runner drops its caller's environment in two places"
description: "scripts/http-conformance unsets every MONDO_ variable and hinagata's db with starts the leased runner with a filtered environment, so an opt-in setting for tests/api/run-instruments silently never arrives."
generated:
  by: "claude-code/claude-opus-5-5"
  at: "2026-12-17T03:25:03Z"
frictionId: FRIC-10
status: "resolved"
impact: detour
kind: tooling
origin: "mori://shinzui/mondo"
affects: "mori://shinzui/mondo"
affectedVersion: "unreleased"
plan: "docs/plans/11-serve-the-embeddable-html-form-and-accept-plain-form-posts.md"
workaround: "Capture MONDO_BROWSER before the unset loop and write it to $scratch/browser, which the runner reads from its second argument."
tags:
  - "conformance"
resolution: "scripts/http-conformance now captures MONDO_BROWSER before clearing the environment and passes it through the scratch directory, with comments at both ends saying the leased command inherits nothing."
amended:
  - by: "claude-code/claude-opus-5-5"
    at: "2026-12-17T03:25:36Z"
    change: "Status set to resolved."
---
# The conformance runner drops its caller's environment in two places

## Attempted

MONDO_BROWSER=<chrome> nix develop -c ./scripts/http-conformance, with run-instruments running the browser check when MONDO_BROWSER is set

## Encountered

Conformance passed twice with no browser-check.json: the variable was first unset by the script's own loop over ${!MONDO_@}, then, once captured, not passed by hinagata to the leased command. Nothing reports a skipped opt-in.

## Workaround

Capture MONDO_BROWSER before the unset loop and write it to $scratch/browser, which the runner reads from its second argument.
