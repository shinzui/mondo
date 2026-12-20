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
---

# Share the public rate limiter's usage between replicas

This ExecPlan is a living document. The sections Progress, Surprises & Discoveries,
Decision Log, and Outcomes & Retrospective must be kept up to date as work proceeds.
If durable project context changes, update or create ADRs in docs/adr/ in the same change.
Record friction met while implementing in the friction-log bundle as it occurs (see FRICTION.md).


## Purpose / Big Picture

`mondo-public` is the process that serves public forms to visitors who have no account. It
limits how fast one client may read and submit, and how many submissions the whole process
accepts in a second. Each running copy of the process, called a replica here, keeps those
limits in its own memory. Behind a load balancer with three replicas, one client therefore
gets three times its allowance, and the rate that protects the database is three times the
configured one.

After this change, replicas tell each other what they admitted. A client that used its six
submissions a minute on one replica is refused by the others within a few seconds, and the
configured rates hold for the fleet over time. The check on each request stays in memory: a
refusal still costs no database work and is still given while the database is unreachable.

The sharing is an effect, in the sense of the `effectful` library: an interface the limiter
calls without knowing what answers it. This plan builds two answers, called interpreters.
`none` shares nothing and is the default, so a single process behaves exactly as it does
today. `postgres` trades usage through one table in Mondo's own database. A deployment picks
one with `MONDO_PUBLIC_RATE_EXCHANGE`. A third interpreter, for Redis or Valkey, can be
added later without changing the limiter; this plan does not build it.

To see it working, start two public processes on one database with
`MONDO_PUBLIC_RATE_EXCHANGE=postgres`, send seven submissions from one client address to the
first, wait three seconds and send one to the second. The seventh and the last are answered
`429 rate_limited`. With the setting left at `none`, the last one is not rate limited.


## Progress

- [ ] Milestone 1: the limiter counts by a keyed digest of the client, records what it
      spent and accepts what other replicas spent. The existing `mondo-server-public` suite
      passes unchanged in behavior, and new checks show two limiters agreeing when usage is
      carried between them by hand.
- [ ] Milestone 2: the `RateExchange` effect, its `none` interpreter, an in-memory
      interpreter for tests, the exchange loop and the three settings exist. Two
      applications in one test process share a client's allowance after one exchange, and a
      failing exchange leaves each limiter working on its own.
- [ ] Milestone 3: the `postgres` interpreter, its migration, the public role's confinement
      and the worker's cleanup exist. Two interpreters on the test database trade usage, no
      row holds an address, and the role tests prove what the public role may do.
- [ ] Milestone 4: two public processes share limits over HTTP in `scripts/http-conformance`,
      `just check` passes, and the README, the specification and a new decision record state
      what was built.


## Surprises & Discoveries

(None yet.)


## Decision Log

- Decision (owner, 2026-12-19): Share limiter usage through PostgreSQL, behind an
  `effectful` interface with the PostgreSQL exchange as one interpreter, selected by
  configuration, so that a Redis or Valkey interpreter can be added later.
  Rationale: The owner chose this when the plan was drafted. PostgreSQL adds no service to a
  deployment that the specification describes as Mondo and its database. The interface keeps
  the limiter independent of where usage travels.
  Date: 2026-12-19

- Decision (confirmed by the owner on 2026-12-19): The request path does not change. Replicas exchange what they
  spent every two seconds from a background thread, and a limiter subtracts what the others
  spent from its own buckets. Limits across replicas are therefore approximate for one
  exchange interval and exact over time.
  Rationale: `mondo-server/public/Mondo/Public/RateLimit.hs` promises that a refusal costs
  no database work and is given while the database is unreachable, and
  `verifyDisconnected` in `mondo-server/test/PublicTest.hs` tests it. A lookup per request
  would break both and would put the database in front of a flood.
  Date: 2026-12-19

