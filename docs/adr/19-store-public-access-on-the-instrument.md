---
type: Architecture Decision Record
title: Store public access on the instrument
description: Public access is one versioned settings value on the Instrument aggregate, changed only by a person who owns it.
docId: ADR-19
status: Proposed
date: 2026-12-16
generated:
  by: claude-code/claude-opus-5-5
  at: 2026-12-17T00:45:04Z
timestamp: 2026-12-20T00:21:40Z
originatingPlan: docs/plans/8-accept-one-visitor-submission-as-one-response-on-a-public-instrument.md
---

# Store public access on the instrument

## Context

A public instrument accepts submissions from callers with no identity, so the
decision to expose it must be as durable and as auditable as publication. The
public endpoint also needs one consistent snapshot of the form and of the
settings it was checked against.

## Decision

Public access is one opaque value, `PublicAccess`, carried by the Instrument
command `SetPublicAccess` and the event `PublicAccessSet`. It holds whether
access is enabled, the allowed origins, whether a plain HTML post is accepted,
whether the proof-of-work check runs, the daily cap and an optional success
URL. Its JSON codec is versioned, and a field absent from a stored document
takes its version-one default, so history replays unchanged.

The value is stored in `mondo.instrument_state.public_access` by the inline
authority writer. A null column means access was never set and reads as
disabled. Only a person who owns the instrument may set it, while it is a
draft or open; an agent acting for the owner may read it. Origins are parsed
and normalized before the command is built: https for any host, http only for
loopback hosts, no path, wildcard or credentials. The success URL must be https
and belong to an allowed origin. The daily cap is bounded by
`MONDO_LIMIT_PUBLIC_DAILY_CAP_MAXIMUM`.

## Consequences

Turning access off, changing origins or publishing a new revision changes the
authority row that the visitor append guard rechecks, so a submission checked
against older settings cannot commit.

Mondo has no deployment or live data yet. The planned
[form language](../plans/18-serve-the-form-s-fixed-wording-in-the-owner-s-chosen-language.md)
belongs to the initial version-one codec. An omitted language means English
regardless of the public process's language. After the first release, changing
the shape of `PublicAccess` requires a codec version change and must keep
older documents decodable.

## Status note

Implemented and tested under the originating plan, where the rule that only a
person may set public access, and that it may change while open, is recorded
as provisional. Accept this record once the owner confirms that rule.
