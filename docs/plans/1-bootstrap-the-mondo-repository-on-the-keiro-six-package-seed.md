---
id: 1
slug: bootstrap-the-mondo-repository-on-the-keiro-six-package-seed
title: "Bootstrap the Mondo repository on the Keiro six-package seed"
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
      note: "Distinguish the TAN recipe, check seed extensions and fixtures, and make the fresh-clone gate reproducible."
  revisions:
    - model: "gpt-6.3-astra"
      harness: "codex-cli"
      at: 2026-12-16T09:56:45Z
      mode: "update"
      note: "Specify seed ownership, profile adoption, Haskell defaults, fixture validation and clean checkout checks."
    - model: "gpt-6.2-sol"
      harness: "codex-cli"
      at: 2026-12-16T12:35:56Z
      mode: "implement"
      note: "Apply and verify the Keiro repository seed and shared gates."
---

# Bootstrap the Mondo repository on the Keiro six-package seed

This ExecPlan is a living document. The sections Progress, Surprises & Discoveries,
Decision Log, and Outcomes & Retrospective must be kept up to date as work proceeds.
If durable project context changes, update or create ADRs in docs/adr/ in the same change.
Record friction met while implementing in the friction-log bundle as it occurs (see FRICTION.md).


## Purpose / Big Picture

Mondo is specified and not built. After this plan, a contributor with a fresh clone runs one
command, `nix develop -c just check`, and it passes: six Haskell packages build and their
tests pass, the health and OpenAPI suites run, the domain workspace checks under a pinned
`keiro-dsl`, the documentation bundles validate, and a script confirms that no package names
a Kikan service. Nothing about instruments exists yet. This plan claims only that the tooling
and the module structure work, so that the next plan can start on the domain at once.


## Progress

- [x] M1 (2026-12-16): Seihou applied the six-package seed. Build, both test suites
      (seven tests), OpenAPI freshness, Hurl doctor/validate/render and the bootstrap
      fixture plan passed. Both test suites passed again after aligning the Cabal defaults.
- [x] M2 (2026-12-16): The 21-package probe failed at 22:08:52 UTC and solved at
      22:08:53 UTC on 2026-12-12. The workspace solved on that snapshot. Cabal installed
      `keiro-dsl` 0.28.0.0 under `.bin/`, and the empty Language 6 workspace passed.
- [x] M3 (2026-12-16): `nix develop -c just check` passed in a fresh clone of
      `bbebed8` with no project-local generator and left its Git status clean. Both
      profiled bundles, the Mori inventory, the declared and resolved dependency
      checks and the non-writing treefmt derivation passed.


## Surprises & Discoveries

- The domain review confirmed that Instrument guards publication by draft sequence,
  Invitation needs a unique respondent reservation, and Response admission needs the
  current Instrument and Invitation state in the append transaction. The response path
  distinguishes skips from blanks, and removal suppresses reads and replay before deleting.
- The Hackage upload for the last package in the probed cohort, `keiro-dsl`, gives
  the exact index boundary. The immediately preceding second cannot select the release.


## Decision Log

- Decision: Apply `haskell-keiro-project`, which applies `nix-haskell-flake` as its
  dependency. Do not apply `nix-haskell-flake` alone and do not run the
  `haskell-keiro-service` blueprint agent.
  Rationale: The project owner asked for the Seihou Keiro scaffolding on 2026-12-16. The
  recipe `mori://tan/tan-seihou-modules/seihou/recipes/tan-keiro-project` enforces
  `topagentnetwork` ownership and includes repository initialization. This existing
  `shinzui/mondo` checkout needs only the generic module and its dependencies.
  Date: 2026-12-16

- Decision: Keep the existing `README.md` and `mori.dhall`, and pass `mori.generate=false`.
  Rationale: Both are authored and committed, and `mori.dhall` carries the project's stable
  identity. The seed preserves existing files. The package inventory is
  added to the existing `mori.dhall` by hand in Milestone 3.
  Date: 2026-12-16

- Decision: Pass `nix.okf=true` in the first run.
  Rationale: Milestone 3 validates OKF bundles from inside the dev shell. Shiori's first plan
  found that enabling it at the start avoids a second run of the flake module.
  Date: 2026-12-16

- Decision: Keep the BSD-3-Clause `LICENSE` files and Cabal `license` fields the seed writes.
  Rationale: License files are managed. Cabal files are project-owned seeds. Whether and how Mondo
  is distributed is
  open decision 11 of `docs/initial-spec.md`, and this plan does not settle it. The repository
  stays private.
  Date: 2026-12-16

