#!/usr/bin/env bash
# Stop only what up.sh started, by saved PID.
ROOT=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../../.." && pwd)
H=${BOUNDARY_HARNESS:-$ROOT/.artifacts/boundary-review/harness}
for p in public worker server; do
  if [[ -s "$H/run/$p.pid" ]]; then kill "$(cat "$H/run/$p.pid")" 2>/dev/null; rm -f "$H/run/$p.pid"; fi
done
sleep 1
if [[ -f "$H/run/pg.started" ]]; then pg_ctl stop -D "$H/data" -m fast >/dev/null && rm -f "$H/run/pg.started"; fi
