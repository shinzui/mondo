#!/usr/bin/env bash
# Boundary-review harness: an isolated PostgreSQL plus mondo-server,
# mondo-worker and mondo-public under their own roles. Writes env.sh with
# ports, tokens and URLs, and *.pid files for every process it starts.
set -euo pipefail
ROOT=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../../.." && pwd)
H=${BOUNDARY_HARNESS:-$ROOT/.artifacts/boundary-review/harness}
cd "$ROOT"
TRUSTED=${TRUSTED:-}
rm -rf "$H/data" "$H/run"; mkdir -p "$H/run"
for v in "${!PG@}" "${!MONDO_@}" "${!OTEL_@}"; do unset "$v"; done
unset DATABASE_URL

SERVER_BIN=$(cabal list-bin -v0 mondo-server:exe:mondo-server)
PUBLIC_BIN=$(cabal list-bin -v0 mondo-server:exe:mondo-public)
WORKER_BIN=$(cabal list-bin -v0 mondo-workers:exe:mondo-worker)
MIGRATE_BIN=$(cabal list-bin -v0 mondo-migrations:exe:mondo-migrate)

initdb -D "$H/data" --username=mondo_owner --auth=trust --no-locale --encoding=UTF8 > "$H/run/initdb.log"
pg_ctl start -D "$H/data" -w -l "$H/run/postgres.log" -o "-k $H/run -c listen_addresses='' -c log_statement=all -c log_min_messages=info" > /dev/null
echo started > "$H/run/pg.started"
export PGHOST="$H/run" PGPORT=5432 PGUSER=mondo_owner PGDATABASE=postgres
createdb mondo
url() { printf 'postgresql://%s@%s:5432/mondo' "$1" "$(jq -nr --arg v "$H/run" '$v|@uri')"; }
export PGDATABASE=mondo
DATABASE_URL=$(url mondo_owner) "$MIGRATE_BIN" up --json > "$H/run/migrate.json"

psql -Xq -v ON_ERROR_STOP=1 -c 'CREATE ROLE mondo_runtime LOGIN' -c 'CREATE ROLE mondo_removal LOGIN' -c 'CREATE ROLE mondo_public LOGIN'
psql -Xq -v ON_ERROR_STOP=1 --set=runtime_role=mondo_runtime -f mondo-migrations/runtime-grants.sql
psql -Xq -v ON_ERROR_STOP=1 --set=removal_role=mondo_removal -f mondo-migrations/removal-grants.sql
psql -Xq -v ON_ERROR_STOP=1 --set=public_role=mondo_public -f mondo-migrations/public-grants.sql

port() { python3 -c 'import socket; s=socket.socket(); s.bind(("127.0.0.1",0)); print(s.getsockname()[1])'; }
OWNER=$(openssl rand -hex 32); OTHER=$(openssl rand -hex 32); AGENT=$(openssl rand -hex 32); OPER=$(openssl rand -hex 32); OPAGENT=$(openssl rand -hex 32)
sha() { printf '%s' "$1" | openssl dgst -sha256 -r | cut -d' ' -f1; }
jq -n --arg o "$(sha "$OWNER")" --arg t "$(sha "$OTHER")" --arg a "$(sha "$AGENT")" --arg p "$(sha "$OPER")" --arg q "$(sha "$OPAGENT")" '[
  {sha256:$o,subject:"owner",kind:"person"},
  {sha256:$t,subject:"other",kind:"person"},
  {sha256:$a,subject:"agent",kind:"agent",actsFor:"owner"},
  {sha256:$p,subject:"ops",kind:"person",operator:true},
  {sha256:$q,subject:"opsagent",kind:"agent",actsFor:"other",operator:true}]' > "$H/run/tokens.json"
RECEIPT=$(openssl rand -hex 32); LOOKUP=$(openssl rand -hex 32); FORMKEY=$(openssl rand -hex 32)
HTTP=$(port); PUB=$(port)

DATABASE_URL=$(url mondo_runtime) MONDO_API_TOKEN_FILE="$H/run/tokens.json" MONDO_RECEIPT_FINGERPRINT_KEY=$RECEIPT \
  MONDO_RECEIPT_HOURS=3 MONDO_HTTP_PORT=$HTTP MONDO_VISITOR_LOOKUP_KEY=$LOOKUP \
  "$SERVER_BIN" >> "$H/run/server.log" 2>&1 &
echo $! > "$H/run/server.pid"
for _ in {1..150}; do curl -fs -m1 "http://127.0.0.1:$HTTP/health/ready" >/dev/null && break; sleep 0.1; done

# pub.sh restarts the public process from this file.
cat > "$H/run/public.env" <<EOF
DATABASE_URL=$(url mondo_public)
MONDO_RECEIPT_FINGERPRINT_KEY=$RECEIPT
MONDO_RECEIPT_HOURS=3
MONDO_VISITOR_LOOKUP_KEY=$LOOKUP
MONDO_PUBLIC_HTTP_PORT=$PUB
MONDO_PUBLIC_FORM_TOKEN_KEY=$FORMKEY
MONDO_PUBLIC_TRUSTED_PROXIES=$TRUSTED
MONDO_PUBLIC_BASE_URL=http://127.0.0.1:$PUB
EOF
mapfile -t public_env < "$H/run/public.env"
env -i PATH="$PATH" "${public_env[@]}" \
  "$PUBLIC_BIN" >> "$H/run/public.log" 2>&1 &
echo $! > "$H/run/public.pid"
for _ in {1..150}; do curl -fs -m1 "http://127.0.0.1:$PUB/health/ready" >/dev/null && break; sleep 0.1; done

DATABASE_URL=$(url mondo_runtime) MONDO_REMOVAL_DATABASE_URL=$(url mondo_removal) MONDO_RECEIPT_FINGERPRINT_KEY=$RECEIPT \
  MONDO_RECEIPT_HOURS=3 "$WORKER_BIN" >> "$H/run/worker.log" 2>&1 &
echo $! > "$H/run/worker.pid"

cat > "$H/run/env.sh" <<EOF
export H=$H BASE=http://127.0.0.1:$HTTP PUB=http://127.0.0.1:$PUB HTTP_PORT=$HTTP PUB_PORT=$PUB
export OWNER=$OWNER OTHER=$OTHER AGENT=$AGENT OPER=$OPER OPAGENT=$OPAGENT FORMKEY=$FORMKEY
export PGHOST=$H/run PGPORT=5432 PGDATABASE=mondo PGUSER=mondo_owner
export PUBLIC_DB='$(url mondo_public)'
EOF
curl -fs "http://127.0.0.1:$HTTP/health/ready"; echo; curl -fs "http://127.0.0.1:$PUB/health/ready"; echo
