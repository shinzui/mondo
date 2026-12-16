---
type: Architecture Decision Record
title: Authorize instrument operations by ownership
description: Mondo authorizes instrument operations against the owner supplied by the command authority.
docId: ADR-8
status: Accepted
date: 2026-12-16
generated:
  by: codex-cli/gpt-6.2-sol
  at: 2026-12-16T13:31:00Z
timestamp: 2026-12-16T13:31:00Z
originatingPlan: docs/plans/2-stand-up-the-runtime-walking-skeleton-with-one-instrument-command-end-to-end.md
---

# Authorize instrument operations by ownership

The authenticated subject acts as itself or as the person named in its
verified delegation. The owner can draft, publish, ask, and read results.
Publication requires a person. Agents can draft for a delegated owner.

Operators can perform explicitly designated service operations.
Ordinary instrument access still uses the owner check. Instrument reads
use the same 404 response for a missing instrument and for a different owner.
