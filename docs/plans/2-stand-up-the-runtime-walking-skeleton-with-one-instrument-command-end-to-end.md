---
id: 2
slug: stand-up-the-runtime-walking-skeleton-with-one-instrument-command-end-to-end
title: "Stand up the runtime walking skeleton with one instrument command end to end"
kind: exec-plan
created_at: 2026-12-16T05:48:34Z
intention: "intention_01m9yp1pqterkam6e98prekvdy"
master_plan: "docs/masterplans/1-bootstrap-mondo-the-invited-spine-on-the-keiro-runtime.md"
provenance:
  created_by:
    model: "claude-fable-5-2"
    harness: "claude-code"
    at: 2026-12-16T05:48:34Z
---

# Stand up the runtime walking skeleton with one instrument command end to end

This ExecPlan is a living document. The sections Progress, Surprises & Discoveries,
Decision Log, and Outcomes & Retrospective must be kept up to date as work proceeds.
If durable project context changes, update or create ADRs in docs/adr/ in the same change.
Record friction met while implementing in the friction-log bundle as it occurs (see FRICTION.md).


## Purpose / Big Picture

After this plan Mondo runs. An operator applies the schema with `mondo-migrate`, starts
`mondo-server` and `mondo-worker` against PostgreSQL, and an author with an API token creates
an instrument over HTTP and reads it back. Sending the same request twice with the same
`Idempotency-Key` creates one instrument and returns the same answer. The service refuses to
start against a database that lacks its migrations, answers liveness and readiness probes,
and explains its configuration without opening a connection.

The instrument here has a title, an owner, and an identity policy, and nothing else. The
point of this plan is the path a command takes and the mechanisms every later plan reuses:
who the caller is, what they may do, how a retry is recognized, how an error is reported, and
how a write becomes a row that a query returns.


## Progress

- [ ] M1: The `Instrument` aggregate with one command is declared in the domain workspace,
      generated, and proven by the domain harness and the generated conformance package.
- [ ] M2: `mondo-migrate` composes Kiroku, Keiro, and Mondo migrations into one plan, and the
      migrations test proves a fresh apply and a second apply that does nothing.
- [ ] M3: Configuration resolves through Settei with working diagnostics, and both
      executables acquire the store, validate the event stream and the projection catalog,
      and refuse to start when a migration is missing.
- [ ] M4: `POST /instruments` and `GET /instruments/{id}` work for an authenticated caller
      through the receipt seam, and fifty concurrent copies of one request create one
      instrument.
- [ ] M5: The worker projects instruments, the typed client compiles, and
      `scripts/http-conformance` runs the `instruments` Hurl suite against the real server
      and worker.


## Surprises & Discoveries

(None yet.)


## Decision Log

- Decision: The skeleton's command is "create an instrument" with a title, an owner, and an
  identity policy. Questions, drafts, and revisions belong to the next plan.
  Rationale: The smallest command that every later plan extends, and one whose retry creates
  a duplicate unless receipts work.
  Date: 2026-12-16

- Decision (provisional, open decision 7 of `docs/initial-spec.md`): Alone, a caller presents
  a bearer API token. The operator configures tokens as a mounted secret that lists, for each
  token, its SHA-256 digest, a subject reference, whether the subject is a person or an
  agent, the person an agent acts for, and whether it is an operator.
  Rationale: The specification's section 14 names API tokens for a standalone deployment. The
  port is what later plans depend on; the adapter can be replaced.
  Date: 2026-12-16

- Decision (provisional, open decision 8): One deployment serves one organization. No stream
  name, table, or route carries a tenant key.
  Rationale: The specification describes a standalone deployment as Mondo and its database.
  Adding a tenant key later would touch every stream and table, so confirm this with the
  owner before Milestone 1.
  Date: 2026-12-16

