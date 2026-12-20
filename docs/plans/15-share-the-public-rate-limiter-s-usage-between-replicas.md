---
id: 15
slug: share-the-public-rate-limiter-s-usage-between-replicas
title: "Share the public rate limiter's usage between replicas"
kind: exec-plan
created_at: 2026-12-19T23:49:13Z
intention: "intention_01ma8bb396eqsrcb3e8vbcq9ms"
provenance:
  created_by:
    model: "claude-fable-5-2"
    harness: "claude-code"
    at: 2026-12-19T23:49:13Z
  revisions:
    - model: "claude-fable-5-2"
      harness: "claude-code"
      at: 2026-12-20T00:13:15Z
      mode: "discuss"
      note: "Owner confirmed the provisional decisions; no milestone waits on one"
    - model: "gpt-6.3-astra"
      harness: "codex-cli"
      at: 2026-12-20T03:18:45Z
      mode: "update"
      note: "Plan for first use, isolate local mode, make retry and expiry explicit, and verify client and global limits with controlled tests."
    - model: "gpt-6.2-sol"
      harness: "codex-cli"
      at: 2026-12-20T04:06:20Z
      mode: "implement"
      note: "Implement and verify shared public rate accounting from the limiter through PostgreSQL and HTTP."
  reviews:
    - model: "gpt-6.3-astra"
      harness: "codex-cli"
      at: 2026-12-20T03:18:31Z
      verdict: "changes-requested"
      note: "The original plan overstates fleet guarantees, resets local budgets, can replay committed batches, and relies on ambiguous HTTP and cleanup checks."
---

# Share the public rate limiter's usage between replicas

This ExecPlan is a living document. The sections Progress, Surprises & Discoveries,
Decision Log, and Outcomes & Retrospective must be kept up to date as work proceeds.
If durable project context changes, update or create ADRs in docs/adr/ in the same change.
Record friction met while implementing in the friction-log bundle as it occurs (see FRICTION.md).


## Purpose / Big Picture

Mondo has no users or deployments yet. A single `mondo-public` process limits how fast a
visitor can read and submit forms. If three copies (replicas) serve the same database,
each currently grants its own allowance. One visitor could use all three, and together
the processes could send three times the intended submission rate to the database.

With `MONDO_PUBLIC_RATE_EXCHANGE=postgres`, replicas will periodically tell each other
what they admitted. Each still decides locally before any database lookup, even during
an outage. The client, IPv6 network and global submission rates become shared targets.
A burst can spend several replicas' allowances before the others learn about it.
Only the existing daily intake cap gives a strict, durable admission limit.

The limiter uses an `effectful` interface called `RateExchange`. Its implementations,
called interpreters, include a local mode (`none`, the default) and one that uses a
PostgreSQL table. A single process needs no exchange. Redis and Valkey are future work.

Run the HTTP check in Milestone 4. After six quick submissions from one address on A,
the seventh returns `429 rate_limited`. Once B has collected A's usage, B refuses the
same address on its first attempt while allowing a different one through to the route.
With sharing off, B allows both through.


## Progress

- [x] Milestone 1 (2026-12-19). The public suite passed controlled-clock checks for
      client, network and global debits, both overflow scopes, bounded drains, expiry,
      debt recovery and local allowance across the hour.
- [x] Milestone 2 (2026-12-19). The public suite passed settings, two-application,
      write failure, lost reply, retry expiry and metric checks. The ten-minute controls
      admitted 195 client and 36000 global submissions with independent limiters. Sharing
      every two seconds admitted 66 and 12000. The 30-second global run admitted 25920.
- [x] Milestone 3 (2026-12-19). Both public suites passed against migrated PostgreSQL,
      including duplicate retry, bounded reads, fixed hourly digest bytes, outage recovery
      and cleanup under restricted roles. The migration plan reports 22 Mondo migrations
      and the package boundary check passed.
- [x] Milestone 4 (2026-12-19). The standalone HTTP runner and `nix develop -c just check`
      passed. The final run started from a clean working tree. Replica B returned 404 for
      both clients in local mode and returned 429 for the exhausted client and 404 for the
      control in PostgreSQL mode. The telemetry scan passed and the README, specification
      and [ADR-32](../adr/32-exchange-limiter-usage-between-public-replicas.md) describe the
      behavior and its limits.


## Surprises & Discoveries

- Review, 2026-12-19. A consumer can poll just before its peer publishes, so even a
  healthy exchange can take almost two intervals from admission to debit. The original
  ten-minute test used one address at six submissions per minute and could never exercise
  the global bucket at twenty per second. A separate saturated test is needed.
- Review, 2026-12-19. A database commit can succeed while its reply is lost. Restoring
  those counts into a new batch would charge peers twice. A row number allocated on insert
  cannot identify that retry.
