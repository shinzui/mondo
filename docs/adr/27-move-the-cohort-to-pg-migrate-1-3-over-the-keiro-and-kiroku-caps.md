---
type: Architecture Decision Record
title: Move the cohort to pg-migrate 1.3 over the Keiro and Kiroku caps
description: Mondo pins pg-migrate 1.3.0.0 at a later Hackage snapshot and lets the released Keiro and Kiroku migration packages, which cap pg-migrate at 1.2, build against it through allow-newer.
docId: ADR-27
status: Accepted
date: 2026-12-17
generated:
  by: claude-code/claude-opus-5-5
  at: "2026-12-17T14:50:34Z"
timestamp: "2026-12-17T14:50:34Z"
supersedes: ADR-5
---

# Move the cohort to pg-migrate 1.3 over the Keiro and Kiroku caps

## Context

Creating a migration in Mondo cost a rename and a manifest edit, and the
next command, `--help` included, failed with `InvalidSql EmptySql` and no
file name (`mori://shinzui/mondo/okf/friction-log/concepts/FRIC-7`).
pg-migrate 1.3.0.0 delivers the requested fix
(`mori://shinzui/pg-migrate/okf/improvement-requests/concepts/IR-1`): `new`
infers `NNNN-<slug>.sql` from its description, an invalid embedded migration
is reported with its component and name, and an application can parse with
`migrationCommandParserWithoutPlan` and dispatch with
`runMigrationCommandWith`, so `--help`, `check` and `new` run without
the application's plan.

The released `keiro-migrations` 0.28.0.0, `keiro-test-support` 0.28.0.0 and
`kiroku-store-migrations` 0.7.3.0 declare `^>=1.2.0.0` on every
pg-migrate package they use, on Hackage and in the source of
`mori://shinzui/keiro` and `mori://shinzui/kiroku`.

## Decision

Keep the compiler and every constraint from
[ADR-5](5-pin-the-effectful-2-7-runtime-cohort.md) except pg-migrate. Move
the Hackage index-state to `2026-12-17T14:20:14Z`, the upload of the last
pg-migrate 1.3.0.0 package, and pin `pg-migrate`, `pg-migrate-cli`,
`pg-migrate-embed` and `pg-migrate-import-codd` to 1.3.0.0. Admit
pg-migrate 1.3 for the three capped packages with a scoped `allow-newer`
in `cabal.project`, naming each package and pg-migrate dependency rather
than relaxing all bounds. Mondo's own packages require `^>=1.3.0.0`.

Remove the `allow-newer` block when Keiro and Kiroku releases admit
pg-migrate 1.3, or when Hackage revisions of the pinned releases do. That
change needs no new ADR unless the pinned versions move.

## Evidence

The 1.3.0.0 changelog limits the breaking change to the `Generic`
representation of `DefinitionError`; `InvalidSql` stays a constructor and
pattern. Keiro and Kiroku compiled unchanged against 1.3.0.0. The only other
resolved versions that moved with the snapshot were `network` 3.2.16.0 to
3.2.17.0 and `time-manager` 0.5.2 to 0.5.3. Every workspace package built
and all 17 test suites passed on the new cohort. `scripts/install-keiro-dsl`
reinstalled `keiro-dsl` 0.28.0.0 at the new snapshot, and `just keiro-check`
passed. With one migration holding only
its description, `mondo-migrate` created the next migration as
`0022-second-one.sql`, answered `new --help`, passed `check`, and failed
`plan` with `mondo/0021-check-fric-7-slugged-names: InvalidSql EmptySql`.