- Decision (provisional, open decision 1): `IdentityPolicy` has the values attributed,
  confidential, and anonymous. Creating an instrument with a policy other than attributed is
  rejected with the code `identity_policy_not_supported`.
  Rationale: The specification forbids building a confidential instrument before open
  decision 1 is settled. Carrying all three values now keeps the stored event stable.
  Date: 2026-12-16

- Decision: An instrument's owner is the person the caller acts for, or the caller when it
  acts for no one. The standalone authorization rule is ownership, and the publish permission
  is refused to an agent.
  Rationale: The specification's section 5 says a draft written by an agent stays a draft
  until a person with authority publishes it, and section 14 says authorization alone is
  ownership of an instrument.
  Date: 2026-12-16

- Decision: Every command route takes an `Idempotency-Key` header and goes through one
  receipt seam. A command response that renders a view waits a bounded time for the read
  model and answers `503 view_pending` when it is not reached.
  Rationale: The specification's section 11 says every command is idempotent under a
  caller-supplied key. `mori://shinzui/shiori/okf/adrs/concepts/ADR-5` solved the same
  requirement on this runtime, and its rules are adopted here.
  Date: 2026-12-16


## Outcomes & Retrospective

(To be filled during and after implementation.)


## Context and Orientation

The repository root is the working directory for every command. This plan is the second
child of
[`docs/masterplans/1-bootstrap-mondo-the-invited-spine-on-the-keiro-runtime.md`](../masterplans/1-bootstrap-mondo-the-invited-spine-on-the-keiro-runtime.md)
and starts only when
[`docs/plans/1-bootstrap-the-mondo-repository-on-the-keiro-six-package-seed.md`](1-bootstrap-the-mondo-repository-on-the-keiro-six-package-seed.md)
is complete. That plan leaves six Cabal packages with empty libraries (`mondo-core`,
`mondo-api`, `mondo-server`, `mondo-workers`, `mondo-migrations`, `mondo-client`), a Nix dev
shell, a `justfile`, the domain workspace `domain/mondo.keiro-workspace` with one empty
member, health probes, an OpenAPI generator, and the brief `docs/bootstrap-keiro.md`. Read
that brief in full before starting: it is the Seihou module's implementation contract, and
this plan carries out its workflow for one command.

The service contract is [`docs/initial-spec.md`](../initial-spec.md). An **instrument** is a
set of typed questions with an owner, one identity policy, and a state. This plan builds only
its creation.

Terms used here:

- **Aggregate**: one consistency boundary, stored as one event stream. A **command** asks it
  to change and may be refused; an **event** records an accepted change.
- **keiro-dsl**: the tool at `.bin/keiro-dsl` that checks the `.keiro` files under `domain/`
  and generates Haskell from them. A **member** is one `.keiro` file listed in the workspace
  manifest. Generated modules live under a `Generated` path segment and carry a banner; they
  are overwritten on every scaffold and never edited. **Holes** and **bindings** are modules
  the scaffolder creates once and the project then owns.
- **Cabal fragment**: the file `mondo-core/src/keiro-dsl-cabal-fragment.workspace.mondo.txt`
  that the scaffolder writes. It lists the modules, extensions, and dependencies the
  generated code needs, and is pasted whole into `mondo-core/mondo-core.cabal` after every
  scaffold.
- **Validated event stream**: the value `mkEventStream` returns when an aggregate's
  definition passes every replay-safety check. Only validated streams are given to the
  runtime.
- **Read model**: a table that queries read. A **projection** writes it from events. An
  *inline* projection runs in the transaction that appends the event; a *subscription*
  projection runs afterwards in the worker.
- **Projection catalog**: the one validated inventory of every read model and its writer,
  registered at startup with `registerProjectionCatalog`.
- **Settei**: the configuration library. A service declares its settings once and resolves
  them from files, mounted secrets, and environment variables in that order.
- **Request receipt**: a stored record that a request with a given key was carried out, so
  that a retry returns the first answer and does nothing.