- Review, 2026-12-19. `just migration-plan` reports component counts. Before this work its
  Mondo line was `3. mondo depends=[keiro] migrations=21`. Check the manifest for filenames.


- Implementation, 2026-12-19. The OKF 0.2 ADR profile requires `generated.by`
  and `generated.at` for new records. The checked-in authoring guide still described
  the legacy `timestamp` field. Updated the guide and used the strict profile's fields
  for the ADR changes. See FRIC-11 in `docs/friction-log/`.
- Implementation, 2026-12-19. The full gate checks the exact application table list
  and requires each table in the removal registry. Registered rate usage as an
  exemption because the table has no response or respondent identifier and its
  age-based cleanup owns deletion.

## Decision Log

- Decision (owner, 2026-12-19): Share limiter usage through PostgreSQL, behind an
  `effectful` interface with the PostgreSQL exchange as one interpreter, selected by
  configuration, so that a Redis or Valkey interpreter can be added later.
  Rationale: The owner chose this when the plan was drafted. PostgreSQL adds no service to a
  deployment that the specification describes as Mondo and its database. The interface keeps
  the limiter independent of where usage travels.
  Date: 2026-12-19

- Decision (confirmed by the owner on 2026-12-19): Admission stays in memory. By
  default, sharing replicas exchange spending every two seconds in a background thread
  and subtract peer spending from their own buckets.
  Rationale: `mondo-server/public/Mondo/Public/RateLimit.hs` promises that a refusal costs
  no database work and is given while the database is unreachable, and
  `verifyDisconnected` in `mondo-server/test/PublicTest.hs` tests it. A lookup per request
  would break both and would put the database in front of a flood.
  Date: 2026-12-19

- Decision (confirmed by the owner on 2026-12-19): A shared row names a client only by
  a keyed digest. Derive its key from the form token key and the current UTC hour.
  Use an unlogged table and make rows eligible for deletion after two minutes.
  Rationale: `mondo-server/public/Mondo/Public/ClientKey.hs` keeps the address in memory.
  [ADR-23](../adr/23-check-public-submissions-for-automation-without-a-third-party.md)
  promises nothing is stored about who read a form. The owner accepted narrowing that
  promise for sharing. A digest is a temporary pseudonym. Equal values link activity
  within an hour, and anyone holding the secret can test candidate addresses. Rotation
  changes the identifier. It does not guarantee anonymity or physical erasure.
  Date: 2026-12-19

- Decision (confirmed by the owner on 2026-12-19): The default is `none`.
  Rationale: A single process gains nothing from polling or writing usage. Sharing
  introduces a privacy tradeoff, so enable it explicitly for a fleet.
  Date: 2026-12-19

- Decision (confirmed by the owner on 2026-12-19): When sharing is enabled,
  `public.rate.global-submissions-per-second` targets the fleet as a whole.
  Rationale: The README says this rate protects the database, and every replica writes to
  the same database.
  Date: 2026-12-19

- Decision: The drop memory is not shared, and no Redis interpreter is built.
  Rationale: The drop memory is what a replica remembers about submissions it silently
  discarded. [ADR-28](../adr/28-confine-the-public-role-per-row-and-accept-the-residual-boundary-risks.md)
  accepts that it lives in one process. Sharing it is a separate decision about storing
  answer fingerprints. A future Redis interpreter can use the same interface.
  Date: 2026-12-19

Revision 2026-12-19. The owner confirmed the timed exchange, the keyed hourly digest in
an unlogged table, the default of `none`, and the fleet-wide meaning of the global rate.

- Review decision (2026-12-19). Target a fresh installation. There are no existing users,
  deployed binaries or production rows to migrate. Keep the repository's numbered schema
  migration and role setup for new databases. Skip backfills, mixed-version operation and
  rollout procedures. Preserve the outstanding pre-exposure boundary review in
  `docs/roadmap.md`.
- Review decision (2026-12-19). Measure convergence under healthy, timely delivery and
  report the limits of that claim. The eight-capacity debt floor can discard legitimate
  spending. At twenty per second a peer can spend 600 tokens in a thirty-second interval,
  while a full receiving bucket can account for at most 180 before hitting the floor.
  Outages, backlog, overflow, hourly resets and restarts can also lose accounting.
  Keep the owner's asynchronous design and test the default interval explicitly.
  A review simulation of the Milestone 2 schedule admitted 12000 global submissions
  at two seconds and 25920 at thirty seconds. These are model results, pending
  verification against the implementation.
- Review decision (2026-12-19). Retry one immutable publication under the same identifier
  until it succeeds or expires. Keep new admissions separate so a retry cannot duplicate
  spending or overwrite newer work.


## Outcomes & Retrospective

