---
type: Architecture Decision Record
title: Pin the runtime cohort to published releases
description: Mondo resolves its runtime and the Keiro DSL on GHC 9.12.4 against one verified Hackage snapshot.
docId: ADR-2
status: Superseded
supersededBy: ADR-5
date: 2026-12-16
generated:
  by: codex-cli/gpt-6.2-sol
  at: 2026-12-16T12:41:07Z
timestamp: 2026-12-16T13:00:12Z
originatingPlan: docs/plans/1-bootstrap-the-mondo-repository-on-the-keiro-six-package-seed.md
---

# Pin the runtime cohort to published releases

## Context

Mondo compiles DSL output together with Keiro, Kiroku and Keiki. The
published DSL must generate Language 6 for the compiled runtime cohort.
An unbounded generator can change the generated Haskell independently of
the libraries, and a checkout-local package cannot be solved by a fresh clone.
The release-only precedent is `mori://shinzui/jinmyaku/okf/adrs/concepts/ADR-1`.

## Decision

Use GHC 9.12.4 with Hackage index-state `2026-12-12T22:08:53Z`.
Record exact cohort constraints in `cabal.project` and install the generator
from Hackage with the same compiler and snapshot. An ADR superseding this one
is required when changing the cohort. Runtime dependencies come from published
releases.

| Packages | Version |
| --- | --- |
| keiro, keiro-core, keiro-dsl, keiro-migrations, keiro-test-support | 0.28.0.0 |
| kiroku-store | 0.13.0.2 |
| kiroku-store-migrations | 0.7.3.0 |
| keiki, keiki-codec-json | 0.9.1.0 |
| pg-migrate, pg-migrate-cli | 1.2.0.0 |
| shibuya-core | 0.13.0.1 |
| settei | 0.3.0.0 |
| servant-health | 0.1.0.0 |
| openapi-hs | 5.0.0 |
| servant-openapi-hs | 5.1.0 |
| relay-pagination, relay-pagination-servant, relay-pagination-hasql, relay-pagination-conformance | 0.2.0.0 |
| ephemeral-pg | 0.3.1.0 |

## Evidence

Hackage preferred versions confirmed the cohort on 2026-12-16. The Keiro
0.28 release is tagged upstream in `mori://shinzui/keiro`. The Hackage
index recorded its DSL upload at `2026-12-12T22:08:53Z`. A scratch package with
exact dependencies on all 21 packages failed to solve one second earlier,
when the index still offered only `keiro-dsl` 0.27.0.0 and older. Cabal solved
the scratch package at the chosen timestamp and resolved all six workspace
packages with the same compiler and snapshot.