- Decision (confirmed by the owner on 2026-12-19): A shared row names a client only by a keyed digest. The digest key
  is derived from the form token key and the current UTC hour, the table is unlogged, and a
  row is deleted two minutes after it was written.
  Rationale: `mondo-server/public/Mondo/Public/ClientKey.hs` says the client key is never
  logged, stored or exported, and
  [ADR-23](../adr/23-check-public-submissions-for-automation-without-a-third-party.md) says
  nothing is stored about who read a form. Sharing needs some stored name for a client. A
  keyed digest cannot be turned back into an address without the public process's secret,
  the hourly key stops a reader of the table from following one client for longer than an
  hour, and an unlogged table keeps the rows out of the write-ahead log, of standby servers
  and of base backups. The owner accepted this reversal of "never stored"; Milestone 4
  amends the decision record and the module comment that say otherwise.
  Date: 2026-12-19

- Decision (confirmed by the owner on 2026-12-19): The default is `none`.
  Rationale: A single process gains nothing from an exchange, and the default must not
  change what a deployed process writes.
  Date: 2026-12-19

- Decision (confirmed by the owner on 2026-12-19): With an exchange on, `public.rate.global-submissions-per-second`
  bounds the fleet, not each process.
  Rationale: The README says this rate protects the database, and every replica writes to
  the same database.
  Date: 2026-12-19

- Decision: The drop memory is not shared, and no Redis interpreter is built.
  Rationale: The drop memory is what a replica remembers about submissions it silently
  discarded. [ADR-28](../adr/28-confine-the-public-role-per-row-and-accept-the-residual-boundary-risks.md)
  accepts that it lives in one process. Sharing it is a separate decision about storing
  answer fingerprints. The Redis interpreter waits for a deployment that needs it; this plan
  only shapes the interface so that it fits.
  Date: 2026-12-19

Revision 2026-12-19. The owner confirmed every provisional decision above: the timed
exchange, the keyed hourly digest in an unlogged table, the default of `none`, and the
fleet-wide meaning of the global rate. No milestone waits on a decision.


## Outcomes & Retrospective

(To be filled during and after implementation.)


## Context and Orientation

Mondo is a Haskell service built with cabal inside `nix develop` from the repository root.
It has six packages. `mondo-public` is an executable of the package `mondo-server`, built
from the internal library `mondo-server:public-endpoint`, whose sources are under
`mondo-server/public/Mondo/Public/`. `scripts/check-ports-boundary.sh` keeps that library
from depending on the authenticated server, the workers or the client. The process connects
to PostgreSQL as its own narrow database role, which `mondo-migrations/public-grants.sql`
grants and confines.

The limiter is `mondo-server/public/Mondo/Public/RateLimit.hs`. It is a token bucket
limiter: a bucket holds a number of tokens up to a capacity, gains tokens at a steady rate,
and a request is admitted only if it can take one token. There is a bucket per client and
request class. The classes are reads (`GET`, `OPTIONS` and anything else) and submissions
(`POST`). An IPv6 client also takes a token from the bucket of its /48 network, which holds
four clients' allowance. A submission also takes a token from one bucket for the whole
process. The map of client buckets has a maximum size, `public.rate.tracked-clients`; past
it, a client with no bucket shares an overflow bucket for its class. `takeRequest` does all
of this in one STM transaction, and `rateLimit` is the WAI middleware that calls it and
answers `429 rate_limited` with `Retry-After`. WAI is the Haskell web application
interface, and a middleware is a function that wraps the application and sees each request
first. `mondo-server/public/Mondo/Public/App.hs` composes the middleware, and
`mkPublicAppWith` takes a limiter so that a test can control its clock.

A client is named by `mondo-server/public/Mondo/Public/ClientKey.hs`: an IPv4 address, the
first 64 bits of an IPv6 address, or one of two fixed keys for a peer with no address and
for a forwarded hop that does not parse. `X-Forwarded-For` is believed only from the
proxies in `public.trusted-proxies`.

