---
type: Architecture Decision Record
title: Identify instruments and commands in separate domains
description: Each instrument owns one Keiro stream and a UUIDv7 TypeID distinct from its commands.
docId: ADR-4
status: Accepted
date: 2026-12-16
generated:
  by: codex-cli/gpt-6.2-sol
  at: 2026-12-16T12:52:07Z
timestamp: 2026-12-16T12:52:07Z
originatingPlan: docs/plans/2-stand-up-the-runtime-walking-skeleton-with-one-instrument-command-end-to-end.md
---

# Identify instruments and commands in separate domains

## Context

The [bounded-context decision](mondo-bounded-context.md) gives each instrument
its own history. Commands need an independent identity for tracing and retry
recovery. Subject references are supplied by the identity port.

## Decision

Use the Instrument stream category and a generated UUIDv7 TypeID with prefix
`instrument` for its entity key. Use prefix `command` for Mondo-allocated
command identities. The DSL owns both ID parsers and rejects invalid identity
texts at current input and event decoding. The standalone deployment contains
one organization, so the stream needs no tenant segment.

Creation appends `InstrumentCreated` once. The event identifies the owner and
the drafting actor separately. Wrong identity policies and a second create in
the same stream are silent typed rejections. Request retries use a distinct
caller-scoped key at the HTTP boundary. That key coordinates concurrent
requests before they can publish a second instrument.