PostgreSQL sharing is opt-in and admission stays in memory. Both public suites
passed, including an outage with a failed exchange followed by delivery of the same
pending publication after recovery. The clean-tree gate also passed migration and
removal inventory checks, strict OKF validation and the existing intake drill.

The final HTTP evidence is in `.artifacts/http-conformance/run.G5ghct/replicas-check.json`.
It records six 404 responses and then a 429 on A in each mode. B distinguished the modes
on its first POST after the exchange. The PostgreSQL run confirmed 16-byte digests and
the scan of logs, spans and metrics found none of the fixture addresses, secrets or
sampled digests. [ADR-32](../adr/32-exchange-limiter-usage-between-public-replicas.md)
records the measured convergence limits and the publisher risk for the pre-exposure review.

FRIC-11 in `docs/friction-log/` was resolved by updating the ADR guide to match the
repository's OKF 0.2 profile.


## Context and Orientation

Mondo is a Haskell service built with cabal inside `nix develop` from the repository root.
It has six packages. `mondo-public` is an executable of the package `mondo-server`, built
from the internal library `mondo-server:public-endpoint`, whose sources are under
`mondo-server/public/Mondo/Public/`. `scripts/check-ports-boundary.sh` keeps that library
from depending on the authenticated server, the workers or the client. The process connects
to PostgreSQL as its own narrow database role, which `mondo-migrations/public-grants.sql`
grants and confines.

The limiter in `mondo-server/public/Mondo/Public/RateLimit.hs` uses token buckets.
A bucket holds up to its capacity and refills at a steady rate. Admission requires
one token from each applicable bucket. A refusal spends none. Each client has a
bucket per class, submissions for POST and reads for other methods. An IPv6 client
also spends from its /48 network bucket, which holds four clients' allowance.
A submission also spends from a process-wide bucket. Once the map reaches
`public.rate.tracked-clients`, a missing key uses an overflow bucket shared by its
class and scope (client or network).

`takeRequest` updates shared memory atomically using Software Transactional Memory
(STM). The `rateLimit` middleware wraps the web application, checks each non-probe
request and returns `429 rate_limited` with `Retry-After` on refusal.
`mondo-server/public/Mondo/Public/App.hs` places the check after the body limit and
before the routes. Its `mkPublicAppWith` accepts a limiter with a controllable clock.

`mondo-server/public/Mondo/Public/ClientKey.hs` identifies a client by an IPv4 address,
the first 64 bits of an IPv6 address, or a fixed key for an unaddressed peer or an
unparseable forwarded hop. It trusts `X-Forwarded-For` only from configured proxies.

`mondo-server/public/Mondo/Public/Config.hs` uses `settei` to decode settings from
environment variables and validate them. `mondo-server/public/Mondo/Public/Boot.hs`
runs a background thread beside the listener. Every ten seconds `runFlusher` in
`mondo-server/public/Mondo/Public/Counters.hs` stores request counts through
`saveIntakeCounts`. Follow that thread's lifetime and metric setup for the exchanger.

Database statements are written with `hasql` and run through
`Mondo.Postgres.Runner.runStore config.store (runTransaction ...)`, where `config` is the
`AppConfig` of `mondo-core/src/Mondo/App/Config.hs`. `mergeIntakeCounts` in
`mondo-core/src/Mondo/Response/Intake.hs` shows how a batch is sent as arrays and unnested
in one statement, and `pruneIntakeCounts` beside it shows a bounded delete. The worker
process calls that delete once a minute from `sweep` in
`mondo-workers/src/Mondo/Workers/Registry.hs`.

For a model of the effect, see `mori://shinzui/kiroku/packages/kiroku-store`, module
`Kiroku.Store.Effect`. Its `Store` type describes operations as Haskell constructors.
`DispatchOf Store = Dynamic` lets a handler supplied with `interpret_` decide how to run
them. `cabal.project` already pins `effectful-core` 2.7.1.2. Reuse the existing cohort.

Migrations are numbered SQL files under `mondo-migrations/migrations/application/`, listed
in the `manifest` file beside them. At review the latest was `0021`. `just new-migration "<description>"`
creates the next file and its manifest line.

These decision records constrain the work.

- [ADR-22](../adr/22-serve-visitors-from-a-separate-process-under-a-restricted-role.md)
  runs the public process under a role that cannot read answers. Every statement this plan
  adds to that process needs a grant in `public-grants.sql` and a check in the cabal suite
  `mondo-server-public-role` (`mondo-server/test/PublicRoleTest.hs`).
- [ADR-23](../adr/23-check-public-submissions-for-automation-without-a-third-party.md)
  fixes the order of checks, with the rate limit before any lookup, and states that nothing
  is stored about who read a form. This plan narrows that statement and must amend it.