Settings are read in `mondo-server/public/Mondo/Public/Config.hs` with the `settei`
library: each has a key such as `public.rate.client-submissions-per-minute`, an environment
variable such as `MONDO_PUBLIC_RATE_CLIENT_SUBMISSIONS_PER_MINUTE`, a default and a
validation rule. The process starts in `mondo-server/public/Mondo/Public/Boot.hs`, which
already runs one background thread beside the listener: `runFlusher` from
`mondo-server/public/Mondo/Public/Counters.hs`, which stores request counts every ten
seconds through `saveIntakeCounts`. That flusher is the model for this plan's exchange
thread: work held in memory, stored in one statement, and dropped with a counter when the
store refuses it.

Database statements are written with `hasql` and run through
`Mondo.Postgres.Runner.runStore config.store (runTransaction ...)`, where `config` is the
`AppConfig` of `mondo-core/src/Mondo/App/Config.hs`. `mergeIntakeCounts` in
`mondo-core/src/Mondo/Response/Intake.hs` shows how a batch is sent as arrays and unnested
in one statement, and `pruneIntakeCounts` beside it shows a bounded delete. The worker
process calls that delete once a minute from `sweep` in
`mondo-workers/src/Mondo/Workers/Registry.hs`.

The repository defines no effect of its own yet. It uses the effects of its runtime, for
example `Kiroku.Store.Effect.Store`, which is declared as a GADT of kind `Effect` with
`type instance DispatchOf Store = Dynamic` and interpreted with
`Effectful.Dispatch.Dynamic.interpret_`. This plan follows that form. The package set pins
`effectful-core` 2.7.1.2 in `cabal.project`, and `mondo-core/mondo-core.cabal` already
depends on `effectful-core >=2.7.1.1 && <2.8`.

Migrations are numbered SQL files under `mondo-migrations/migrations/application/`, listed
in the `manifest` file beside them. The latest is `0021`. `just new-migration "<description>"`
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
  process. This plan adds one accepted risk to that list, described under Milestone 4.
- [ADR-27](../adr/27-move-the-cohort-to-pg-migrate-1-3-over-the-keiro-and-kiroku-caps.md)
  moved the cohort to the `pg-migrate` release whose `new` command names the migration file.

No cross-repository decision record applies.

Four terms are used below. Usage is what one replica spent since it last published: for
each bucket, a count of tokens, plus the count of submissions it took from the process-wide
bucket. An exchange is one round in which a replica publishes its usage and collects what
the other replicas published. A debit is the subtraction of collected usage from a local
bucket. A debt is a bucket level below zero, which a debit can cause and which refilling
pays off.


## Plan of Work

### Milestone 1: a limiter that records and accepts usage

This milestone changes only `mondo-server/public/Mondo/Public/RateLimit.hs`, its callers and
its tests. Nothing leaves the process yet.

Buckets are indexed by a bucket key in place of the client key. A bucket key is a scope and
a digest. The scope says which kind of bucket it is: a client's, a /48 network's, or one of
the two overflow buckets. The digest is the first sixteen bytes of HMAC-SHA256 over the
client key's bytes, under a digest key. An overflow bucket has an empty digest. The digest
key is HMAC-SHA256 of the text `mondo-rate-exchange-v1:` followed by the number of whole
hours since the Unix epoch, under the current form token key
(`settings.automation.keys.current`). The middleware gets the digest key from a supplier
that recomputes it when the hour changes, so that the cost on a request is one HMAC.
`mondo-server/public/Mondo/Public/FormToken.hs` already computes HMACs with `crypton` and
shows the calls. When the hour changes, a client starts on a fresh bucket; the old one is
swept once it has refilled.

The limiter keeps a second map beside its buckets: what it spent since the last drain, by
bucket key and request class, and how many submissions it took from the process-wide
bucket. `takeRequest` adds to it in the same STM transaction that admits the request. The
map never holds more entries than the bucket map may.

