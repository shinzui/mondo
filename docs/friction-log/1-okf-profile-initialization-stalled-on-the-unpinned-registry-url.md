---
type: Friction Entry
title: "OKF profile initialization stalled on the unpinned registry URL"
description: "OKF could not evaluate the unpinned profile registry URL, so bootstrap used the release’s published Dhall hash."
generated:
  by: "codex-cli/gpt-6.2-sol"
  at: "2026-12-16T12:38:02Z"
frictionId: FRIC-1
status: "accepted"
impact: detour
kind: tooling
origin: "mori://shinzui/mondo"
affects: "mori://shinzui/okf"
plan: "docs/plans/1-bootstrap-the-mondo-repository-on-the-keiro-six-package-seed.md"
workaround: "Passed the release URL and published semantic hash as one Dhall registry expression."
resolution: "The portable descriptors retain the published release hash, and validation works with the pinned import."
amended:
  - by: "codex-cli/gpt-6.2-sol"
    at: "2026-12-16T12:43:17Z"
    change: "Keep the published semantic hash in both profile descriptors."
---
# OKF profile initialization stalled on the unpinned registry URL

## Attempted

Previewed documentation.architectureDecisions with okf profile init and the v0.23.0 registry URL.

## Encountered

The registry evaluation failed unexpectedly, although curl fetched the same release URL.

## Workaround

Passed the release URL and published semantic hash as one Dhall registry expression.
