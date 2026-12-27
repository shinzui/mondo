# Bundle Update Log

## 2026-12-27

* **Update**: FRIC-12 accepted: Keep the observed shutdown stall with its recovery for future conformance runs.

* **Addition**: FRIC-12 records slowdown tooling friction with mori://shinzui/mondo: The HTTP conformance worker hung during shutdown

## 2026-12-20

* **Update**: FRIC-11 resolved: Corrected the ADR workflow guidance and validated the updated decision records.

* **Addition**: FRIC-11 records detour documentation friction with mori://shinzui/mondo: The ADR authoring guide calls for legacy timestamp metadata

## 2026-12-17

* **Update**: FRIC-7 resolved: pg-migrate 1.3.0.0 delivered IR-1 and Mondo adopted it under ADR-27.


* **Update**: FRIC-7 promoted to mori://shinzui/pg-migrate/okf/improvement-requests/concepts/IR-1; Mondo works around it by deriving `--name` in `just new-migration` and parsing before resolving its own migrations.


* **Update**: FRIC-10 resolved: Status set to resolved.


* **Addition**: FRIC-10 records detour tooling friction with mori://shinzui/mondo: The conformance runner drops its caller's environment in two places


* **Addition**: FRIC-9 records detour interface friction with mori://shinzui/mondo/packages/mondo-core: A failed guarded Response command reports no cause


* **Update**: FRIC-8 resolved: Resolved by logging the disabled removal worker; the silent no-op was the cost.


* **Addition**: FRIC-8 records slowdown interface friction with mori://shinzui/mondo: The worker runner silently skips removal without a destructive connection

* **Addition**: FRIC-7 records nuisance tooling friction with mori://shinzui/pg-migrate: Creating a migration yields an unnamed file that breaks the migrate CLI

## 2026-12-16

* **Update**: FRIC-6 accepted: Verified the corrected order in conformance and exercised the foreign key across an Invitation authority rebuild.


* **Addition**: FRIC-6 records slowdown tooling friction with mori://shinzui/keiro/packages/keiro-dsl: DSL check misses invalid projection dependency order


* **Update**: FRIC-5 accepted: Continued with the released compiler after verifying generation and conformance with a separate binding module.


* **Addition**: FRIC-5 records detour tooling friction with mori://shinzui/keiro/packages/keiro-dsl: A structural type cannot co-locate its binding in the checked workspace


* **Update**: FRIC-4 accepted: Keep the explicit direct dependency in Mondo.


* **Update**: FRIC-3 accepted: Use the published runtime cohort that passes the build.


* **Update**: FRIC-2 accepted: Keep the verified context-derived module root in Mondo.


* **Addition**: FRIC-4 records detour tooling friction with mori://shinzui/keiro/packages/keiro-dsl: The generated behavior module requires containers outside the Cabal fragment


* **Addition**: FRIC-3 records detour tooling friction with mori://shinzui/keiro/packages/keiro: Keiro 0.28 selects an Effectful release it cannot build against


* **Addition**: FRIC-2 records detour tooling friction with mori://shinzui/seihou-modules/seihou/modules/haskell-keiro-project: The seeded module directive duplicates the Haskell namespace at first scaffold


* **Update**: FRIC-1 accepted: Keep the published semantic hash in both profile descriptors.


* **Addition**: FRIC-1 records detour tooling friction with mori://shinzui/okf: OKF profile initialization stalled on the unpinned registry URL

* **Adoption**: Adopt the `friction-log` profile (`coordination.frictionLog`) from https://raw.githubusercontent.com/shinzui/okf-profiles/v0.23.0/package.dhall sha256:a3343fd47e2cc51907ae81ccaec2f3957e048e37545df7ecb0bcac8604d4cab0.