- **Problem response**: an error body in the RFC 9457 shape, with a stable `code` that
  clients branch on.
- **TypeID**: an identifier with a type prefix, such as `instrument_01j...`.

Standards to read before each milestone, resolved with `mori path <uri>`:

- Milestone 1: `mori://shinzui/keiro-runtime-patterns/docs/architecture-domain-design`,
  `.../docs/keiro-service-workspaces`, `.../docs/keiro-language-versions`,
  `.../docs/architecture-spec-and-scaffolding`,
  `.../docs/architecture-generated-compilation-contract`, `.../docs/keiro-identifier-domains`,
  `.../docs/keiro-nominal-bindings`, and `.../docs/keiro-behavior-conformance`.
- Milestone 2: `.../docs/migrations-pg-migrate-model`, `.../docs/migrations-service-package`,
  `.../docs/migrations-authoring`, `.../docs/migrations-testing`,
  `.../docs/keiro-two-schema-arrangement`.
- Milestone 3: `.../docs/config-settei-service-standard`, `.../docs/keiro-runtime-assembly`,
  `.../docs/keiro-telemetry`, `.../docs/keiro-projection-catalogs`,
  `.../docs/keiro-read-models-and-projections`.
- Milestone 4: `.../docs/keiro-command-cycle-and-errors`, and in
  `mori://shinzui/haskell-jitsurei`: `docs/api-servant-routes`,
  `docs/api-rfc9457-problem-details`, `docs/api-openapi-from-types`,
  `docs/api-health-endpoints`, `docs/api-request-logging`, and
  `docs/api-opentelemetry-integration`. The blueprint's map names the problem-details
  document `api-rfc7807-problem-details`; the key is `api-rfc9457-problem-details`.
- Milestone 5: `mori://shinzui/keiro-runtime-patterns/docs/architecture-test-layout`,
  `.../docs/messaging-kiroku-subscriptions`, and
  `mori://shinzui/haskell-jitsurei/docs/api-hurl-integration-testing`.
- For all code: `mori://shinzui/haskell-jitsurei/docs/core-standards`,
  `docs/core-record-patterns`, and `docs/core-custom-prelude`.

The blueprint's reference sketches are in the `files/` directory printed by
`mori path mori://shinzui/seihou-modules/templates/haskell-keiro-service`: `Settings.hs`,
`AppConfig.hs`, `Migrations.hs`, `manifest`, `Telemetry.hs`, `Diagrams.hs`, and `Api.hs`. They
are historical and not authoritative; reconcile each with the released API. The most recent
working examples on this runtime are `mori://shinzui/shiori` (Keiro 0.27) and
`mori://shinzui/jinmyaku` (Keiro 0.26). Shiori's `shiori-core/src/Shiori/Receipt.hs`,
`shiori-server/src/Shiori/Server/Seam.hs`, and `shiori-server/src/Shiori/Server/Boot.hs` are
the closest precedents for Milestones 3 and 4. Their business rules are not Mondo's.

Facts about the released runtime, checked against the Keiro 0.28.0.0 source in
`mori://shinzui/keiro` on 2026-12-16. Confirm each against the version ADR-1 pins.

- `Keiro.Command.runCommand` appends the events a command produces to a validated stream.
  `runCommandWithSql` also runs a SQL callback in the same transaction and needs the
  `KirokuStoreResource` effect.
- `Keiro.Projection.runDomainCommandWithCatalogProjectionsGuarded` runs a command with its
  inline projections and a precondition of type
  `CatalogPreconditionContext -> Tx.Transaction (Either refusal ())`. The precondition runs
  inside the append transaction, and a `Left` rolls the append back. Shiori's
  `runGuardedCatalogCommand` in `shiori-core/src/Shiori/Command.hs` claims the request receipt
  in that precondition. Mondo's seam is built the same way, and later plans use the same
  precondition for checks against rows that other aggregates maintain.
