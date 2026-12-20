---
type: Friction Entry
title: "The ADR authoring guide calls for legacy timestamp metadata"
description: "The ADR guide called for a timestamp in a bundle whose OKF profile instead requires generated metadata."
generated:
  by: "codex-cli/gpt-6.2-sol"
  at: "2026-12-20T04:14:56Z"
frictionId: FRIC-11
status: "resolved"
impact: detour
kind: documentation
origin: "mori://shinzui/mondo"
affects: "mori://shinzui/mondo"
plan: "docs/plans/15-share-the-public-rate-limiter-s-usage-between-replicas.md"
workaround: "Follow the existing OKF 0.2 records and use generated.by and generated.at."
resolution: "The checked-in ADR guide now describes OKF 0.2 generated metadata and defers to each bundle profile."
amended:
  - by: "codex-cli/gpt-6.2-sol"
    at: "2026-12-20T04:15:42Z"
    change: "Corrected the ADR workflow guidance and validated the updated decision records."
---
# The ADR authoring guide calls for legacy timestamp metadata

## Attempted

Added the new decision record with the timestamp specified by agents/skills/exec-plan/ADR.md and ran just okf-check.

## Encountered

Strict validation rejected the legacy timestamp and required generated metadata.

```text
legacy v0.1 field in a bundle declaring okf_version 0.2 or later: timestamp (use generated); missing profile-required field: generated
```

## Workaround

Follow the existing OKF 0.2 records and use generated.by and generated.at.