- Decision: Name new ADR files `<N>-<slug>.md`, name the bundle `adrs`, and pin both OKF bundles
  to the okf-profiles release that `agents/skills/exec-plan/record-friction.ts` pins.
  Rationale: This matches how the friction script names entries, matches the bundle name used
  in cross-repository handles such as `mori://shinzui/jinmyaku/okf/adrs/concepts/ADR-1`, and
  keeps the repository on one profile release.
  Date: 2026-12-16


Revision 2026-12-16. Validate the generic module and blueprint separately, retain
the existing domain decision and close the gap between seed defaults and the Haskell
and fixture checks promised to the next child.

## Outcomes & Retrospective

EP-1 is complete. The six-package seed builds and its seven health and schema
tests pass. The generated schema has both health routes. Removing one route
made the freshness check fail, and regeneration restored the file. Disposable
Cabal files demonstrated rejection of a Kikan sublibrary imported through a
conditional common stanza, an API dependency on server, and a workers
dependency on API.

Process Compose started the local PostgreSQL server and `just create-database`
created `mondo`. `just fixture-with` printed `ready` and Hinagata reported
`LeaseReleased`. The project-owned stop command shut down that instance.

[ADR-1](../adr/mondo-bounded-context.md) preserves the agreed domain boundaries.
[ADR-2](../adr/2-pin-the-runtime-cohort-to-published-releases.md) records the
release solve. [ADR-3](../adr/3-keep-mondo-packages-free-of-kikan-bindings.md)
records the dependency rule. Mori resolves the adopted decision and friction
record by handle. FRIC-1 in `docs/friction-log/` was accepted with the portable
hash-pinned registry expression.


## Context and Orientation

The repository root is the working directory for every command. On 2026-12-16 it contains
`docs/initial-spec.md` (the service contract), `README.md`, `mori.dhall` (the project's
declaration for Mori, the portfolio's project registry), `mina.kdl`, `.seihou/` (state of the
Seihou scaffolding tool), `.gitignore`, and the planning skills under `agents/skills/`. There
is no `cabal.project`, no `flake.nix`, no `justfile`, and one plain decision in `docs/adr/`. This plan is the
first child of
[`docs/masterplans/1-bootstrap-mondo-the-invited-spine-on-the-keiro-runtime.md`](../masterplans/1-bootstrap-mondo-the-invited-spine-on-the-keiro-runtime.md).

Terms used here:

- **Seihou** is a scaffolding tool (`seihou` on `PATH`, version 0.16.0.2 on 2026-12-16). A
  Seihou *module* is a set of file templates and variables. `.seihou/manifest.json` records
  which modules were applied. A *managed* file is regenerated when the module is updated. A
  *seed* file is created once and then belongs to the project.
- **`nix-haskell-flake`** (0.42.0 installed) generates `flake.nix`, `flake.lock`,
  `nix/*.nix`, `.envrc`, `fourmolu.yaml`, `process-compose.yaml`, formatting through treefmt,
  and pre-commit hooks, on GHC 9.12.4. Its README is in the directory printed by
  `mori path mori://shinzui/seihou-modules/seihou/modules/nix-haskell-flake`.
- **`haskell-keiro-project`** (0.4.1 installed) depends on `nix-haskell-flake` with
  PostgreSQL and process-compose turned on. It adds `cabal.project`; six packages named
  `mondo-core`, `mondo-api`, `mondo-server`, `mondo-workers`, `mondo-migrations`, and
  `mondo-client`; `domain/mondo.keiro-workspace` with `domain/mondo/shared.keiro`; a
  `justfile`; health probes; an OpenAPI generator; Hurl and Hinagata test tooling; and the
  brief `docs/bootstrap-keiro.md`. Its README and templates are in the directory printed by
  `mori path mori://shinzui/seihou-modules/seihou/modules/haskell-keiro-project`.
- **Keiro runtime** means the event-sourcing libraries `keiro`, `keiki`, and `kiroku` on
  PostgreSQL. **keiro-dsl** is a build-time tool that checks a `.keiro` domain specification
  and generates Haskell from it.
- **Runtime cohort** means the set of mutually compatible released versions of those
  libraries, selected by one Hackage `index-state` timestamp in `cabal.project`.