- `Keiro.ReadModel` exports `immediateReadModel`, `positionWaitingReadModel`, and
  `runQueryWithFreshness`. `registerProjectionCatalog` replaced `registerReadModel` in 0.28.
- `Keiro.Migrations` exports `keiroMigrations`, a pg-migrate component, and
  `missingMigrations`, a read-only check used at startup. `Kiroku.Store.Migrations` exports
  `kirokuMigrations`.
- `keiro-test-support` exports `Keiro.Test.Postgres`, whose `withMigratedSuiteWith` and
  `withFreshResourceStore` give each test an isolated migrated database.

ADRs in this repository when this plan starts are
ADR-1 in `docs/adr/`, which pins the cohort and permits one source pin for build tooling
that is not on Hackage, and ADR-2, which forbids any `mondo-*` package from naming a Kikan
service package. The exact file names
are those `docs/plans/1-bootstrap-the-mondo-repository-on-the-keiro-six-package-seed.md` wrote. In other repositories,
`mori://shinzui/jinmyaku/okf/adrs/concepts/ADR-8` is the precedent for ports that the core
owns and validates by shape, and `mori://shinzui/shiori/okf/adrs/concepts/ADR-5` for request
receipts. The local Mori registry does not yet index Shiori's bundle; the record is
`docs/adr/5-make-every-write-retry-safe-under-a-caller-request-key.md` in
`mori://shinzui/shiori`.

User-level rules that apply: use `mori` to locate dependency sources, never search `/` or
`/nix/store`, write cross-repository references as `mori://` URIs, use Conventional Commits,
commit on the current branch, and stop a process only by the PID you saved when you started
it, never with `pkill` or `killall`.


## Plan of Work

**Milestone 1: the aggregate.** In `domain/mondo/shared.keiro` declare the identifiers
`InstrumentId` with prefix `instrument` and `CommandId` with prefix `command`, and the enums
`IdentityPolicy` (attributed, confidential, anonymous) and `SubjectKind` (person, agent).
Declare the subject reference as a consumer-owned nominal over text, with its Haskell type in
`mondo-core/src/Mondo/Subject.hs`: an opaque, non-empty reference of at most 256 printable
characters that Mondo never interprets. Add the member `domain/mondo/instrument.keiro` and
register it in the workspace manifest. It declares the aggregate `Instrument` with states
`Missing` and `Draft`, the command `CreateInstrument` (instrument id, owner, drafter, drafter
kind, title, identity policy, command id, time), the event `InstrumentCreated`, a rejection
when the instrument already exists, and a rejection when the policy is not attributed.
Declare the operation that routes the command to the stream named by the instrument id. Run
`just keiro-check`, then `just keiro-scaffold`, paste the Cabal fragment into
`mondo-core/mondo-core.cabal`, and remove the placeholder module `Mondo.Bootstrap`. Add the
core test suites the test-layout standard names: `mondo-core-domain` under
`mondo-core/test-domain/`, which runs the generated harness assertions and exits non-zero on
a failure, and `mondo-core-diagrams` with the `mondo-diagrams` executable, which renders the
aggregate's lifecycle to `docs/diagrams/domain-lifecycles.md` and fails when the file is
stale. Scaffold a second time and confirm that nothing changes.

**Milestone 2: migrations.** In `mondo-migrations`, export the component `mondoMigrations`,
named `mondo` and depending on `keiro`, from SQL embedded through a strict manifest at
`mondo-migrations/migrations/application/manifest`. Export `mondoPlan`, composed in the order
Kiroku, Keiro, Mondo. The first migration creates the schema `mondo`, the table
`mondo.instruments` (instrument id, owner, drafter, title, identity policy, state, created
at), and the table `mondo.command_receipts` described in Milestone 4. Add the `mondo-migrate`
executable with the pg-migrate commands `plan`, `up`, `status`, `verify`, and `new`; a bare
invocation is a usage error. Publish a `test-support` sublibrary with `visibility: public`
that exports `withMondoMigratedDatabase`, built on `Keiro.Test.Postgres`. Add the suite
`mondo-migrations-test`. Extend `just create-database` to apply the plan, and add `migrate`,
`migration-status`, `migration-verify`, and `new-migration` recipes.

