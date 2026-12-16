---
okf_version: "0.2"
---

# Files

- [profile.dhall](profile.dhall)

# Architecture Decision Record

- [Pin the runtime cohort to published releases](2-pin-the-runtime-cohort-to-published-releases.md) - Mondo resolves its runtime and the Keiro DSL on GHC 9.12.4 against one verified Hackage snapshot.
- [Keep Mondo packages free of Kikan bindings](3-keep-mondo-packages-free-of-kikan-bindings.md) - Mondo owns its service ports and checks the six packages for Kikan service dependencies.
- [Identify instruments and commands in separate domains](4-identify-instruments-and-commands-in-separate-domains.md) - Each instrument owns one Keiro stream and a UUIDv7 TypeID distinct from its commands.
- [Pin the Effectful 2.7 runtime cohort](5-pin-the-effectful-2-7-runtime-cohort.md) - Keiro 0.28.0.0 builds with Effectful 2.7 within the verified Hackage snapshot.
- [Separate instrument authority and query projections](6-separate-instrument-authority-and-query-projections.md) - Instrument command authority and the query view have distinct projection owners and rebuild groups.
- [Keep structured questioning in one Mondo bounded context](mondo-bounded-context.md) - Instrument, Invitation and Response own separate invariants inside one service and one database.
