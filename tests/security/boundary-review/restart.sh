#!/usr/bin/env bash
# Migrate the harness database to the current binaries and start server and
# worker again from their captured environments. Public is started by pub.sh.
set -euo pipefail
ROOT=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../../.." && pwd)
H=${BOUNDARY_HARNESS:-$ROOT/.artifacts/boundary-review/harness}
cd "$ROOT"
source "$H/run/env.sh"
owner_url="postgresql://mondo_owner@$(jq -nr --arg v "$H/run" '$v|@uri'):5432/mondo"
DATABASE_URL=$owner_url "$(cabal list-bin -v0 mondo-migrations:exe:mondo-migrate)" up --json | tail -c 300; echo
psql -Xq -v ON_ERROR_STOP=1 --set=public_role=mondo_public -f mondo-migrations/public-grants.sql 2>/dev/null
mapfile -t senv < "$H/run/server.env"
env -i PATH="$PATH" "${senv[@]}" "$(cabal list-bin -v0 mondo-server:exe:mondo-server)" >> "$H/run/server.log" 2>&1 &
echo $! > "$H/run/server.pid"
port=$(grep '^MONDO_HTTP_PORT=' "$H/run/server.env" | cut -d= -f2)
for _ in {1..150}; do curl -fs -m1 "http://127.0.0.1:$port/health/ready" >/dev/null && break; sleep 0.1; done
curl -s "http://127.0.0.1:$port/health/ready"; echo
mapfile -t wenv < "$H/run/worker.env"
env -i PATH="$PATH" "${wenv[@]}" "$(cabal list-bin -v0 mondo-workers:exe:mondo-worker)" >> "$H/run/worker.log" 2>&1 &
echo $! > "$H/run/worker.pid"