- **OKF bundle** is a directory of Markdown concept files with typed frontmatter, validated by
  the `okf` CLI against a `profile.dhall`.
- **Kikan** is the platform Mondo can later join through a binding. The specification's
  section 14 requires that Mondo's core import no Kikan package.

The six packages and their allowed dependencies are defined by
`mori://shinzui/keiro-runtime-patterns/docs/architecture-service-packages`. Resolve it with
`mori path`. In short: `mondo-core` depends on no sibling; `mondo-api` depends on core;
`mondo-server` on core and API; `mondo-client` on API; `mondo-workers` on core and never on
API or server; `mondo-migrations` on no sibling.

Two repositories did this same bootstrap and are the examples to read, not to copy pins from:

- `mori://shinzui/shiori/plans/1-bootstrap-the-shiori-repository-on-the-keiro-six-package-seed`
  (local fallback in `mori://shinzui/shiori` at
  `docs/plans/1-bootstrap-the-shiori-repository-on-the-keiro-six-package-seed.md`) records
  what happened. On 2026-12-16 it pins Keiro 0.27.0.0 at `index-state: 2026-12-06T08:25:00Z`.
- `mori://shinzui/jinmyaku`, the structural example the generated brief names. On 2026-12-16
  it pins Keiro 0.26.0.0 at `index-state: 2026-11-19T02:31:43Z` and holds one
  `source-repository-package`, the `hs-opentelemetry-instrumentation-servant` fork, which is
  not on Hackage.

Facts checked on 2026-12-16, to be verified again in Milestone 2 and not trusted:
`https://hackage.haskell.org/package/<name>/preferred` listed `keiro`, `keiro-core`,
`keiro-dsl`, `keiro-migrations`, and `keiro-test-support` at 0.28.0.0; `kiroku-store` at
0.13.0.2; `kiroku-store-migrations` at 0.7.3.0; `keiki` and `keiki-codec-json` at 0.9.1.0;
`pg-migrate` and `pg-migrate-cli` at 1.2.0.0; `shibuya-core` at 0.13.0.1; `settei` at 0.3.0.0;
`servant-health` at 0.1.0.0; `openapi-hs` at 5.0.0; `servant-openapi-hs` at 5.1.0;
`relay-pagination` at 0.2.0.0 (verify the Servant, Hasql and conformance companions together); and
`ephemeral-pg` at 0.3.1.0. The Keiro changelog in
`mori://shinzui/keiro` dates 0.28.0.0 to 2026-12-12 and says that from this release
`keiro-dsl` accepts Language 6 only.

Two findings from Shiori's bootstrap apply here. Files seeded by `haskell-keiro-project` do
not pass the treefmt gate that `nix-haskell-flake` installs, so the first commit is rejected
by the pre-commit hook until `nix fmt` has run; the formatter writes trailing commas in Cabal
files, which contradicts the leading-comma rule in the generated brief, and the formatter
wins because it is the enforced gate. And `keiro-dsl` has no `--version` command; its version
is proven by the exact constraint in the install recipe.

The [bounded-context decision](../adr/mondo-bounded-context.md) assigns publication to Instrument,
eligibility to Invitation and participation to Response. It defines removal as an
audited procedure. Keep that file and adopt it in M3. Two decisions in
other repositories are precedent:
`mori://shinzui/jinmyaku/okf/adrs/concepts/ADR-1` pins the runtime cohort to published
releases, and `mori://shinzui/jinmyaku/okf/adrs/concepts/ADR-8` keeps the core free of every
Kikan binding and enforces that with `scripts/check-ports-boundary.sh`, a script that parses
the declared `build-depends` of each Cabal file.

User-level rules that apply: use `mori` to locate dependency sources, never search `/` or
`/nix/store`, write cross-repository references as `mori://` URIs, use Conventional Commits,
commit on the current branch, and never stop a process with `pkill` or `killall`.


## Plan of Work

**Milestone 1: apply the seed.** First check the [specification](../initial-spec.md)
against the bounded-context decision. Walk through publication racing an edit, duplicate
invitations, a save racing close, a skipped answer and withdrawal during replay. Identify
which stream decides each and which checks require a synchronous reservation. Record any
discrepancy before choosing a generated name. Confirm `mondo` for the project, logical
context and service, `Mondo` for Haskell and `shinzui` for Mori. Leave `keiro.context`
unset. The optional override affects the logical context alone.