Three operations are added. `drainUsage` takes at most a given number of buckets out of the
spent map, largest spending first, and leaves the rest for the next drain. `restoreUsage`
puts a drained batch back, for an exchange that failed; spending that has waited more than
sixty seconds is dropped instead, because its bucket has refilled by then. `applyUsage`
debits collected usage: for each entry it brings the bucket up to date and subtracts the
count, creating the bucket if there is room and using the overflow bucket if there is not,
exactly as a request from that client would. A level may fall below zero. Two bounds apply.
One entry debits at most what one replica could have admitted, which is the bucket's
capacity plus what it refills in two exchange intervals. A level never falls below minus
eight capacities, so that a faulty peer cannot refuse a client for longer than about nine
refill periods. The wait reported in `Retry-After` already follows from the level and needs
no change.

At the end, `cabal test mondo-server-public` passes with its limiter checks rewritten to
build bucket keys from a fixed digest key. New checks in `verifyLimiterUnits` show that a
client drained on one limiter is refused on a second after `drainUsage` and `applyUsage`
carry its usage across, that a debt is paid off by time, that the floor holds, and that a
drain respects its entry limit and returns the rest on the next call.

### Milestone 2: the effect, the loop and the settings

A new module `mondo-server/public/Mondo/Public/RateExchange.hs` declares the effect
`RateExchange` with one operation, `exchangeUsage`: give the usage this replica spent, and
receive either the usage the other replicas spent that this replica has not been told yet,
or the answer that the exchange is unavailable. One operation is enough for a table, for a
Redis stream and for a publish and subscribe channel, and it keeps the cursor inside the
interpreter.

The module also holds two interpreters. `runRateExchangeLocal` answers that nobody else
spent anything; it is what `none` selects. `runRateExchangeMemory` trades through a shared
in-process hub and exists for tests; it can be told to fail.

`runExchanger` is the loop: sleep for the interval, drain, exchange, apply what came back,
and on failure restore what was drained. It counts each round in a new counter,
`mondo.public.rate_exchanges`, with an `outcome` attribute of `ok` or `failed`, created
from `config.meter` as `newCounters` creates its counters. `exchangeOnce` is one round
without the sleep, so that a test can step it.

`mondo-server/public/Mondo/Public/Config.hs` gains three settings: `public.rate.exchange`
(`MONDO_PUBLIC_RATE_EXCHANGE`), which is `none` or `postgres` and defaults to `none`;
`public.rate.exchange-seconds` (`MONDO_PUBLIC_RATE_EXCHANGE_SECONDS`), from 1 to 30 with a
default of 2; and `public.rate.exchange-entries` (`MONDO_PUBLIC_RATE_EXCHANGE_ENTRIES`),
from 100 to 100000 with a default of 20000, the most buckets one round publishes. An
unknown value for the first stops startup, as an unparsable proxy list does today. Until
Milestone 3, `postgres` is refused at startup with a message that it is not built.

`mondo-server/public/Mondo/Public/Boot.hs` creates the limiter itself, passes it to
`mkPublicAppWith`, and runs the exchanger beside the flusher with the interpreter the
setting names. `mondo-server/mondo-server.cabal` adds `effectful-core` to the
`public-endpoint` library with the bounds `mondo-core` uses.

At the end, new checks in `mondo-server/test/PublicTest.hs` build two applications over two
limiters and one in-memory hub. A client that has spent its submissions on the first
application is admitted by the second before an exchange and refused after one round on
each. With the local interpreter it is still admitted. With the hub failing, both limiters
keep refusing their own drained clients, the failure is counted, and the usage arrives once
the hub recovers. A simulation with three limiters, a controlled clock and one client that
spreads requests across all three for ten simulated minutes admits no more than the
configured rate for ten minutes plus three capacities and one interval's refill. Without
the exchange the same simulation admits about three times the rate, which the check also
asserts so that it cannot pass by accident.

### Milestone 3: the PostgreSQL interpreter

Create the migration with `just new-migration "exchange public rate usage"`. It creates an
unlogged table `mondo.public_rate_usage` with an identity column `usage_id`, a sixteen-byte
`replica`, `published_at` defaulting to `statement_timestamp()`, the count
`process_spent`, and four arrays of equal length, checked by a constraint: `scopes`,
`classes`, `digests` and `spent`. It has an index on `published_at`. A comment in the file
says what a row holds and what it never holds: an address.

