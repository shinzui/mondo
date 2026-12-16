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
  reviews:
    - model: "gpt-6.3-astra"
      harness: "codex-cli"
      at: 2026-12-16T09:46:29Z
      verdict: "changes-requested"
      note: "The guarded runner needs an inline owner. Exercise lost responses and separate operator authority from ownership."
  revisions:
    - model: "gpt-6.3-astra"
      harness: "codex-cli"
      at: 2026-12-16T09:56:45Z
      mode: "update"
      note: "Add inline command authority, complete behavior witnesses, atomic retry recovery and runtime assembly checks."
    - model: "gpt-6.2-sol"
      harness: "codex-cli"
      at: 2026-12-16T12:48:21Z
      mode: "implement"
      note: "Implement and verify the standalone instrument command and runtime seam."
    - model: "gpt-6.2-sol"
      harness: "codex-cli"
      at: 2026-12-16T15:44:09Z
      mode: "implement"
      note: "Record owner approval and advance the Instrument implementation."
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
`Idempotency-Key` creates one instrument and returns the same instrument identity within the
supported retry window. The service refuses to
start against a database that lacks its migrations, answers liveness and readiness probes,
and explains its configuration without opening a connection.

The instrument here has a title, an owner, and an identity policy, and nothing else. The
point of this plan is the path a command takes and the mechanisms every later plan reuses:
who the caller is, what they may do, how a retry is recognized, how an error is reported, and
how a write becomes a row that a query returns.


## Progress

- [x] M1 (2026-12-16): The domain and diagram suites passed. The generated
      conformance gate verified all three witnesses, and a disposable copy with the
      duplicate-create witness removed failed with one missing key. Two scaffolds
      were byte-identical. Keiro reported the workspace namespace change as replay-neutral.
- [x] M2 (2026-12-16): The plan listed 17 Kiroku, 35 Keiro and one Mondo migration.
      PostgreSQL applied all 53 on a fresh database and the second run applied none.
      Bare invocation stopped with a usage error. The isolated migration suite
      confirmed schema ownership and refused a mismatched checksum. Editing SQL
      in a disposable checkout also changed the checksum printed by the rebuilt CLI.
- [x] M3 (2026-12-16): The server and worker resolved configuration and shared one
      catalog contract. On an isolated empty database both refused startup and
      named pending migrations. On migrated PostgreSQL the server reported ready
      and returned 503 while draining. Static configuration description skipped
      a missing YAML file, explanation redacted secrets, and checking an unknown
      key returned exit 4. The full repository check and repeated scaffold passed.
- [x] M4 implementation (2026-12-16): On a migrated lease with explicit test settings,
      fifty concurrent create requests returned the same ID and wrote one event.
      The acceptance runner also confirmed rollback, recovery after a lost
      response, silent rejection, expiry, a changed title, changed delegation,
      and receipt verification across a fingerprint key rotation.
- [x] M4 owner review (2026-12-16): The owner approved the 24-hour retry window and
      configurable payload limits as proposed.
- [x] M5 implementation (2026-12-16): The worker advanced its durable checkpoint
      and recovered the stalled create. Restart and redelivery left the view rows
      unique. The health and Instrument Hurl suites passed, and the typed client
      decoded both a successful response and a 409 problem. A loopback OTLP
      collector observed the server trace ID in the worker's span link.


## Surprises & Discoveries

- The released OpenTelemetry API can trace a bounded set of route templates and
  use W3C propagation directly. The Servant instrumentation adapter is outside
  the Hackage cohort. This slice mounts its route instrumentation through the
  released API and verifies the link to the separate worker provider.

- The seeded explicit module root doubled the context namespace. The workspace now
  derives `Mondo` from its context. Keiro reports a consumer-build advisory and
  no replay impact. See FRIC-2 in `docs/friction-log/`.
- Keiro 0.28 requires a binding module separate from the nominal types when
  scaffolded binding code imports those types. The consumer bindings are
  composed in `Mondo.Bindings`.