Inspect `seihou status` and `seihou list`, then compare installed versions with the
module and blueprint descriptors. Validate the descriptors at the Mori paths below.
A module composes file generation, a recipe orchestrates a repository workflow, and
the blueprint instructs an agent after its base module. Read its `prompt.md` and
`files/standards-map.md`. This plan uses the brief across children without launching
that agent. The module owns the seed and the flake dependency. Keep the Seihou ledger
and baselines in Git. Customize via `flake.module.nix` and `process-compose.override.yaml`.

Preview the module with `--dry-run` and confirm that it
keeps `README.md`, does not touch `mori.dhall`, and reports no conflicts. Apply it. Stage
`flake.nix`, `flake.lock`, `nix/`, and `.envrc` at once, because Nix ignores an untracked
lock inside a git work tree and would resolve every input again. Enter the shell, run
`nix fmt`, then build and test. The seed's health and OpenAPI tests must pass before anything
else is changed. Then align all six project-owned Cabal shared stanzas with
`mori://shinzui/haskell-jitsurei/docs/core-standards`. Add `DeriveAnyClass` and
`OverloadedLabels` to the seed's `GHC2024`, `DuplicateRecordFields`, `NoFieldSelectors`,
`OverloadedRecordDot` and `OverloadedStrings` settings. Import the shared settings and
warnings in each hand-owned component. Make missing route fields fatal. Check strict,
unprefixed data fields, explicit deriving strategies and postpositive qualified imports
against `mori://shinzui/haskell-jitsurei/docs/core-record-patterns`. Keep lens in
`Mondo.Prelude` and import label instances locally. Keep migrations independent.

Read the generated `docs/bootstrap-keiro.md` in full: it is the module's own
implementation brief, and later plans rely on it. Extend the Status section of `README.md` to
say how to build and test. Commit.

**Milestone 2: verify and pin the cohort, install the generator.** For each runtime
dependency listed in Context, locate its source with `mori registry show <project> --full`,
then check the current Hackage release and the upstream release tag. Choose the `index-state`
by a trial solve, not by a release date: in a scratch directory outside this workspace,
create a probe package that depends on the whole cohort, find a timestamp at which it fails
to solve because the newest member is not yet indexed, and take the first timestamp at which
it solves. Set that value in `cabal.project` and prove it with `cabal build all --dry-run`.
Add no local path and no runtime `source-repository-package`. Add a `keiro-tool` recipe to
the `justfile` that installs exactly the verified `keiro-dsl` release into `.bin/` from a
scratch directory, with the chosen `index-state` and GHC 9.12.4. The seed's `keiro-check`
recipe already uses `.bin/keiro-dsl` with `--min-language 6 --deny-warnings`; keep it.

**Milestone 3: documentation bundles, inventory, and the aggregate gate.** Adopt `docs/adr/`
as a profile-governed bundle using the `documentation.architectureDecisions` profile, pinned
to the same okf-profiles release that `agents/skills/exec-plan/record-friction.ts` names in
its `PROFILE_RELEASE` constant. Read `agents/skills/exec-plan/ADR.md` first; it is the
contract for allocating handles and validating. Use the adoption workflow in
`mori://shinzui/okf-profiles/docs/adopt-architecture-decisions-blueprint` for the
existing plain decision. Preview before writing. Use the blueprint’s adoption
instructions here, keeping this work under the child plan. Use `okf id list` and `okf id next` for
each document in turn, add the
profile metadata and log entry to the existing decision in place, preserving its status
and links. If initialization requires an empty directory, preview in a disposable copy
and merge the descriptor and reserved files without overwriting the decision. Write "Pin the
runtime cohort to
published releases", stating the chosen `index-state`, the resolved versions, and the evidence
from Milestone 2. Write "Keep every Mondo package free of Kikan bindings", stating the
rule from the specification's section 14 and the script that enforces it. Bootstrap
`docs/friction-log/` with the friction script's `init` command. Add
`scripts/check-ports-boundary.sh`, modelled on the script of the same name in
`mori://shinzui/jinmyaku`: it prints one line per package and fails when any of the six Cabal
files declares a dependency whose name matches a Kikan service. Extend `mori.dhall` with the
six packages, their core dependencies, the OpenAPI document at `docs/openapi.json` owned by
`mondo-api`, and both OKF bundles; `files/mori.dhall.tpl` in the module directory shows the
record shapes. Add a `check` recipe that provisions the exact `keiro-tool` if missing or stale
(compare its install inputs including compiler and index-state), then runs the ports and
sibling dependency checks, build, `keiro-check`, test, `openapi-check`, the four offline
tooling checks below, a non-writing format check and strict `okf-check` for both bundles.
Check Cabal component dependencies including imports, conditions and sublibraries.
Enforce the sibling graph above for libraries, including no Warp or servant-server
in API. Only tests may use migrations:test-support. Executable entry points may pass
the composed migration plan into boot. Check the resolved production closure for Kikan
dependencies too. Keep Mori's inventory in sync whenever further slices change Cabal.


