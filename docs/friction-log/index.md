---
okf_version: "0.2"
---

# Files

- [profile.dhall](profile.dhall)

# Friction Entry

- [OKF profile initialization stalled on the unpinned registry URL](1-okf-profile-initialization-stalled-on-the-unpinned-registry-url.md) - OKF could not evaluate the unpinned profile registry URL, so bootstrap used the release’s published Dhall hash.
- [The conformance runner drops its caller's environment in two places](10-the-conformance-runner-drops-its-caller-s-environment-in-two-places.md) - scripts/http-conformance unsets every MONDO_ variable and hinagata's db with starts the leased runner with a filtered environment, so an opt-in setting for tests/api/run-instruments silently never arrives.
- [The ADR authoring guide calls for legacy timestamp metadata](11-the-adr-authoring-guide-calls-for-legacy-timestamp-metadata.md) - The ADR guide called for a timestamp in a bundle whose OKF profile instead requires generated metadata.
- [The HTTP conformance worker hung during shutdown](12-the-http-conformance-worker-hung-during-shutdown.md) - The fixture runner waited more than two minutes for the worker process after signaling it at the response-phase boundary.
- [The seeded module directive duplicates the Haskell namespace at first scaffold](2-the-seeded-module-directive-duplicates-the-haskell-namespace-at-first-scaffold.md) - The base Keiro seed combines an explicit module root with the same context name, producing Mondo.Mondo.* when a real aggregate is added.
- [Keiro 0.28 selects an Effectful release it cannot build against](3-keiro-0-28-selects-an-effectful-release-it-cannot-build-against.md) - The cohort solved with effectful-core 2.6.1.0 under Keiro’s published bounds, then the Keiro runtime failed to compile its workflow recorder.
- [The generated behavior module requires containers outside the Cabal fragment](4-the-generated-behavior-module-requires-containers-outside-the-cabal-fragment.md) - The Keiro DSL 0.28 scaffold imports Data.Map.Strict for behavioral conformance while its Cabal fragment omits containers.
- [A structural type cannot co-locate its binding in the checked workspace](5-a-structural-type-cannot-co-locate-its-binding-in-the-checked-workspace.md) - Keiro 0.28 raises HaskellSelfImport during check when the optional deadline type and binding share a module.
- [DSL check misses invalid projection dependency order](6-dsl-check-misses-invalid-projection-dependency-order.md) - The checked workspace and scaffolder accepted a rebuild order rejected by the generated runtime catalogue during conformance.
- [Creating a migration yields an unnamed file that breaks the migrate CLI](7-creating-a-migration-yields-an-unnamed-file-that-breaks-the-migrate-cli.md) - The pg-migrate new command writes NNNN.sql without the description slug and the next CLI call, even --help, fails on the comment-only file, so each new migration needs a manual rename and manifest edit.
- [The worker runner silently skips removal without a destructive connection](8-the-worker-runner-silently-skips-removal-without-a-destructive-connection.md) - runWorkers starts no removal worker unless MONDO_REMOVAL_DATABASE_URL is set and says nothing, so a worker test waiting on removal timed out with no sign of why.
- [A failed guarded Response command reports no cause](9-a-failed-guarded-response-command-reports-no-cause.md) - Mondo.Response.Command.runResponseCommand turns every store or command failure into ResponseUnavailable without logging it, so a missing database privilege surfaced only as VisitorDependencyUnavailable and cost a temporary-instrumentation detour.