- Hackage allowed Keiro 0.28 with Effectful 2.6.1.0, but `Keiro.Workflow.Recording`
  requires the Effectful 2.7 `LocalEnv` shape. [ADR-5](../adr/5-pin-the-effectful-2-7-runtime-cohort.md)
  keeps the original snapshot and pins the compatible releases. See FRIC-3.
- The released Cabal fragment omits `containers` even though the generated behavior
  contract imports it. The core library declares that direct dependency. See FRIC-4.
- The generated history codec accepts legacy ID text by design. Mondo's new streams
  have no such history. The hand-owned Instrument stream validates generated ID
  values at event admission while preserving the generated wire format.


## Decision Log

- Decision: The skeleton's command is "create an instrument" with a title, an owner, and an
  identity policy. Questions, drafts, and revisions belong to the next plan.
  Rationale: The smallest command that every later plan extends, and one whose retry creates
  a duplicate unless receipts work.
  Date: 2026-12-16

- Decision (owner-approved for the invited service, open decision 7 of `docs/initial-spec.md`): Alone, a caller presents
  a bearer API token. The operator configures tokens as a mounted secret that lists, for each
  token, its SHA-256 digest, a subject reference, whether the subject is a person or an
  agent, the person an agent acts for, and whether it is an operator.
  Rationale: The specification's section 14 names API tokens for a standalone deployment. The
  port is what later plans depend on; the adapter can be replaced.
  Date: 2026-12-16

- Decision (owner-approved for the invited service, open decision 8): One deployment serves one organization. No stream
  name, table, or route carries a tenant key.
  Rationale: The specification describes a standalone deployment as Mondo and its database.
  A tenant key would affect every stream and table. The owner approved this deployment
  model before Milestone 1.
  Date: 2026-12-16

- Decision (provisional, open decision 1): `IdentityPolicy` has the values attributed,
  confidential, and anonymous. Creating an instrument with a policy other than attributed is
  rejected with the code `identity_policy_not_supported`.
  Rationale: The specification forbids building a confidential instrument before open
  decision 1 is settled. Carrying all three values now keeps the stored event stable.
  Date: 2026-12-16

- Decision: An instrument's owner is the person the caller acts for, or the caller when it
  acts for no one. The standalone authorization rule is ownership, and the publish permission
  is refused to an agent. Without delegated ownership an agent's own draft has
  no human publisher under this adapter. Prove delegated drafting and human publication
  with separate tokens. Ownership transfer remains outside this slice.
  Rationale: The specification's section 5 says a draft written by an agent stays a draft
  until a person with authority publishes it, and section 14 says authorization alone is
  ownership of an instrument.
  Date: 2026-12-16

- Decision: Every command route takes an `Idempotency-Key` header and goes through one
  receipt seam. A command response that renders a view waits a bounded time for the read
  model and answers `503 view_pending` when it is not reached.
  Rationale: The specification's section 11 says every command is idempotent under a
  caller-supplied key. `mori://shinzui/shiori/okf/adrs/concepts/ADR-5` solved the same
  requirement on this runtime, and its receipt pattern is adapted here with keyed fingerprints and
  atomic recovery.
  Date: 2026-12-16


Revision 2026-12-16. Supply the guarded runner's inline group and prove complete
behavior witnesses, retry recovery, migration refusal, and real HTTP and worker wiring.

## Outcomes & Retrospective

The HTTP and worker gates ran against a clone prepared and verified by Hinagata.
The runner captured the migration plan, the write and lookup, the durable
checkpoint, replay, and the OTLP link from the request to worker delivery.
It checked that the exported spans omitted the tested titles and raw paths.
The migration and replay evidence follows
`mori://shinzui/keiro-runtime-jitsurei/docs/runtime-walkthrough`. The worker
replayed by rewinding the fixture subscription checkpoint before restarting.
The lease reported `LeaseReleased` after the child exited.

The acceptance test supplies explicit retry and request-body settings. The
owner approved the proposed deployment defaults. Both repository gates passed.

