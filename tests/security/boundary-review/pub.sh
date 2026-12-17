#!/usr/bin/env bash
# Restart only mondo-public (by saved PID) with TRUSTED=<networks> and any
# extra VAR=value arguments.
set -euo pipefail
ROOT=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../../.." && pwd)
H=${BOUNDARY_HARNESS:-$ROOT/.artifacts/boundary-review/harness}
cd "$ROOT"
if [[ -s "$H/run/public.pid" ]]; then kill "$(cat "$H/run/public.pid")" 2>/dev/null || true; rm -f "$H/run/public.pid"; sleep 1.5; fi
mapfile -t base < <(grep -v '^MONDO_PUBLIC_TRUSTED_PROXIES=' "$H/run/public.env")
env -i PATH="$PATH" "${base[@]}" MONDO_PUBLIC_TRUSTED_PROXIES="${TRUSTED:-}" "$@" \
  "$(cabal list-bin -v0 mondo-server:exe:mondo-public)" >> "$H/run/public.log" 2>&1 &
echo $! > "$H/run/public.pid"
port=$(grep '^MONDO_PUBLIC_HTTP_PORT=' "$H/run/public.env" | cut -d= -f2)
for _ in {1..150}; do curl -fs -m1 "http://127.0.0.1:$port/health/ready" >/dev/null && { echo ready; exit 0; }; sleep 0.1; done
echo "public did not become ready"; tail -5 "$H/run/public.log"; exit 1
