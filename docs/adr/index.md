---
okf_version: "0.2"
---

# Files

- [profile.dhall](profile.dhall)

# Architecture Decision Record

- [Pin the runtime cohort to published releases](2-pin-the-runtime-cohort-to-published-releases.md) - Mondo resolves its runtime and the Keiro DSL on GHC 9.12.4 against one verified Hackage snapshot.
- [Keep Mondo packages free of Kikan bindings](3-keep-mondo-packages-free-of-kikan-bindings.md) - Mondo owns its service ports and checks the six packages for Kikan service dependencies.
- [Keep structured questioning in one Mondo bounded context](mondo-bounded-context.md) - Instrument, Invitation and Response own separate invariants inside one service and one database.