FRIC-2 is accepted with the verified context-derived module root. FRIC-3 is
accepted with the published Effectful 2.7 pin. FRIC-4 is accepted with a direct
`containers` dependency in the curated stanza. See [the friction log](../friction-log/index.md).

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
  `mori://shinzui/keiro-runtime-patterns/docs/keiro-service-workspaces`,
  `mori://shinzui/keiro-runtime-patterns/docs/keiro-language-versions`,
  `mori://shinzui/keiro-runtime-patterns/docs/architecture-spec-and-scaffolding`,
  `mori://shinzui/keiro-runtime-patterns/docs/architecture-generated-compilation-contract`,
  `mori://shinzui/keiro-runtime-patterns/docs/keiro-identifier-domains`,
  `mori://shinzui/keiro-runtime-patterns/docs/keiro-nominal-bindings`, and
  `mori://shinzui/keiro-runtime-patterns/docs/keiro-behavior-conformance`.
- Milestone 2: `mori://shinzui/keiro-runtime-patterns/docs/migrations-pg-migrate-model`,
  `mori://shinzui/keiro-runtime-patterns/docs/migrations-service-package`,
  `mori://shinzui/keiro-runtime-patterns/docs/migrations-authoring`,
  `mori://shinzui/keiro-runtime-patterns/docs/migrations-testing`,
  `mori://shinzui/keiro-runtime-patterns/docs/keiro-two-schema-arrangement`.
- Milestone 3: `mori://shinzui/keiro-runtime-patterns/docs/config-settei-service-standard`,
  `mori://shinzui/keiro-runtime-patterns/docs/keiro-runtime-assembly`,
  `mori://shinzui/keiro-runtime-patterns/docs/keiro-telemetry`,
  `mori://shinzui/keiro-runtime-patterns/docs/keiro-projection-catalogs`,
  `mori://shinzui/keiro-runtime-patterns/docs/keiro-read-models-and-projections`.
- Milestone 4: `mori://shinzui/keiro-runtime-patterns/docs/keiro-command-cycle-and-errors`, and in
  `mori://shinzui/haskell-jitsurei`: `mori://shinzui/haskell-jitsurei/docs/api-servant-routes`,
  `mori://shinzui/haskell-jitsurei/docs/api-rfc9457-problem-details`,
  `mori://shinzui/haskell-jitsurei/docs/api-openapi-from-types`,
  `mori://shinzui/haskell-jitsurei/docs/api-health-endpoints`,
  `mori://shinzui/haskell-jitsurei/docs/api-request-logging`, and
  `mori://shinzui/haskell-jitsurei/docs/api-opentelemetry-integration`. The blueprint's map names
  the problem-details
  document `api-rfc7807-problem-details`; the key is `api-rfc9457-problem-details`.
- Milestone 5: `mori://shinzui/keiro-runtime-patterns/docs/architecture-test-layout`,
  `mori://shinzui/keiro-runtime-patterns/docs/messaging-kiroku-subscriptions`, and
  `mori://shinzui/haskell-jitsurei/docs/api-hurl-integration-testing`.
- For all code: `mori://shinzui/haskell-jitsurei/docs/core-standards`,
  `mori://shinzui/haskell-jitsurei/docs/core-record-patterns`, and
  `mori://shinzui/haskell-jitsurei/docs/core-custom-prelude`.

The blueprint's reference sketches are in the `files/` directory printed by
`mori path mori://shinzui/seihou-modules/seihou/blueprints/haskell-keiro-service`: `Settings.hs`,
`AppConfig.hs`, `Migrations.hs`, `manifest`, `Telemetry.hs`, `Diagrams.hs`, and `Api.hs`. They
are historical and not authoritative; reconcile each with the released API. The most recent
working examples on this runtime are `mori://shinzui/shiori` (Keiro 0.27) and
`mori://shinzui/jinmyaku` (Keiro 0.26). Shiori's `shiori-core/src/Shiori/Receipt.hs`,
`shiori-server/src/Shiori/Server/Seam.hs`, and `shiori-server/src/Shiori/Server/Boot.hs` are
the closest precedents for Milestones 3 and 4. Their business rules are not Mondo's.

