---
type: Architecture Decision Record
title: Prevent visitor replays after removal
description: A spent visitor key blocks retries through the receipt window without retaining the removed response or its identifier.
docId: ADR-18
status: Accepted
date: 2026-12-16
generated:
  by: codex-cli/gpt-6.3-astra
  at: 2026-12-16T23:58:42Z
timestamp: 2026-12-17T00:45:04Z
originatingPlan: docs/masterplans/2-serve-landing-pages-public-instruments-behind-an-abuse-resistant-endpoint.md
---

# Prevent visitor replays after removal

## Context

[Receipts](9-store-accepted-command-receipts-with-the-append.md) recover the
first acceptance after a lost reply. [Removal](17-suppress-and-hard-delete-responses-from-a-worklist.md)
deletes receipts by response ID. An invited respondent still has a spent
[reservation](15-reserve-one-response-per-invitation.md). A visitor has no
reservation. Deleting the only record of a used key could let a retry recreate
a discarded response while its signed form token remains valid.

## Proposal

Scope a visitor key to its instrument and key source. Use an opaque keyed
digest for lookup so a supplied key or a key derived from plain form answers
cannot put raw data in the receipt. Keep lookup stable across replicas and
rotation for the entire retry window. Token validity must end before the
receipt expires.

During suppression, replace the recoverable receipt with a spent key in the
same transaction. Keep only the instrument scope, lookup digest, spent state
and original expiry as meaningful data. Clear the response and command
identifiers and answer fingerprint. A spent key conflicts with any retry.
It can never return a removed result or claim another acceptance. The usual
expiry sweep removes it. Discard and erasure leave the daily acceptance count
unchanged.

## Consequences

A new key can still create a new submission. This mechanism provides bounded
retry protection and cannot identify a person. The digest remains linkable
to a retry until expiry. Before accepting this proposal, demonstrate that
suppression wins against concurrent retries, the removal scan finds no
response data after replay, and expired keys disappear. Keep the invited
receipt and reservation rules unchanged.

## Evidence

`Mondo.Removal.dropReceipts` turns each visitor receipt whose resource is a
removal target into a spent key, in the suppression transaction and before the
delete by resource. It clears the resource, command, position, fingerprint and
fingerprint key, and keeps the actor kind, instrument scope, lookup digest,
operation, suppression and expiry. `queryReceipt` checks suppression before it
decodes the cleared columns, so a spent key is a conflict.

`mondo-workers-removal` demonstrates the conditions above. A visitor response
removed by its retention timer and another removed by the fallback scan
disappear from every read with workers paused. A retry with the original key
conflicts during suppression and after deletion, and creates no stream. A
rebuild while removal is pending and delayed redelivery write nothing back.
The spent keys disappear at expiry, and the scan of every `kiroku`, `keiro`
and `mondo` table then finds neither the answer, the email address nor either
response identifier.

Suppression wins against a concurrent retry by construction rather than by a
timed test: the receipt row is updated in place and is never absent within its
window, so a retry's claim always conflicts on the same key. A lookup that ran
before suppression can only return the original response's identifier; it
cannot append another response.