- [ADR-24](../adr/24-cap-a-public-instruments-daily-intake-and-announce-the-full-cap.md)
  keeps the daily cap in PostgreSQL in the append transaction. The cap already holds across
  replicas and is not touched here.
- [ADR-28](../adr/28-confine-the-public-role-per-row-and-accept-the-residual-boundary-risks.md)
  confines the public role per row and lists the accepted risks, among them that many
  addresses together can use up the process-wide rate and that the drop memory lives in one
  process. Milestone 4 documents the additional risk for review.
- [ADR-27](../adr/27-move-the-cohort-to-pg-migrate-1-3-over-the-keiro-and-kiroku-caps.md)
  moved the cohort to the `pg-migrate` release whose `new` command names the migration file.

No cross-repository decision record applies.

Usage counts local admissions by bucket and submissions across the process. A drain
takes a batch of pending usage out of memory for publication. An exchange publishes
a batch if available and collects peer batches. A debit subtracts collected usage from
a local balance. The balance can fall below zero, creating debt that refill pays off.


## Plan of Work

### Milestone 1: a limiter that records and accepts usage

In `mondo-server/public/Mondo/Public/RateLimit.hs`, keep `newLimiter` as the local
constructor. Add a sharing constructor for tests and later for startup. Keep the public
`takeRequest` argument a `ClientKey`. Internally use either a stable local key or a
shareable key (scope and digest). Local mode needs no hourly clock, digest or usage buffer.
Use the same admission logic for both. Preserve the health bypass, request ordering and
`Retry-After`. Resolve both IPv6 keys against the available slots together so one remaining
slot cannot grow the map past `trackedClients`.

Only in sharing mode, derive the hourly key with HMAC-SHA256 (a keyed digest), using
`settings.automation.keys.current` as the secret and the ASCII prefix
`mondo-rate-exchange-v1:` followed by the decimal whole UTC hours since the Unix epoch.
Use the first sixteen bytes of HMAC-SHA256 under that hourly key over a one-byte tag
(0 IPv4, 1 IPv6, 2 network, 3 unknown, 4 local) and the constructor's unsigned value
in big-endian order (four, eight, eight, zero or zero bytes respectively). Follow
`mondo-server/public/Mondo/Public/FormToken.hs`. Sample UTC once per request, use
`networkOf` for the second IPv6 digest and refill with the existing monotonic clock
(elapsed seconds unaffected by wall-clock changes). An hour change gives a fresh identity
to a tracked client or network. The global and overflow buckets keep their balances.

In sharing mode, record one spend per actual bucket and one global spend per POST
in the same atomic update that admits the request. Refusals and imported usage add
nothing. Overflow uses an explicit client or network scope and an empty digest, separately for reads and submissions. Keep
at most `trackedClients` pending named entries independently of the bucket sweep, plus
the four overflow slots and one global count. If full, discard additional new named
entries while still counting global spending. Cap each counter at the largest
signed 64-bit value to prevent wraparound.

Record the oldest monotonic spend time with each pending count. Drop a count once it is
60 seconds old, even if newer spends have joined it. Replace expired counts on reuse.
`drainUsage` removes at most the configured number of fresh entries, oldest first with a
stable tie break, leaving the rest queued. Take the whole fresh global count independently
of the entry limit, even when no named entry fits. Return the oldest included timestamp
with the drain. Keep sorting and database work outside the admission transaction.

`applyUsage` refills at the receiving clock and debits each peer batch separately.
Create missing buckets as on a request, using overflow at capacity. Charge explicit
overflow directly to its slot. Debit the global count once, independently of named
entries. For each key and class in a publication, combine duplicates safely and clamp
the count to capacity plus two configured intervals of refill, rounded up. Apply the
same rule to global spending. Floor each resulting balance at minus eight capacities.
Keep the existing wait calculation. A fresh debit can prolong a refusal indefinitely
if a peer keeps publishing. The floor limits recovery time after the last debit.

In `verifyLimiterUnits` in `mondo-server/test/PublicTest.hs`, use two controlled clocks
and carry drains by hand. Six submissions on A must leave B refusing the same client for
ten seconds, then admitting it. Test reads separately, two /64s sharing a /48, unrelated
clients exhausting the global bucket, the last free slot, both overflow scopes, capped
debt and refill. Confirm that a second drain never republishes received usage, a small
drain preserves leftovers without repeating the global count, and churn and expiry stay
bounded. Cross an hour with exhausted clients in both modes. Only the sharing client
gets a fresh allowance. Run the public suite before proceeding.

### Milestone 2: the effect, the loop and the settings