Facts about the released runtime, checked against the Keiro 0.28.0.0 source in
`mori://shinzui/keiro` on 2026-12-16. Confirm each against the version the cohort decision pins.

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

The [context decision](../adr/mondo-bounded-context.md) distinguishes an author,
the person responsible for an instrument and the respondent. Read the cohort and
ports decisions adopted in `docs/adr/` by the prerequisite. Keep all Kikan packages out.
In other repositories,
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

**Milestone 1: the aggregate.** Before generating, specify who can create, what
`InstrumentCreated` establishes, and how duplicate creation, unsupported policy
and a losing concurrent create behave. Use generated nominal identifiers directly.
Reject wrong prefix, noncanonical text and wrong UUID version in HTTP, stored codecs
and fixtures. Use validated domain types for titles, subject references and request
keys. Follow `mori://shinzui/keiro-runtime-patterns/docs/keiro-identifier-domains`
and `mori://shinzui/keiro-runtime-patterns/docs/architecture-vertical-slice-modules`.
Keep commands imperative and accepted events in the past tense. Declare expressible
guards, writes and transitions in Language 6 and give each necessary hand-owned hole
a reason and a witness.

In `domain/mondo/shared.keiro` declare the identifiers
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
stale. Compare the full output of two scaffolds including the ledger, bindings
and witnesses. Keep the conformance package auxiliary. Extend the seeded
`keiro-conformance` recipe to run the command below for every domain slice. Remove
one witness in a disposable copy, demonstrate failure and restore it. Run the gate
and diagram freshness in `just check`. For a changed workspace, run
`just keiro-diff` against its accepted baseline after editing and before committing,
review replay impact and preserve historical goldens. Generated Haskell follows the
emitted compilation contract. Keep its extensions and complete Cabal fragment intact.

```bash
cabal test keiro-mondo-conformance:conformance --test-options=--behavior-complete --test-show-details=direct
```

**Milestone 2: migrations.** In `mondo-migrations`, export the component `mondoMigrations`,
named `mondo` and depending on `keiro`, from SQL embedded through a strict manifest at
`mondo-migrations/migrations/application/manifest`. Export `mondoPlan`, composed in the order
Kiroku, Keiro, Mondo. The first migration creates the schema `mondo`, the table
`mondo.instruments` (instrument id, owner, drafter, title, identity policy, state, created
at), and the table `mondo.command_receipts` described in Milestone 4. Create a separate
`mondo.instrument_state` command index with instrument, owner and policy. This is
the synchronous target that the guarded create requires, later extended for admission.
Embed the manifest with the pg-migrate recompilation plugin. Prove changed SQL
invalidates the build and a checksum mismatch blocks verification in a test clone. Add the `mondo-migrate`
executable with the pg-migrate commands `plan`, `up`, `status`, `verify`, and `new`; a bare
invocation is a usage error. Publish a `test-support` sublibrary with `visibility: public`
that exports `withMondoMigratedDatabase`, built on `Keiro.Test.Postgres`. Add the suite
`mondo-migrations-test`. Extend `just create-database` to apply the plan, and add `migrate`,
`migration-status`, `migration-verify`, and `new-migration` recipes.

