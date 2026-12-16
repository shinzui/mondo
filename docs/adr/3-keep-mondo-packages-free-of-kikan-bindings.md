---
type: Architecture Decision Record
title: Keep Mondo packages free of Kikan bindings
description: Mondo owns its service ports and checks the six packages for Kikan service dependencies.
docId: ADR-3
status: Accepted
date: 2026-12-16
generated:
  by: codex-cli/gpt-6.2-sol
  at: 2026-12-16T12:41:07Z
timestamp: 2026-12-16T12:41:07Z
originatingPlan: docs/plans/1-bootstrap-the-mondo-repository-on-the-keiro-six-package-seed.md
---

# Keep Mondo packages free of Kikan bindings

## Context

The standalone service runs independently of Kikan. Section 14 of the
[specification](../initial-spec.md) gives Mondo the identity, authorization,
audience, delivery, facts and erasure ports. A later platform binding can
supply the concrete services. The boundary precedent is
`mori://shinzui/jinmyaku/okf/adrs/concepts/ADR-8`.

## Decision

The six Mondo packages may depend on runtime libraries such as Keiro, Keiki,
and Kiroku. A Kikan service or client dependency belongs in a future binding
package. `just ports-boundary-check` parses declared dependencies in every
Cabal component, including conditional branches and common stanzas. It also
checks the six-package graph and the resolved production closure.

Core and migrations each compile independently of other Mondo libraries.
API uses core; client uses API; workers use core; server uses core and API.
Test suites may use `mondo-migrations:test-support`. The server and worker
executables may import the migration plan to pass it into bootstrap.