Declare `RateExchange` in `mondo-server/public/Mondo/Public/RateExchange.hs`. One operation
offers an optional publication and collects unseen peer batches or reports failure.
An idle replica still polls. Generate one random sixteen-byte replica ID per process and
one random sixteen-byte batch ID per nonempty drain using the random byte source in
`FormToken.hs`. Keep IDs stable for retries. The memory interpreter shares a test hub
with the same expiry, self-exclusion and duplicate rules as PostgreSQL. Let it simulate
both a failed write and a lost reply after a successful write. The local interpreter
returns no peers and is useful in tests.

Give each exchanger a single sequential loop. After sleeping for the configured interval,
`exchangeOnce` retries any pending publication or drains a new one. Discard a pending
publication once its oldest spend reaches 60 seconds. Keep at most one such batch beyond
the live buffer. On failure retain it unchanged and continue local enforcement. On
success apply the returned batches and clear the pending publication. Keep the interpreter
and its memory of received IDs alive across rounds. Advance that memory only on successful
delivery, with cancellation unable to separate marking a batch from applying it. Let
shutdown cancellation propagate. Record each attempted round in
`mondo.public.rate_exchanges` with only `outcome=ok` or `outcome=failed`. Supply the
recorder from `config.meter` as in `mondo-server/public/Mondo/Public/Counters.hs` and
inject a counting callback in tests.

Add three settings in `mondo-server/public/Mondo/Public/Config.hs`, covering the record,
decoder, environment mapping and validators. `public.rate.exchange`
(`MONDO_PUBLIC_RATE_EXCHANGE`) defaults to `none` and also accepts `postgres`.
`public.rate.exchange-seconds` (`MONDO_PUBLIC_RATE_EXCHANGE_SECONDS`) accepts 1 through
30, default 2. `public.rate.exchange-entries` (`MONDO_PUBLIC_RATE_EXCHANGE_ENTRIES`)
limits entries published per round to 100 through 100000, default 20000. Test defaults,
endpoints, invalid values and an unknown backend. Update the explicit `PublicSettings`
fixture in `mondo-server/test/PublicTest.hs`.

In `mondo-server/public/Mondo/Public/Boot.hs` use a testable backend selection function.
For `none`, keep `mkPublicApp` and the existing counter flusher. Start no exchange action.
For sharing, pass one limiter to both `mkPublicAppWith` and the loop, scoped to the
listener lifetime with `withAsync`. Exercise this wiring with the memory interpreter in
tests. Until Milestone 3, fail startup clearly if PostgreSQL is selected. Register
modules and direct dependencies as described under Interfaces and Dependencies.

Run the public suite. With two applications and a fixed clock, spend six submissions
on A. B admits that client before A publishes, then refuses after A and B each
exchange once. An unrelated client passes.
With `none`, B still admits the original client. Simulate both failure modes, admit more
traffic while a batch is pending, then recover. Check exact debits for the old and new
batches separately, no duplicate on another poll, no replay of expired work and one
metric outcome per attempt. Test the unset and explicit local selections with a spy
that fails if startup invokes the exchange action. An empty table alone cannot prove
that no polling occurred.