**Milestone 3: configuration and assembly.** In `mondo-core` use `Mondo.App.Config`
for separate Settei settings and strict runtime records, with `Mondo.Postgres.Pool`
and `Mondo.Postgres.Runner` for database access. Declare database URL and receipt
fingerprint key as secrets, application schema, HTTP port, telemetry endpoint, retry
horizon and view wait. Provisional limits are 200 questions, 100 options, 10,000 text
characters, 1,000 subjects and 1 MiB per request. Unknown keys are rejected. In
`mondo-server` add `Mondo.Server.Config` and `Mondo.Server.Boot`, and in `mondo-workers`
`Mondo.Workers.Config`; add the executables `mondo-server` and `mondo-worker`. Each
executable handles `--describe-config`, `--explain-config`, and `--check-config` before it
acquires anything. The executable entry points supply `mondoPlan`. Before opening the store,
run the read-only `missingMigrations` handshake and require `handshakePassed`,
including ledger integrity. In both processes bracket real tracer and meter providers,
flush on shutdown, propagate W3C context and supply runtime metrics. Use
`withKirokuStore` with schema initialization off and `keiroConnectionSettings` adding
`mondo` to the search path. Keep `kiroku` as store schema and `keiro` as runtime
schema. Validate each stream and register a single validated projection catalog before
serving or consuming. In `domain/mondo/read-side.keiro` declare separate owners and
rebuild groups for the inline `instrument_state` index and the subscription-driven
`instruments` view. Give the latter a durable cursor and position-waiting query.
A guarded command with no inline group fails before its precondition runs.
Follow the form of `domain/jinmyaku/read-side.keiro` in
`mori://shinzui/jinmyaku` and the 0.28 syntax in the keiro-dsl documentation.

**Milestone 4: the HTTP slice.** In `mondo-core` add `Mondo.Authorization` (the permissions
`Draft`, `Publish`, `Ask` and `ReadResults` checked against the owner, plus a separate
operator check) and `Mondo.Receipt`. In `mondo-api` add `Mondo.Api.Problem`,
`Mondo.Api.Auth` (the `Authenticated` marker), and `Mondo.Instrument.Api`, and mount the last
in `Mondo.Api.ServiceApi`. In `mondo-server` add the token adapter in `Mondo.Server.App`,
structured request logging there, `Mondo.Server.Seam` and `Mondo.Instrument.Handler`.

The caller type carries a subject, its kind, the person it acts for, and the operator flag.
Use the authenticated actor for receipt scope, including kind. Bind the
delegated owner in the fingerprint. The operator flag alone authorizes `Operate`,
without creating an instrument or bypassing ownership. Never infer delegation from
request data. The token adapter hashes the presented bearer token and compares digests in constant time. A
missing or unknown token is `401 unauthenticated` with one body for both.

Use a 1 to 128 printable ASCII character key. Store a keyed fingerprint of canonical
operation, target, delegation and request input under the actor and key. Exclude minted
IDs and server time. Use a separate secret and retain verification keys for the retry
window. Never persist raw bodies, tokens or a guessable hash of a small answer.
After current authentication, authorization and removal checks, a matching receipt
returns its disposition and resource identity. Different input yields
`409 request_key_conflict`. Match the winner even if a concurrent attempt was refused.

Commit sufficient evidence to reconstruct acceptance with the append. In the guarded
transaction check the winning key, claim it and persist the stable result. Use the
inline writer's recorded event to retain the committed position where needed. Prove
rollback of both on failure. Keep callbacks bounded, repeatable and local to the
transaction. Never nest appends or acquire further stream or group locks. The runtime
skips the callback for silent rejections and no-ops. Recheck any winning receipt,
otherwise reevaluate those outcomes on retry. A bounded post-commit wait that times
out returns `503 view_pending`. Retry only the read at the stored position. Sweep
completed receipts after the published retry horizon (24 hours by default). A key
after expiry represents new intent. Removal takes precedence over receipt retention.