The statements live in a new core module, `mondo-core/src/Mondo/Public/RateUsage.hs`,
because the worker needs one of them and may not depend on the public endpoint. It knows
nothing of buckets: it deals in rows. `tradeRateUsage` is one transaction that deletes this
table's rows older than two minutes, inserts the caller's row when it has anything to say,
and selects the rows of other replicas published in the last sixty seconds.
`pruneRateUsage` is the delete alone.

`mondo-server/public/Mondo/Public/RateExchange/Postgres.hs` is the interpreter,
`runRateExchangePostgres`. It draws a random sixteen-byte replica identifier at start,
converts between usage and rows, and remembers the `usage_id` of each row it has applied
for as long as that row can still be selected, so that no row is applied twice. Reading by
time and skipping known identifiers is deliberate: a cursor on `usage_id` alone would miss
a row whose transaction commits after a later row was read. A failed transaction is the
unavailable answer.

`mondo-migrations/public-grants.sql` grants the public role `SELECT`, `INSERT` and `DELETE`
on the table and usage of its sequence, enables row-level security with the permissive
policy `mondo_unrestricted` that every confined table has, and adds two restrictive
policies for the public role: an insert must carry the statement's own time in
`published_at`, and a delete may remove only rows older than two minutes. The role gets no
`UPDATE`. `mondo-migrations/runtime-grants.sql` grants the runtime role `SELECT` and
`DELETE`, and `sweep` in `mondo-workers/src/Mondo/Workers/Registry.hs` calls
`pruneRateUsage`, so that rows left by a fleet that has stopped are removed within three
minutes.

`Config.hs` now accepts `postgres`, and `Boot.hs` selects the interpreter.

At the end, a new check in `mondo-server/test/PublicTest.hs` runs two interpreters with
different replica identifiers against the migrated test database: usage published by one is
collected by the other exactly once, never by its own publisher, and not at all once it is
older than sixty seconds. The check reads the table and finds sixteen-byte digests that
differ from the same client's digest under another hour's key and contain no address the
test used. `mondo-server/test/PublicRoleTest.hs` shows that the public role can insert,
select and delete an old row, and is refused an update, a delete of a fresh row and an
insert with a chosen time.

### Milestone 4: two processes, the documents and the decision record

`tests/api/run-instruments` starts the public process for the conformance run. Set
`MONDO_PUBLIC_RATE_EXCHANGE=postgres` and `MONDO_PUBLIC_RATE_EXCHANGE_SECONDS=1` in
`start_public`, so that every existing suite also runs with the exchange on, and add a
function that starts a second public process on its own port with the same settings and
keys. Add `tests/api/replicas-check.py`, run after the `form` suite, and stop the second
process when it ends. The script names its own client address in `X-Forwarded-For`, which
the runner's processes believe from `127.0.0.1/32`. It sends seven submissions to an
identifier that names no form on the first process, expects six answers that are not `429`
and a seventh that is, waits three seconds, and expects `429` with `Retry-After` from the
second process for the same address and an answer that is not `429` for another address.
It then reads `mondo.public_rate_usage` with `psql` and checks that rows exist and that
every digest is sixteen bytes. It writes `replicas-check.json` into the evidence directory.

Update the documents. In `README.md`, add the three settings to the table under "Public
forms" and rewrite the two paragraphs after it: what `none` and `postgres` mean, that
limits across replicas lag by the exchange interval, that every replica must share
`MONDO_PUBLIC_FORM_TOKEN_KEY` and that replicas fall back to their own limits while the
database is unreachable or their keys differ during a rotation. In `docs/initial-spec.md`,
section 10 says each process limits in memory, and section 16 item 2 lists the defaults;
both gain one sentence. Remove the item from `docs/roadmap.md`.

