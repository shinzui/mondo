---
type: Architecture Decision Record
title: Exchange limiter usage between public replicas
description: Public replicas can share recent rate usage through PostgreSQL while each request remains subject to an in-memory admission check.
docId: ADR-32
status: Accepted
date: 2026-12-20
generated:
  by: codex-cli/gpt-6.2-sol
  at: 2026-12-20T04:14:57Z
originatingPlan: docs/plans/15-share-the-public-rate-limiter-s-usage-between-replicas.md
---

# Exchange limiter usage between public replicas

## Context

Every public process serves forms under a restricted role and limits requests
before any database lookup. With several processes, independent token buckets give
each process the full allowance. The daily intake cap already applies across
processes in the append transaction. [ADR-22](22-serve-visitors-from-a-separate-process-under-a-restricted-role.md)
and [ADR-24](24-cap-a-public-instruments-daily-intake-and-announce-the-full-cap.md)

## Decision

Keep rate admission local to the request. The `RateExchange` effect publishes
admitted client, IPv6 /48, overflow and global spending and collects unseen peer
batches. PostgreSQL is the opt-in backend. The default is `none`, which starts
no exchange and preserves local client balances across UTC hours. The drop
memory belongs to each process.

Sharing uses a two-second exchange interval by default. Retries reuse one
immutable batch and ID for up to 60 seconds from its oldest spend. Receivers
debit fresh peer publications once while they are visible. Collection reads up to
16 batches per round and keeps up to 2048 delivered IDs until they expire.
Receiving balances can go below zero to repay peer spending as they refill.
Each publication is clamped, and the balance bottoms out at eight capacities
below zero.

The unlogged table holds short-lived counts and 16-byte keyed digests for
named buckets. The digest key comes from the current form token key and UTC
hour. The raw address, form identifier, token and answer stay out of the
exchange. Digests link usage within an hour, and a holder of the key can test
candidate addresses. Rows stop being collected after 60 seconds and are eligible
for deletion after two minutes. Actual removal depends on a running worker or
exchanger, successful cleanup and backlog. The public role may read the batches,
insert validated payloads with a database-set timestamp and delete only eligible
rows. It has no UPDATE or TRUNCATE right on this table.

## Consequences

With healthy delivery an admission can take nearly two intervals plus exchange
time to reach a peer. A burst can spend several replicas' budgets before delivery.
Longer intervals, capped debt, backlogs, hourly rotation, restarts or outages can
lose accounting. During a database outage, requests still use their in-memory
balances. The opt-in submission rate is a fleet target. The daily cap continues
to give a strict admission limit.

In a controlled ten-minute test, three independent replicas admitted 195
submissions from one client and 36000 in a separate global-load run with fresh
clients. With exchange every two seconds, those runs admitted 66 and 12000.
At 30 seconds the global run admitted 25920. The test visited replicas in order
each second and exchanged just before each replica's requests on exchange
seconds. These measurements apply to that schedule and timely delivery.

A compromised publisher can produce repeated false usage that keeps peers
refusing a named client, a network or all submissions. The debt floor bounds
recovery time after the last debit. The next independent review before first
exposure covers this risk and the exchange's privacy boundary.
[ADR-28](28-confine-the-public-role-per-row-and-accept-the-residual-boundary-risks.md)
