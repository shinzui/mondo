---
type: Friction Entry
title: "Creating a migration yields an unnamed file that breaks the migrate CLI"
description: "The pg-migrate new command writes NNNN.sql without the description slug and the next CLI call, even --help, fails on the comment-only file, so each new migration needs a manual rename and manifest edit."
generated:
  by: "claude-code/claude-opus-5-5"
  at: "2026-12-17T00:14:01Z"
frictionId: FRIC-7
status: "resolved"
impact: nuisance
kind: tooling
origin: "mori://shinzui/mondo"
affects: "mori://shinzui/pg-migrate"
affectedVersion: "1.2.0.0"
plan: "docs/plans/8-accept-one-visitor-submission-as-one-response-on-a-public-instrument.md"
workaround: "Renamed the file to the slugged name, edited the manifest, and wrote the SQL before calling the CLI again"
promotedTo: "mori://shinzui/pg-migrate/okf/improvement-requests/concepts/IR-1"
resolution: "pg-migrate 1.3.0.0 infers NNNN-<slug>.sql from the description, names the migration in an invalid-SQL error, and lets mondo-migrate parse and run new without the plan. Mondo adopted it under ADR-27 and dropped its local workarounds."
amended:
  - by: "claude-code/claude-opus-5-5"
    at: "2026-12-17T13:34:54Z"
    change: "Promoted to pg-migrate IR-1. Locally, just new-migration now derives --name from the description, and mondo-migrate parses before resolving Mondo's component and names an invalid migration file."
  - by: "claude-code/claude-opus-5-5"
    at: "2026-12-17T14:50:41Z"
    change: "Resolved by adopting pg-migrate 1.3.0.0 under ADR-27."
---
# Creating a migration yields an unnamed file that breaks the migrate CLI

## Attempted

just new-migration "add public access and visitor responses"

## Encountered

Created mondo-migrations/migrations/application/0016.sql; mondo-migrate new --help then failed with InvalidSql EmptySql

```text
user error (InvalidSql EmptySql)
```

## Workaround

Renamed the file to the slugged name, edited the manifest, and wrote the SQL before calling the CLI again