## Concrete Steps

Milestone 1, from the repository root:

```bash
seihou status
seihou list
seihou validate-module "$(mori path mori://shinzui/seihou-modules/seihou/modules/haskell-keiro-project | tail -1)" --lint
seihou validate-blueprint "$(mori path mori://shinzui/seihou-modules/seihou/blueprints/haskell-keiro-service | tail -1)" --lint
seihou run haskell-keiro-project --dry-run --no-save-prompted \
  --var project.name=mondo \
  --var project.namespace=Mondo \
  --var project.description="Typed questions asked of many respondents and the answers they give" \
  --var mori.generate=false \
  --var nix.okf=true
```

Lint at review time reported three advisory unused-variable warnings for
`keiro.context`, `mori.prompt` and `mori.okf-bundles`. Inspect rendered output and
template conditions before inferring that an input has no effect.
A dry run on 2026-12-16 with exactly these variables printed the lines below among others.
It asked no question, and it does not list `mori.dhall` at all. The seed's default
`haskell.index-state` is `2026-10-26T00:00:00Z`; Milestone 2 replaces it.

```text
  create once cabal.project (seed; owned by the project)
  keep existing README.md (seed; owned by the project)
  ...
  20 files to write, 0 conflicts
```

If the plan lists `README.md` or `mori.dhall` as written, or reports a conflict, stop and
record a friction entry. Do not pass `--force`. Otherwise run the same command without
`--dry-run`. Then:

```bash
git add flake.nix flake.lock nix/ .envrc
nix develop -c nix fmt
nix develop -c just build
nix develop -c just test
nix develop -c just openapi
nix develop -c just openapi-check
nix develop -c just test-tools
nix develop -c just api-validate
nix develop -c just api-render
nix develop -c just fixture-plan
```

Expected: the build compiles six libraries, and the test run reports the OpenAPI and health
suites passing, for example:

```text
Test suite mondo-api-openapi: PASS
Test suite mondo-server-health: PASS
```

The suite names come from the seeded Cabal files; read them there if they differ.
`docs/openapi.json` contains the paths `/health/live` and `/health/ready`.

Milestone 2:

```bash
mori registry show shinzui/keiro --full
nix develop -c cabal build all --dry-run
nix develop -c just keiro-tool
nix develop -c just keiro-check
ls -la .bin/keiro-dsl
```

The `keiro-tool` recipe, with the verified version in place of `<version>`:

```just
keiro-tool:
    #!/usr/bin/env bash
    set -euo pipefail
    mkdir -p .bin
    scratch=$(mktemp -d)
    trap 'rm -rf -- "$scratch"' EXIT
    cd "$scratch"
    cabal install keiro-dsl \
      --constraint 'keiro-dsl ==<version>' \
      --index-state="$(grep '^index-state:' "{{justfile_directory()}}/cabal.project" | cut -d' ' -f2-)" \
      --with-compiler=ghc-9.12.4 \
      --installdir="{{justfile_directory()}}/.bin" \
      --install-method=copy --overwrite-policy=always
```

It runs from a scratch directory because `cabal install` cannot select an executable target
while a `cabal.project` is in scope. Its output ends with a line of the form
`Completed    keiro-dsl-<version> (exe:keiro-dsl)`.

Milestone 3, with `<tag>` replaced by the value of `PROFILE_RELEASE` in
`agents/skills/exec-plan/record-friction.ts`:

```bash
okf profile init documentation.architectureDecisions --bundle docs/adr \
  --registry https://raw.githubusercontent.com/shinzui/okf-profiles/<tag>/package.dhall --write
okf id list docs/adr --profile docs/adr/profile.dhall
okf id next docs/adr --profile docs/adr/profile.dhall ADR
bun agents/skills/exec-plan/record-friction.ts init
okf validate docs/adr --strict --profile docs/adr/profile.dhall --profile-enforce --log-enforce
okf validate docs/friction-log --strict --profile docs/friction-log/profile.dhall --profile-enforce --log-enforce
./scripts/check-ports-boundary.sh
mori validate
mori show --json
nix develop -c just check
```