Use three limiters A, B and C with the same fixed hour, empty queues and full buckets.
For seconds 0 through 599, visit them in order. At positive multiples of two, each
exchanges just before its own requests. First try six submissions per second per replica
from one shared address. Then reset and try twenty per second per replica with a fresh
IPv4 address for each request to isolate the global bucket. Count admissions across all
three. Require 60 through 78 for the client and 12000 through 12100 globally (ten
minutes plus three capacities and one interval's refill). The independent controls admit
195 and 36000 respectively. These bounds describe this schedule. Repeat the global run
with exchanges at positive multiples of 30 seconds and record the total to illustrate the effect of the debt floor.
Document this limit on tuning.

### Milestone 3: the PostgreSQL interpreter

Create the next migration using Concrete Steps. Add an unlogged table
`mondo.public_rate_usage` with a sixteen-byte `batch_id` primary key, sixteen-byte
`replica`, indexed `published_at` (timestamp with time zone defaulting to
`statement_timestamp()`), nonnegative bigint `process_spent` and four non-null arrays
`scopes`, `classes`, `digests` and `spent` (smallint, smallint, bytea and bigint elements).
Document that no address, form, token or answer belongs in the row. Enforce equal lengths
up to 100000, one-dimensional nonempty arrays with lower bound one, no null elements,
positive entry counts and the encoding below. Allow empty arrays for global-only batches.
Use a schema-qualified immutable SQL validation function for element checks. Reject
invalid data before it can break a peer's decoder.

Put the statements in `mondo-core/src/Mondo/Public/RateUsage.hs`, exposed by
`mondo-core/mondo-core.cabal`. Start with a real round trip of one nonempty batch between
two replicas using the core wrapper under the public role. Confirm array encoding before
adding variants. Wrap the transaction in core following `saveIntakeCounts` in
`mondo-core/src/Mondo/Results/Intake.hs` so the public library needs no direct store
dependency. `tradeRateUsage` prunes up to 1000 expired rows, inserts the optional batch
with `ON CONFLICT (batch_id) DO NOTHING`, then selects other replicas' unseen rows
published less than 60 seconds ago using database time. A retry must leave the original
time and payload untouched. Treat a transaction failure as unavailable.

Implement `runRateExchangePostgres` in
`mondo-server/public/Mondo/Public/RateExchange/Postgres.hs`. Encode the four bucket
scopes as 0 through 3 in the order defined by `Scope` below. These codes are separate
from the client tags used as digest input. Encode reads as 0 and submissions as 1.
Named digests have sixteen bytes and overflow digests zero. Pass the live set of seen
batch IDs into the query to exclude them before ordering by publication time and ID.
Revisit the whole time window on each poll because transactions can commit out of order.
Keep seen IDs for 60 seconds after delivery using monotonic time. Limit each result to
16 rows and the remaining space in a 2048-ID set. When full, keep publishing and wait
for IDs to expire before collecting more. Never evict a live ID to make room. Backlog
can age out. Keep batches separate through validation and debit. Wire the interpreter
into `mondo-server/public/Mondo/Public/Boot.hs` and enable the configured mode.

In `mondo-migrations/public-grants.sql` grant the public role table-wide SELECT and
DELETE. Grant INSERT only on the payload and ID columns. The database supplies
`published_at`. Enable row-level security with the existing permissive
`mondo_unrestricted` policy and a
restrictive public DELETE policy covering only rows at least two minutes old. Deny
UPDATE and TRUNCATE. Grant SELECT and DELETE to the runtime role in
`mondo-migrations/runtime-grants.sql`. Reuse `pruneRateUsage` from the trade in
`mondo-workers/src/Mondo/Workers/Registry.hs` during `sweep`, following the bounded
intake cleanup. Choose the oldest keys and delete by key without requiring UPDATE
privileges. Two minutes is the deletion threshold. Actual removal depends on a running
worker or exchanger, successful statements and backlog.

Run both suites. In `mondo-server/test/PublicTest.hs` publish, discard the successful
reply and retry with the identical ID. Check one row and one peer debit across repeated
polls, no self-debit, no duplicate across an empty round, successful global-only and
overflow batches, and bounded reads that collect the remainder on the next poll. With
owner-seeded rows aged 90 and 130 seconds, neither is collected and only the older one
is pruned. Verify the stored bytes against a fixed client, key and hour and compare with
the next hour. Extend `verifyDisconnected` to fail a real exchange while connections
are blocked, then reconnect and retry within the freshness window. Always re-enable
fixture connections in cleanup.

In `mondo-server/test/PublicRoleTest.hs`, call `tryTradeRateUsage` using the public
configuration from `withVerifiedAppConfig`. Check valid insert, duplicate retry,
select and deletion of an old row.
Prove a fresh row survives a delete by counting affected rows and checking as owner.
Expect errors for forged timestamps, malformed arrays, wrong digest widths, negative
counts, UPDATE and TRUNCATE. Check the runtime cleanup under its own grants as well.
Run the package boundary check.

### Milestone 4: two processes, the documents and the decision record

In `tests/api/run-instruments`, keep the existing suites and restart drill on the default
setting. After the drill, before the final server shutdown, stop the original public
process and run a dedicated pair first with the exchange unset, then with two fresh
processes using `MONDO_PUBLIC_RATE_EXCHANGE=postgres` and
`MONDO_PUBLIC_RATE_EXCHANGE_SECONDS=1`. Pass these explicitly inside the existing
`env -i` launch. Use the same restricted database URL, form token key, visitor and
receipt secrets and trusted loopback proxy. Give each its own port, base URL, readiness
file, log and saved PID. Wait for both readiness probes. Stop and wait for both PIDs on
success or error, including in the exit trap. Preserve the existing log assertions.

Add `tests/api/replicas-check.py` and pass both base URLs, mode and evidence directory
from the runner. Start away from the last ten seconds of a UTC hour. Use two unused
IPv4 addresses in `X-Forwarded-For`. POST JSON with `Content-Type: application/json`
to the well-formed unknown path from `mondo-server/test/PublicTest.hs` using this body.

```json
{"revision": 1, "answers": []}
```

Send seven quick requests from one address to A. Require six `404 form_not_found`
responses then `429 rate_limited` with a positive `Retry-After`. In local mode, B
must return 404 for both addresses and the usage table must remain empty.

In shared mode use the fixture owner's `psql` connection to wait until A's published
global counts sum to six. Then send a single GET to the same path on B and wait for
the other replica's read publication. Send a second GET after observing that row and
wait for B's second publication. Its sequential loop must have applied the results of
the first exchange before starting the second. Then POST exactly once from
each address on B. Finish within eight seconds of the first POST on A, before a token
refills. Fail on timeout. Never poll by submitting as the test client, which could
exhaust B locally. Require the same 429 problem and header for the original address
and 404 for the other. Check the table has named entries with sixteen-byte digests.
Scan the new logs and captured telemetry for fixture addresses, secrets and sampled
digest values. Save only statuses, lengths and aggregate evidence in
`replicas-check.json`.

Update the Public forms settings and rate guidance in `README.md`. Explain when to
select each mode, the shared database, matching rates, proxy trust, synchronized clocks
and current `MONDO_PUBLIC_FORM_TOKEN_KEY`. Different current keys split named buckets
even when previous keys verify form tokens. Global and overflow usage still travels.
Document the two polling delays, backlog, floor, restarts and fallback during outages.
Retain the advice about per-network limits at the proxy. In `docs/initial-spec.md`
sections 10 and 16 item 2, qualify the promise about retaining no reader information.
Describe the opt-in pseudonyms, absence of any form identifier, cleanup conditions and
provisional defaults. Remove the completed item from `docs/roadmap.md` and fix its
later references to this plan, keeping the separate drop-memory and Redis work.

Follow `agents/skills/exec-plan/ADR.md` for a new decision record, “Exchange limiter
usage between public replicas”. Record the effect, default, data lifetime and measured
bounds with their assumptions. Amend ADR-23's privacy and key-compromise consequences
and ADR-28's role and residual risks. A compromised publisher can keep other processes
refusing an address, network or all submissions by sending repeated false usage. The
floor limits recovery time only after the last debit. Include this in the pre-exposure
review. Preserve existing handles and history, update timestamps, index and bundle log
with the repository's OKF workflow, then run the strict checks and full gate.


## Concrete Steps

Run all commands from the repository root. Enter the development shell once.

```bash
nix develop
```

During Milestones 1 and 2 build the public component and run its suite. The suite uses
its own migrated fixture. A successful run reports PASS and exits zero.

```bash
cabal build mondo-server:public-endpoint
cabal test mondo-server-public --test-show-details=direct
```

In Milestone 3 inspect the manifest, then create the migration once if absent.

```bash
tail -5 mondo-migrations/migrations/application/manifest
just new-migration "exchange public rate usage"
```

With the reviewed baseline the generated file is
`mondo-migrations/migrations/application/0022-exchange-public-rate-usage.sql`.
Fill in its SQL before running the following commands. Expect one new manifest entry,
an increase of one in Mondo's migration count (21 to 22 at review), both suites passing
and the boundary script reporting OK for the packages and resolved dependencies.

```bash
tail -5 mondo-migrations/migrations/application/manifest
just migration-plan
cabal test mondo-server-public mondo-server-public-role --test-show-details=direct
just ports-boundary-check
```

In Milestone 4 get the next unused ADR handle at authoring time.

```bash
okf id list docs/adr --profile docs/adr/profile.dhall
okf id next docs/adr --profile docs/adr/profile.dhall ADR
```

After updating the records and log, validate the bundles and run HTTP conformance
and the full gate. Each must exit zero.

```bash
just okf-check
./scripts/http-conformance
just check
```

The HTTP runner prints its evidence directory, `.artifacts/http-conformance/run.<id>`.
Expect `replicas-check.json` to contain these results.

```json
{
  "local": {"first": [404, 404, 404, 404, 404, 404, 429], "second": [404, 404]},
  "postgres": {"first": [404, 404, 404, 404, 404, 404, 429], "second": [429, 404], "digestBytes": [16]}
}
```


## Validation and Acceptance

The default starts no exchange, never resets allowances on the hour and issues no
public-process SQL against the exchange table. The startup spy and local HTTP control
must both pass. The worker's periodic cleanup is independent of the public setting.

The sharing tests must demonstrate actual debits for clients, IPv6 networks and global
submissions, including the two ten-minute controls in Milestone 2. The first POST on B
must distinguish the modes over HTTP. Existing size checks, health probes, daily caps
and form behavior must continue to pass.

During `verifyDisconnected`, a fresh request needing a lookup returns 503 and an
exhausted client gets 429. A failed round is counted, local limits hold and an unexpired
pending batch reaches the peer once after recovery. Both failure modes, expiry, bounded
storage and limited grants must pass the checks in Milestones 1 through 3.

Usage identifies no form and contains no raw client address. Check named and overflow
digest lengths separately, hour rotation, deletion eligibility, and absence of addresses
and digests from logs, spans and metric attributes. Run `just check` from a clean tree
including the new HTTP check and strict ADR validation.


## Idempotence and Recovery

This is first-install work. Reuse an existing matching migration and manifest entry if
interrupted. Never renumber an applied migration. Use a fresh disposable fixture for
retests and rerun the grant scripts against it. Preserve their repeatable policy setup.
No deployed data needs conversion.

After a failed exchange, keep enforcing local balances and retry the same unexpired
batch. A restart loses in-memory balances and pending usage. A database crash can
clear the unlogged table. Neither case restores lost spending. Disable sharing for a
local test by restarting both processes with `MONDO_PUBLIC_RATE_EXCHANGE=none`.
The schema remains required by the normal startup migration check in either mode.


## Interfaces and Dependencies

In `mondo-server/mondo-server.cabal`, expose the exchange modules from `public-endpoint`.
Add `effectful-core` there and to `mondo-server-public` if the test imports it directly.
Mirror the dependency under `mondo-server` in `mori.dhall`. Reuse the range already in
`mondo-core/mondo-core.cabal` and the existing `cabal.project` pin. No release change
is needed. The public library already uses `crypton` and core uses `hasql`.

In `mondo-server/public/Mondo/Public/RateLimit.hs`, keep the existing local constructor
and request interface. Use the following shapes for sharing. The two clock actions
return elapsed seconds and UTC respectively. Derive equality and ordering for map keys.
`applyUsage` takes the interval in seconds and a single peer batch.

```haskell
data Scope = ClientScope | NetworkScope | ClientOverflow | NetworkOverflow
data BucketKey = BucketKey !Scope !ByteString
data Usage = Usage
  { buckets :: !(Map (BucketKey, RequestClass) Int64),
    process :: !Int64
  }

newSharingLimiter :: RateSettings -> IO Double -> IO UTCTime -> ByteString -> IO Limiter
takeRequest :: Limiter -> ClientKey -> RequestClass -> IO (Either Int ())
drainUsage :: Limiter -> Int -> IO (Maybe (Double, Usage))
applyUsage :: Limiter -> Int -> Usage -> IO ()
```

In `mondo-server/public/Mondo/Public/RateExchange.hs`, the interpreter owns the
replica ID. `Publication` pairs a batch ID with usage. `Exchanger` holds the limiter,
settings, monotonic clock, pending batch with its oldest timestamp and the metric
callback. `ExchangeHub` is the shared memory fixture. `PublicSettings` in
`mondo-server/public/Mondo/Public/Config.hs` gains `exchange :: !ExchangeSettings`.

```haskell
newtype ReplicaId = ReplicaId ByteString
data Publication = Publication !ByteString !Usage
data ExchangeUnavailable = ExchangeUnavailable
data ExchangeBackend = ExchangeNone | ExchangePostgres
data ExchangeSettings = ExchangeSettings
  { backend :: !ExchangeBackend, seconds :: !Int, entries :: !Int }

data RateExchange :: Effect where
  ExchangeUsage :: Maybe Publication -> RateExchange m (Either ExchangeUnavailable [Usage])

type instance DispatchOf RateExchange = Dynamic

exchangeUsage :: (RateExchange :> es) => Maybe Publication -> Eff es (Either ExchangeUnavailable [Usage])
runRateExchangeLocal :: Eff (RateExchange : es) a -> Eff es a
runRateExchangeMemory :: (IOE :> es) => ExchangeHub -> ReplicaId -> Eff (RateExchange : es) a -> Eff es a
exchangeOnce :: (RateExchange :> es, IOE :> es) => Exchanger -> Eff es Bool
runExchanger :: (RateExchange :> es, IOE :> es) => Exchanger -> Eff es a
```

In `mondo-core/src/Mondo/Public/RateUsage.hs`, use a storage type independent of
the public library. The transaction takes the replica ID, optional outgoing row and
live seen IDs. Compute the remaining read budget from the seen set. Expose an IO wrapper
that runs it on the configured store and converts a store error to `Nothing`.

```haskell
data RateUsageRow = RateUsageRow
  { batchId :: !ByteString,
    processSpent :: !Int64,
    entries :: ![(Int16, Int16, ByteString, Int64)]
  }

tradeRateUsage :: ByteString -> Maybe RateUsageRow -> [ByteString] -> Tx.Transaction [RateUsageRow]
tryTradeRateUsage :: AppConfig -> ByteString -> Maybe RateUsageRow -> [ByteString] -> IO (Maybe [RateUsageRow])
pruneRateUsage :: Tx.Transaction Int64
```

In `mondo-server/public/Mondo/Public/RateExchange/Postgres.hs`, use the wrapper from
core and interpret the whole loop once.

```haskell
runRateExchangePostgres :: (IOE :> es) => AppConfig -> ReplicaId -> Eff (RateExchange : es) a -> Eff es a
```

Revision 2026-12-19 (review and update). Scoped the work to first use, separated local
and shared accounting, made retries safe after lost replies and replaced unconditional
fleet and cleanup promises with observable checks and explicit failure conditions.
