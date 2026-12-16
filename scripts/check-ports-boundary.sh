#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")/.."
runghc -package=Cabal scripts/CheckPortsBoundary.hs \
    mondo-{core,api,server,workers,migrations,client}/mondo-*.cabal

# Use a separate build directory so this solve cannot invalidate the normal build plan.
mkdir -p .artifacts
cabal build all --dry-run --disable-tests --disable-benchmarks \
    --builddir=.artifacts/production-dependencies > .artifacts/production-dependencies.log ||
    { cat .artifacts/production-dependencies.log >&2; exit 1; }
jq -r '."install-plan"[]."pkg-name"' .artifacts/production-dependencies/cache/plan.json |
    runghc -package=Cabal scripts/CheckPortsBoundary.hs --resolved