`POST /instruments` takes a title and an identity policy, mints the instrument id, runs the
command through the seam, and answers `201` with the instrument. `GET /instruments/{id}`
answers from the read model, and answers `404 instrument_not_found` both when the instrument
does not exist and when the caller does not own it. Extend the existing `Mondo.Api.ServiceApi`
NamedRoutes record with
`MultiVerb` alternatives. Exercise the derived client, schema and handlers together.
Use `application/problem+json` with `type`, `title`, `status`, safe `detail`, `code`
and `retryable` for errors including routing, authentication and malformed JSON.
Test library-defined exceptions separately, including Relay pagination 400s
when lists arrive. Keep the library's probe responses and required nullable `failingSince`. Send a Bearer
challenge on 401. Trace outermost by route template, then log one structured record
per included request without probe noise, headers, raw paths, request bodies or secrets.
Compile the mounted API against released instrumentation first. If coverage is missing,
verify the fork against the registry and upstream tags, justify any immutable exception
in the cohort decision and isolate it to the server. Never copy a precedent's pin.
Keep the seed’s injectable `mkApp` probes, bound the database readiness check,
keep liveness process-only and retain the threaded health test. Readiness is false until startup
completes and again while the server drains.

Use a migrated handler test with a controlled catalog consumer to advance the view
for M4. Prove the committed receipt and the timeout path with that consumer paused.
The production subscription and black-box test follow in M5.

**Milestone 5: worker, client, and black-box proof.** In `mondo-workers` add
`Mondo.Workers.Subscription` and `Mondo.Instrument.Worker`, and register the Shibuya-supervised instrument
projection in `Mondo.Workers.Registry`. In `mondo-client` export client functions derived
from `Mondo.Api.ServiceApi`. Add `scripts/http-conformance`, modelled on the script of that
name in `mori://shinzui/jinmyaku`: wire migration up/verify hooks and explicit revisions in
`hinagata.yaml` first.
The runner leases an isolated clone through `scripts/keiro-test-env`, maps the
child PG fields into both processes, verifies the full plan, writes a token file, starts the server
and the worker and records their
PIDs, waits for readiness, runs the Hurl suites, stops both by PID, and releases the
database. Retain the seeded health suite. Add `tests/api/instruments.hurl` and register it as the
suite `instruments` in
`hurl-workbench.dhall`. Add the server and workers test suites. Extend `just check` with the
new gates and add a "Run locally" section to `README.md`.


## Concrete Steps

Milestone 1:

```bash
nix develop -c just keiro-check
nix develop -c just keiro-scaffold
nix develop -c cabal test mondo-core:mondo-core-domain
nix develop -c just keiro-conformance
first=$(mktemp -d)
cp -R mondo-core/src "$first/src"
nix develop -c just keiro-scaffold
diff -ru "$first/src" mondo-core/src
```

The comparison prints nothing even when the first scaffold is still uncommitted.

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
- Once listening, `GET /health/live` answers 200 independent of dependencies. `GET /health/ready` answers 503
  while dependencies are unavailable or draining, and 200 when ready.
- `POST /instruments` without a token, and with an unknown token, answers 401 with the same
  problem body.
- `POST /instruments` with `"identityPolicy":"confidential"` answers 422 with the code
  `identity_policy_not_supported`, and no instrument exists afterwards.
- Compare with `mori://shinzui/keiro-runtime-jitsurei/docs/runtime-walkthrough`.
  Capture an isolated migration plan, schema ownership, create, worker checkpoint,
  replay and query. A redacted trace links request and worker with both providers
  flushed. Restart the worker and redeliver one event. Its row remains unique.
- Crash before commit and verify neither event nor receipt exists. Lose the response
  immediately after commit, then recover the same id with no second event. Prove
  silent refusals write nothing, expiry admits a new intent and rotating delegation
  cannot read a previous owner's receipt.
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
Use a new forward migration for a committed change. Test uncommitted revisions
in a fresh isolated clone. `scripts/http-conformance` creates and drops only its own leased database.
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
- `Mondo.Authorization`: `Permission (Draft, Publish, Ask, ReadResults)` and
  `authorize :: Caller -> Permission -> Subject -> Decision`, where the third argument is the
  instrument's owner. Use `authorizeOperator :: Caller -> Decision` for `Operate`.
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
  `domain/mondo/read-side.keiro`, and the tables `mondo.instruments`, `mondo.instrument_state` and
  `mondo.command_receipts`.
- `scripts/http-conformance` and the Hurl suite registry in `hurl-workbench.dhall`.