Run `okf profile init` once without `--write` first; it previews the descriptor, the index,
and the log entry it will create. The ports-boundary script prints, for each package:

```text
OK mondo-core/mondo-core.cabal
```

The names it must reject as dependencies of any `mondo-*` package are those of Kikan
services and their client packages: `shomei`, `meibo`, `en`, `kikan`, `kizashi`, `danwa`,
`shikigami`, `jinmyaku`, `rei`, `keiei`, `kansoku`, `kawa`, `kanmon`, `madoguchi`, `hiroba`,
and `nagare`, each as a whole name or followed by a hyphen. `keiro`, `kiroku`, `keiki`,
`shikumi`, and `settei` are libraries and are allowed.

Commit after each milestone with a Conventional Commit message and these trailers:

```text
MasterPlan: docs/masterplans/1-bootstrap-mondo-the-invited-spine-on-the-keiro-runtime.md
ExecPlan: docs/plans/1-bootstrap-the-mondo-repository-on-the-keiro-six-package-seed.md
Intention: intention_01m9yp1pqterkam6e98prekvdy
```


## Validation and Acceptance

The plan is accepted when, from a fresh clone, `nix develop -c just check` exits zero, and:

- `cabal.project` lists the six packages, `with-compiler: ghc-9.12.4`, and the verified
  `index-state`, and contains no `source-repository-package`;
- `process-compose -f process-compose.yaml up` starts PostgreSQL, and `just create-database`
  creates the development database;
- `just keiro-tool` installs exactly the `keiro-dsl` version named in the cohort decision;
- `just openapi` writes `docs/openapi.json` with the two health routes, and
  `just openapi-check` fails after that file is edited by hand and passes after
  `just openapi` restores it;
- adding `shomei-core` to the `build-depends` of `mondo-core/mondo-core.cabal` makes
  `just ports-boundary-check` fail and name the package, and removing it makes the check
  pass. An API dependency on server and a workers dependency on API also fail.
  Restore the original Cabal files before building again.
- The smoke workflow renders, the bootstrap fixture plan resolves, and with the local
  test PostgreSQL running `nix develop -c just fixture-with` prints `ready` and releases
  its clone. Keep the marker fixture out of migrations.
- `okf validate` reports no findings for both bundles, and `mori validate` passes;
- `git status` is clean and `seihou status` reports no conflicts.

Building empty libraries is not acceptance of the service. This plan claims only that the
tooling works.


## Idempotence and Recovery

`seihou run` is safe to repeat: managed files are regenerated, seed files are created once
and never overwritten, and a conflict blocks the run. If the first `nix develop` starts
building a compiler, `flake.lock` was untracked; stage it and enter the shell again. Never
run a bare `nix flake update`. If the cohort does not resolve at the chosen `index-state`,
move the timestamp and not the bounds, and record why in the cohort decision. Inspect the preview
before reapplying
any profile. To undo a committed seed, revert its specific commit after checking the
working tree. Preserve unrelated work and the existing repository metadata.


## Interfaces and Dependencies

This plan has no prerequisite. It produces, for every later plan:

- packages `mondo-core`, `mondo-api`, `mondo-server`, `mondo-workers`, `mondo-migrations`,
  and `mondo-client` under the Haskell namespace `Mondo`;
- `domain/mondo.keiro-workspace` declaring `service mondo`, `module Mondo`,
  `layout collocated`, `runtime-package mondo-core`, and the member `mondo/shared.keiro` at
  Language 6;
- `Mondo.Api.ServiceApi` in `mondo-api` with the health probes, and `Mondo.Server.App.mkApp`
  in `mondo-server`, which takes a liveness check and a readiness check;
- `justfile` recipes `build`, `test`, `format`, `create-database`, `keiro-tool`,
  `keiro-check`, `keiro-scaffold`, `keiro-diff`, `keiro-conformance`, `openapi`,
  `openapi-check`, `ports-boundary-check`, `okf-check`, and `check`;
- `docs/adr/` with the context, cohort and ports decisions, and `docs/friction-log/`;
- the pinned cohort recorded in the cohort decision.

Later plans add dependencies inside this cohort. Only this plan, or an ADR that supersedes
the cohort decision, changes the `index-state`.
