---
type: Architecture Decision Record
title: Confine the public role per row and accept the residual boundary risks
description: Row-level policies confine the public role's response and rate-usage writes, and the public process remembers dropped submissions to answer replays consistently.
docId: ADR-28
status: Accepted
date: 2026-12-17
generated:
  by: codex-cli/gpt-6.2-sol
  at: 2026-12-20T04:14:57Z
originatingPlan: docs/plans/14-close-the-boundary-review-findings-before-first-exposure.md
---

# Confine the public role per row and accept the residual boundary risks

## Context

[ADR-22](22-serve-visitors-from-a-separate-process-under-a-restricted-role.md)
runs `mondo-public` under its own database role so that a compromised public
process cannot reach answers, identities or other instruments. The first
boundary review
([REV-1](../reviews/1-boundary-review-of-the-public-endpoint-before-first-exposure.md))
tested that role directly. Table grants alone let it rewrite any event
stream's version or deletion mark, append any event type to any stream, move
`$all` by any amount, rewrite timers and outbox rows, delete unexpired
receipts and read every instrument's definition.

The review also found that a dropped submission answered as received, while
a replay of the same token with other answers still went through to the
checks. A retry could tell a drop from an acceptance, which
[ADR-23](23-check-public-submissions-for-automation-without-a-third-party.md)
forbids.

## Decision

`mondo-migrations/public-grants.sql` confines the public role per row, with
row-level security, column grants and one trigger:

- On `kiroku.streams` it may insert only streams in the `response` category,
  read only those and `$all`, and update only `stream_version`, of `$all`
  only. A trigger refuses an update by the public role that moves `$all` by
  anything but one.
- On `kiroku.events` it may insert only `VisitorResponseSubmitted`.
- On `kiroku.stream_events` it may insert only the two links of the stream
  it created in the same statement: the event at version 1 of that stream,
  and the same event in `$all` under the `response` category. The policy
  compares the original stream with `currval` of the stream sequence, so a
  session that created no stream can link nothing.
- On `keiro_timers` and `keiro_outbox` it may insert and read, and update
  nothing.
- On `mondo.command_receipts` it may delete only expired receipts.
- It reads `instrument_state`, revisions and question domains only for
  instruments whose public access is on.
- On `mondo.public_rate_usage` it may read batches, insert valid payloads under a
  database-set publication time and delete rows at least two minutes old.
  [ADR-32](32-exchange-limiter-usage-between-public-replicas.md)

The public process keeps, for each dropped submission, its token's key and
a fingerprint of its answers until the token could no longer be accepted.
A later submission under the same key is answered as a replay would be:
received for the same answers, `409 request_key_conflict` for others. A
drop is held until a latency drawn from recent acceptances has passed, and
its replay until one drawn from recent replays. The memory holds at most
100,000 keys.

The limiter also counts an IPv6 client's /48 in a bucket of four clients'
allowance. `X-Forwarded-For` is read from the right, and nothing past the
first untrusted hop is read. Found instruments and unverified identifiers
each have their own budget of 1,000 in the intake counters, so invented
identifiers cannot displace a real form's counts. A chunked body over the
limit is refused with `413` before any route reads it.
`MONDO_PUBLIC_HTTP_HOST` binds the listener to one address.

These risks are accepted:

- **Timing of an unknown identifier.** An unknown instrument answers about
  10 µs faster than a private one over loopback. A single sample classifies
  correctly 61% of the time. Identifiers are 128-bit and random, so the
  signal confirms only identifiers the caller already holds.
- **Forged `Origin` on plain posts.** A non-browser client can name an
  allowed origin and send its own `Idempotency-Key`. Plain posts are off by
  default, and the README tells owners what they give up.
- **Many addresses together.** No per-process limit can tell a distributed
  sender from many visitors. Many addresses can use up the process-wide
  submission rate or the fleet target with usage sharing enabled. The README
  asks for a per-network limit at the proxy.
- **A compromised public process** can still do what a submission does: add
  visitor responses to open instruments up to their caps, inflate a day's
  accepted count (which fills the cap the same way), advance `$all` by one
  per update without a linked event, and insert event rows that no stream
  links. None of these reveals data or reaches a private instrument. The
  intake count is not guarded by a trigger, because forged submissions
  would fill the cap anyway.
- **Timing of a drop.** A drop waits for a sampled acceptance latency on
  top of its own work, so it runs slightly slower: over loopback, a median
  of 9 ms against 7 ms in 20 samples each, with overlapping ranges.
- **A full drop memory.** Past 100,000 remembered drops, a new drop is not
  remembered, and its replay goes through the checks.
- **Operator tokens.** A token with `operator: true` can discard on every
  instrument, as it can already erase. The README asks that the flag be set
  only on the operator's token.

## Consequences

`public-grants.sql` must be applied again after every upgrade, as before. A
change to how Kiroku appends a new stream, such as linking at another
version or in more statements, must change these policies in the same
release. `mondo-server-public-role` tests each refusal against a real
database.

The drop memory lives in one process. Behind several replicas, a replay that
reaches another replica goes through the checks. Route by client, or accept
it as the same signal a restart gives.

The intake counters can now hold 2,000 identifiers in one interval, 1,000 of
each kind, instead of the 1,000 in
[ADR-24](24-cap-a-public-instruments-daily-intake-and-announce-the-full-cap.md).

A second boundary review by another model is required before the endpoint is
exposed. It must also cover the short-lived pseudonyms and a compromised
publisher's ability to send false spends repeatedly and keep peers refusing a
client, network or all submissions. The debt floor limits recovery time after
the last debit. [ADR-32](32-exchange-limiter-usage-between-public-replicas.md)