**Milestone 3: configuration and assembly.** In `mondo-core` add `Mondo.App.Settings` (the
Settei declaration: database URL as a secret, application schema, HTTP port, telemetry
endpoint, the limits from the MasterPlan's Decision Log, receipt retention, view wait) and
`Mondo.App.Config` (the strict record built after settings resolve), `Mondo.Postgres.Pool`
and `Mondo.Postgres.Runner`, and `Mondo.Telemetry`. Unknown keys are rejected. In
`mondo-server` add `Mondo.Server.Config` and `Mondo.Server.Boot`, and in `mondo-workers`
`Mondo.Workers.Config`; add the executables `mondo-server` and `mondo-worker`. Each
executable handles `--describe-config`, `--explain-config`, and `--check-config` before it
acquires anything. Startup then follows the runtime-assembly order: build telemetry, open
the store with `withKirokuStore` and `keiroConnectionSettings` for the schema `mondo`, call
`missingMigrations` with `mondoPlan` and refuse to continue unless it passes, validate the
instrument event stream, validate and register the projection catalog, then serve. Declare
the read side in a member `domain/mondo/read-side.keiro`: one target for `mondo.instruments`,
one projection writer over `Instrument` events delivered by subscription, and one read model
for an instrument by id. Follow the form of `domain/jinmyaku/read-side.keiro` in
`mori://shinzui/jinmyaku` and the 0.28 syntax in the keiro-dsl documentation.

**Milestone 4: the HTTP slice.** In `mondo-core` add `Mondo.Authorization` (the permissions
`Draft`, `Publish`, `Ask`, `ReadResults`, and `Operate`, and a function that decides one for
a caller and an instrument owner) and `Mondo.Receipt`. In `mondo-api` add `Mondo.Api.Problem`,
`Mondo.Api.Auth` (the `Authenticated` marker), and `Mondo.Instrument.Api`, and mount the last
in `Mondo.Api.ServiceApi`. In `mondo-server` add `Mondo.Server.Identity` (the token adapter),
`Mondo.Server.Seam`, `Mondo.Server.RequestLog`, and `Mondo.Instrument.Handler`.

The caller type carries a subject, its kind, the person it acts for, and the operator flag.
The token adapter hashes the presented bearer token and compares digests in constant time. A
missing or unknown token is `401 unauthenticated` with one body for both.

The receipt rules, adopted from Shiori's ADR-5: a key is 1 to 128 printable ASCII
characters. `mondo.command_receipts` is keyed by a scope and the key, where the scope is the
caller's subject; a later plan adds a scope for a caller who holds a link and does not sign
in. A receipt holds the operation name, a SHA-256 fingerprint of the operation and its canonical input, a completion
flag, and the small record the answer is rendered from. It never holds the input. A completed
receipt with the same fingerprint answers from its record; a different fingerprint is
`409 request_key_conflict`. Otherwise the command runs, and the receipt is claimed in the
transaction of the first accepted append, so the change and the claim commit together. A
concurrent copy that finds the key claimed waits up to the configured view wait for the
record and answers with it. A request that changed nothing leaves no receipt and is evaluated
again on retry. A sweep in the server deletes receipts older than the retention, 24 hours by
default.

`POST /instruments` takes a title and an identity policy, mints the instrument id, runs the
command through the seam, and answers `201` with the instrument. `GET /instruments/{id}`
answers from the read model, and answers `404 instrument_not_found` both when the instrument
does not exist and when the caller does not own it. Responses are declared in the route type
with `MultiVerb`. Wire the OpenTelemetry middleware outermost and name spans by route; this
needs the `hs-opentelemetry-instrumentation-servant` fork, the one source pin ADR-1 permits.
Readiness is false until startup completes and again while the server drains.

**Milestone 5: worker, client, and black-box proof.** In `mondo-workers` add
`Mondo.Workers.Subscription` and `Mondo.Instrument.Worker`, and register the instrument
projection in `Mondo.Workers.Registry`. In `mondo-client` export client functions derived
from `Mondo.Api.ServiceApi`. Add `scripts/http-conformance`, modelled on the script of that
name in `mori://shinzui/jinmyaku`: it leases an isolated database through `scripts/keiro-test-env`,
applies the plan, writes a token file, starts the server and the worker and records their
PIDs, waits for readiness, runs the Hurl suites, stops both by PID, and releases the
database. Add `tests/api/instruments.hurl` and register it as the suite `instruments` in
`hurl-workbench.dhall`. Add the server and workers test suites. Extend `just check` with the
new gates and add a "Run locally" section to `README.md`.


## Concrete Steps

Milestone 1:

```bash
nix develop -c just keiro-check
nix develop -c just keiro-scaffold
nix develop -c cabal test mondo-core:mondo-core-domain
nix develop -c just keiro-conformance
nix develop -c just keiro-scaffold
git status --short mondo-core/src
```

The last command prints nothing: a second scaffold changes no file.

Milestone 2:

```bash
nix develop -c cabal run mondo-migrate -- plan
nix develop -c cabal test mondo-migrations:mondo-migrations-test
```

`plan` needs no database and lists the Kiroku migrations, then Keiro's, then Mondo's.

Milestone 3, in one shell with PostgreSQL started by `process-compose -f process-compose.yaml up`
in another:

```bash
nix develop -c just create-database
nix develop -c cabal run mondo-server -- --check-config
nix develop -c cabal run mondo-server -- --describe-config
```

Milestone 4 and 5:

```bash
nix develop -c cabal test mondo-server:mondo-server-test
nix develop -c cabal test mondo-workers:mondo-workers-test
nix develop -c just openapi
nix develop -c ./scripts/http-conformance
nix develop -c just check
```

A manual round trip against a server on port 8080, with a token the operator configured:

```bash
curl -s -X POST http://127.0.0.1:8080/instruments \
  -H "Authorization: Bearer $MONDO_TOKEN" -H 'Idempotency-Key: demo-1' \
  -H 'Content-Type: application/json' \
  -d '{"title":"Readiness check","identityPolicy":"attributed"}'
```

```text
{"instrumentId":"instrument_01...","title":"Readiness check","identityPolicy":"attributed","state":"draft"}
```

Repeating the command returns the same body with the same `instrumentId`. Field names are
this plan's to choose; record the final ones in the OpenAPI document.

Commit after each milestone with a Conventional Commit message and these trailers:

```text
MasterPlan: docs/masterplans/1-bootstrap-mondo-the-invited-spine-on-the-keiro-runtime.md
ExecPlan: docs/plans/2-stand-up-the-runtime-walking-skeleton-with-one-instrument-command-end-to-end.md
Intention: intention_01m9yp1pqterkam6e98prekvdy
```


## Validation and Acceptance

The plan is accepted when `nix develop -c just check` and `nix develop -c ./scripts/http-conformance`
exit zero, and these behaviors hold:

- `mondo-migrate up` on an empty database applies every migration, and a second `up` reports
  no work. `mondo-migrate` with no command exits with a usage error.
- `mondo-server` started against a database with no migrations exits with a message that
  names the pending migrations, and opens no port.
- `mondo-server --check-config` with an unknown key in the configuration file exits non-zero
  and names the key. No diagnostic prints the database URL or a token.
- `GET /health/live` answers 200 as soon as the process runs. `GET /health/ready` answers 503
  before startup completes and while draining, and 200 otherwise.
- `POST /instruments` without a token, and with an unknown token, answers 401 with the same
  problem body.
- `POST /instruments` with `"identityPolicy":"confidential"` answers 422 with the code
  `identity_policy_not_supported`, and no instrument exists afterwards.
- A server test sends fifty concurrent copies of one `POST /instruments` with one key. One
  `InstrumentCreated` event exists afterwards, and every copy received the same instrument
  id.
- The same key with a different title answers 409 with the code `request_key_conflict`.
- `GET /instruments/{id}` returns the instrument to its owner and 404 to another caller.
- With the worker stopped, `POST /instruments` answers `503 view_pending`, and after the
  worker starts the same request with the same key answers 201 with the same id.
- `just keiro-conformance` passes, and `just openapi-check` passes with the two new routes in
  `docs/openapi.json`.

Write an ADR for each of: caller identity and standalone tokens, authorization by ownership,
request receipts, and the instrument stream and identifier prefixes. Use the handles
`okf id next docs/adr --profile docs/adr/profile.dhall ADR` returns.


## Idempotence and Recovery

Scaffolding is safe to repeat and must be byte-stable. If a scaffold run refuses, it changes
nothing; read its diagnostic and fix the `.keiro` source, never the generated file.
Migrations are forward-only: to change a migration that has been applied locally, drop the
development database and run `just create-database` again; never edit a migration that has
been committed. `scripts/http-conformance` creates and drops only its own leased database.
If it is interrupted, stop the two processes by the PIDs it recorded and release the lease
with `scripts/keiro-test-env`.


## Interfaces and Dependencies

Prerequisite: `docs/plans/1-bootstrap-the-mondo-repository-on-the-keiro-six-package-seed.md` is Complete.

Libraries added inside the pinned cohort: `keiro`, `keiro-core`, `keiki`, `keiki-codec-json`,
`kiroku-store`, `keiro-migrations`, `kiroku-store-migrations`, `pg-migrate`, `pg-migrate-cli`,
`keiro-test-support`, `shibuya-core`, `shibuya-kiroku-adapter`, `settei` and its `-env`,
`-yaml`, and `-optparse-applicative` companions, `hasql` and its pool and transaction
packages, `effectful`, `mmzk-typeid`, `crypton`, `servant` and `servant-server`, `warp`,
`servant-client`, and the `hs-opentelemetry` packages. Read each one's source through `mori`
before use.

What later plans depend on, by full module path:

- `Mondo.Subject`: `Subject`, `SubjectKind`, and `Caller` (subject, kind, the person acted
  for, operator flag), with `callerOwner :: Caller -> Subject`.
- `Mondo.Authorization`: `Permission (Draft, Publish, Ask, ReadResults, Operate)` and
  `authorize :: Caller -> Permission -> Subject -> Decision`, where the third argument is the
  instrument's owner.
- `Mondo.Receipt` and `Mondo.Server.Seam`: the one function through which a handler runs a
  command under a request key and renders its answer.
- `Mondo.Api.Problem`: the problem type and its media type, and the codes
  `unauthenticated`, `forbidden`, `instrument_not_found`, `request_key_conflict`,
  `identity_policy_not_supported`, `view_pending`, and `dependency_unavailable`.
- `Mondo.Api.Auth`: the `Authenticated` marker placed on each route field.
- `Mondo.App.Config.AppConfig`, `Mondo.Postgres.Runner`, and `Mondo.Server.Boot`.
- `Mondo.Migrations.mondoPlan` and `mondo-migrations:test-support`.
- `Mondo.Workers.Registry`, where each later plan registers its workers.
- The `Instrument` aggregate in `domain/mondo/instrument.keiro`, the read-side member
  `domain/mondo/read-side.keiro`, and the tables `mondo.instruments` and
  `mondo.command_receipts`.
- `scripts/http-conformance` and the Hurl suite registry in `hurl-workbench.dhall`.
