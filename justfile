# Run from the repository root inside nix develop.
build:
    cabal build all

test:
    cabal test all

format:
    nix fmt

# Required by the nix-haskell-flake process-compose create_schema process.
create-database:
    #!/usr/bin/env bash
    set -euo pipefail
    : "${PGDATABASE:?Enter nix develop first}"
    exists=$(psql -X -d postgres --set=db="$PGDATABASE" -tA <<'SQL'
    SELECT 1 FROM pg_database WHERE datname = :'db';
    SQL
    )
    if [ "$exists" != "1" ]; then createdb -- "$PGDATABASE"; fi
    DATABASE_URL="${PG_CONNECTION_STRING:?Enter nix develop first}" cabal run -v0 mondo-migrate -- up

migrate:
    DATABASE_URL="${DATABASE_URL:-${PG_CONNECTION_STRING:?Set DATABASE_URL or enter nix develop}}" cabal run -v0 mondo-migrate -- up

migration-plan:
    cabal run -v0 mondo-migrate -- plan

migration-status:
    DATABASE_URL="${DATABASE_URL:-${PG_CONNECTION_STRING:?Set DATABASE_URL or enter nix develop}}" cabal run -v0 mondo-migrate -- status

migration-verify:
    DATABASE_URL="${DATABASE_URL:-${PG_CONNECTION_STRING:?Set DATABASE_URL or enter nix develop}}" cabal run -v0 mondo-migrate -- verify

# pg-migrate infers NNNN-<slug>.sql from the description.
new-migration $description:
    cabal run -v0 mondo-migrate -- new --manifest mondo-migrations/migrations/application/manifest --description "$description"

keiro-tool:
    bash scripts/install-keiro-dsl

keiro-check: keiro-tool
    mkdir -p .artifacts
    .bin/keiro-dsl check domain/mondo.keiro-workspace --min-language 6 --coverage-report .artifacts/keiro-coverage.json --report-out .artifacts/keiro-check.json
    jq -e -s -f scripts/check-keiro-coverage.jq .artifacts/keiro-check.json .artifacts/keiro-coverage.json

keiro-scaffold: keiro-check
    .bin/keiro-dsl scaffold domain/mondo.keiro-workspace --out mondo-core/src --runtime-package mondo-core --goldens domain/golden-payloads

# Historical golden output is resolved relative to the workspace manifest directory.
keiro-diff:
    mkdir -p .artifacts domain/golden-payloads
    .bin/keiro-dsl diff domain/mondo.keiro-workspace --since HEAD --explain --emit-goldens golden-payloads --report-out .artifacts/keiro-diff.json --replay-impact-out .artifacts/replay-impact.json

keiro-conformance:
    cabal test keiro-mondo-conformance:conformance --test-options=--behavior-complete --test-show-details=direct

# Build first: stdout from the executable is schema JSON only.
# Writes docs/openapi.json (authenticated API) and docs/openapi-public.json
# (public endpoint).
openapi:
    cabal build mondo-openapi
    mkdir -p docs
    "$(cabal list-bin mondo-openapi)" > docs/openapi.json.tmp
    mv docs/openapi.json.tmp docs/openapi.json
    "$(cabal list-bin mondo-openapi)" public > docs/openapi-public.json.tmp
    mv docs/openapi-public.json.tmp docs/openapi-public.json

openapi-check:
    #!/usr/bin/env bash
    set -euo pipefail
    cabal build mondo-openapi
    tmp=$(mktemp)
    trap 'rm -f "$tmp"' EXIT
    "$(cabal list-bin mondo-openapi)" > "$tmp"
    diff -u docs/openapi.json "$tmp"
    "$(cabal list-bin mondo-openapi)" public > "$tmp"
    diff -u docs/openapi-public.json "$tmp"

test-tools:
    hurl-workbench --version
    hinagata --version
    hurl-workbench --workspace hurl-workbench.dhall doctor

api-validate:
    hurl-workbench --workspace hurl-workbench.dhall validate

api-render:
    hurl-workbench --workspace hurl-workbench.dhall render workflow health

api-test $base_url="http://127.0.0.1:8080":
    hurl-workbench --workspace hurl-workbench.dhall test suite smoke --variable base_url="$base_url"

fixture-plan $name="bootstrap":
    bash scripts/keiro-test-env --check-config
    bash scripts/keiro-test-env fixture plan "$name" --json

fixture-load $target $name="bootstrap":
    bash scripts/keiro-test-env fixture load "$name" --target-database "$target" --json

fixture-with $name="bootstrap":
    bash scripts/keiro-test-env db with --fixture "$name" -- bash -euo pipefail -c 'value=$(psql -X -tAc "SELECT value FROM hinagata_bootstrap.marker WHERE id = 1"); test "$value" = ready; printf "%s\n" "$value"'

ports-boundary-check:
    scripts/check-ports-boundary.sh

okf-check:
    okf validate docs/adr --strict --profile docs/adr/profile.dhall --profile-enforce --log-enforce
    okf validate docs/friction-log --strict --profile docs/friction-log/profile.dhall --profile-enforce --log-enforce
    okf validate docs/reviews --strict --profile docs/reviews/profile.dhall --profile-enforce --log-enforce

fmt-check:
    nix build ".#checks.$(nix eval --impure --raw --expr builtins.currentSystem).treefmt" --no-link --no-write-lock-file

diagrams:
    mkdir -p docs/diagrams
    cabal run -v0 mondo-diagrams -- --write

diagrams-check:
    cabal run -v0 mondo-diagrams -- --check

condition-cases:
    MONDO_WRITE_CASES=1 cabal test mondo-server-form --test-show-details=direct

conditions-check:
    bun tests/api/conditions-check.ts

http-conformance:
    ./scripts/http-conformance

check: ports-boundary-check keiro-check build keiro-conformance migration-plan test diagrams-check openapi-check test-tools api-validate api-render fixture-plan conditions-check http-conformance fmt-check okf-check