Write a decision record, "Exchange limiter usage between public replicas", following
`agents/skills/exec-plan/ADR.md`. Allocate its handle with
`okf id next docs/adr --profile docs/adr/profile.dhall ADR`; it was ADR-29 when this plan
was written. It records the effect and its interpreters, the keyed hourly digest, the
unlogged table and its two-minute life, the default, and the bound on overshoot. Amend
the consequences of ADR-23, which say nothing is stored about who read a form, and the list
of accepted risks in ADR-28 with this one: a compromised public process can publish usage
that makes the other replicas refuse a client, a network or every submission for up to the
debt floor. That is the kind of harm such a process can already do by filling a daily cap.

At the end, `just check` passes, including the new step.


## Concrete Steps

Work from the repository root inside the development shell.

```bash
nix develop
```

Build and run the public endpoint's suites while working on Milestones 1 to 3. Each starts
its own migrated database.

```bash
cabal build mondo-server:public-endpoint
cabal test mondo-server-public mondo-server-public-role --test-show-details=direct
```

The suites print one line per group of checks and end with exit status 0. A failed check
ends the suite with a sentence that names it, for example:

```text
mondo-server-public: The limiter let a refused request through: 7
```

Create the migration in Milestone 3, then confirm the plan lists it.

```bash
just new-migration "exchange public rate usage"
just migration-plan
```

The first command writes
`mondo-migrations/migrations/application/0022-exchange-public-rate-usage.sql` and adds its
name to the manifest. The second lists `0022` last.

Check the package boundary after adding the dependency and the new modules.

```bash
just ports-boundary-check
```

Run the conformance suites in Milestone 4, then the whole gate.

```bash
./scripts/http-conformance
just check
```

`scripts/http-conformance` prints the evidence directory, `.artifacts/http-conformance/run.<id>`.
`replicas-check.json` in it should read like this:

```json
{
  "first": [404, 404, 404, 404, 404, 404, 429],
  "secondSameClient": 429,
  "secondOtherClient": 404,
  "rows": 2,
  "digestBytes": [16]
}
```


## Validation and Acceptance

The change is accepted when each of these holds.

A single process with no new setting behaves as before: `cabal test mondo-server-public`
passes, and with `MONDO_PUBLIC_RATE_EXCHANGE` unset the process issues no statement against
`mondo.public_rate_usage`. The check for the second half is in `PublicTest.hs`: after a
round of the local interpreter the table is empty.

A refusal still needs no database. `verifyDisconnected` in `PublicTest.hs` passes: with the
database closed to connections, a drained client is answered `429` and a fresh one `503`.
With the PostgreSQL interpreter and the database closed, the round is counted as failed,
the limiter keeps its own limits, and the usage is published after the database returns.

Two replicas share a client's allowance. Over HTTP this is `tests/api/replicas-check.py`
above. In process it is the two-application check of Milestone 2 and the two-interpreter
check of Milestone 3.

The fleet's rate holds over time. The three-limiter simulation of Milestone 2 admits no
more than the configured rate over ten minutes plus three capacities and one interval's
refill, and about three times the rate with the local interpreter.

Nothing that names a client leaves the process except a digest. The Milestone 3 check finds
only sixteen-byte digests in the table, different under another hour's key, and no address.
No log line, span or metric attribute carries a bucket key; the request log already names
no client, and this plan adds none.

The public role is confined. `cabal test mondo-server-public-role` shows the three things
it may do to the table and the three it may not.

`just check` passes from a clean tree.


## Idempotence and Recovery

Every step can be repeated. `just new-migration` refuses to create a second file with the
same description; if the migration was created with a wrong name, delete the file and its
manifest line before any database has applied it. `public-grants.sql` and
`runtime-grants.sql` drop and recreate each policy and can be applied any number of times;
the operator already applies `public-grants.sql` after every upgrade.

The table holds nothing that must survive. It is unlogged, so PostgreSQL empties it after a
crash, and every row is deleted two minutes after it was written. Dropping all rows at any
time costs at most one exchange interval of sharing.

Turning the exchange off is the rollback: set `MONDO_PUBLIC_RATE_EXCHANGE=none` and restart.
Replicas on different settings do not harm each other; a replica on `none` neither
publishes nor collects.

If Milestone 1 is finished and later milestones are not, the tree is consistent: the
limiter records usage that nothing drains, bounded by the tracked client limit. Milestone 2
must not be left with the exchanger unstarted in `Boot.hs`.


## Interfaces and Dependencies

`effectful-core` is added to the `public-endpoint` library in
`mondo-server/mondo-server.cabal` with the bounds `>=2.7.1.1 && <2.8`. No other package is
added: `crypton` supplies HMAC and random bytes, and the SQL lives in `mondo-core`, which
already depends on `hasql`.

In `mondo-server/public/Mondo/Public/RateLimit.hs`, at the end of Milestone 1:

```haskell
data Scope = ClientScope | NetworkScope | ClientOverflow | NetworkOverflow

data BucketKey = BucketKey
  { scope :: !Scope,
    digest :: !ShortByteString
  }

newtype DigestKey = DigestKey ByteString

-- | The digest key for an hour, from the form token key.
digestKeyFor :: ByteString -> UTCTime -> DigestKey

-- | A client's bucket, then its network's when it has one.
bucketKeys :: DigestKey -> ClientKey -> NonEmpty BucketKey

takeRequest :: Limiter -> NonEmpty BucketKey -> RequestClass -> IO (Either Int ())

data Usage = Usage
  { buckets :: !(Map (BucketKey, RequestClass) Int),
    process :: !Int
  }

drainUsage :: Limiter -> Int -> IO Usage
restoreUsage :: Limiter -> Usage -> IO ()
applyUsage :: Limiter -> Usage -> IO ()
```

In `mondo-server/public/Mondo/Public/RateExchange.hs`, at the end of Milestone 2:

```haskell
data ExchangeUnavailable = ExchangeUnavailable

data RateExchange :: Effect where
  ExchangeUsage :: Usage -> RateExchange m (Either ExchangeUnavailable Usage)

type instance DispatchOf RateExchange = Dynamic

exchangeUsage :: (RateExchange :> es) => Usage -> Eff es (Either ExchangeUnavailable Usage)

runRateExchangeLocal :: Eff (RateExchange : es) a -> Eff es a
runRateExchangeMemory :: (IOE :> es) => ExchangeHub -> ReplicaId -> Eff (RateExchange : es) a -> Eff es a

data ExchangeBackend = ExchangeNone | ExchangePostgres

data ExchangeSettings = ExchangeSettings
  { backend :: !ExchangeBackend,
    seconds :: !Int,
    entries :: !Int
  }

exchangeOnce :: (RateExchange :> es, IOE :> es) => ExchangeSettings -> Limiter -> Eff es Bool
runExchanger :: (RateExchange :> es, IOE :> es) => ExchangeSettings -> Limiter -> Eff es a
```

`PublicSettings` in `mondo-server/public/Mondo/Public/Config.hs` gains
`exchange :: !ExchangeSettings`.

In `mondo-core/src/Mondo/Public/RateUsage.hs`, at the end of Milestone 3:

```haskell
data RateUsageRow = RateUsageRow
  { usageId :: !Int64,
    replica :: !ByteString,
    processSpent :: !Int32,
    entries :: ![(Int16, Int16, ByteString, Int32)]
  }

-- | Delete expired rows, publish this replica's row when it has entries or
-- process spending, and answer the other replicas' rows of the last minute.
tradeRateUsage :: ByteString -> Int32 -> [(Int16, Int16, ByteString, Int32)] -> Tx.Transaction [RateUsageRow]

pruneRateUsage :: Tx.Transaction Int64
```

In `mondo-server/public/Mondo/Public/RateExchange/Postgres.hs`:

```haskell
runRateExchangePostgres :: (IOE :> es) => AppConfig -> ReplicaId -> Eff (RateExchange : es) a -> Eff es a
```

A later Redis or Valkey interpreter adds a constructor to `ExchangeBackend`, a module beside
`Postgres.hs` and a case in `Boot.hs`. It needs nothing else from this plan.
