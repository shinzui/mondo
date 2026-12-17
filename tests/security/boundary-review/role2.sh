#!/usr/bin/env bash
set -u
P() { psql -XAt -U mondo_public -v ON_ERROR_STOP=0 "$@" 2>&1; }
INV_RESP=$(jq -r .on_private.response run/invited.json)
PRIV_INST=$(jq -r .on_private.instrument run/invited.json)
echo "== table privileges (SELECT/INSERT/UPDATE/DELETE) for mondo_public"
psql -XAt -F' ' -c "
SELECT n.nspname||'.'||c.relname, string_agg(p, ',' ORDER BY p)
FROM pg_class c JOIN pg_namespace n ON n.oid=c.relnamespace
CROSS JOIN unnest(ARRAY['SELECT','INSERT','UPDATE','DELETE']) p
WHERE n.nspname IN ('mondo','kiroku','keiro') AND c.relkind='r'
  AND (has_table_privilege('mondo_public', c.oid, p) OR (p IN ('SELECT','INSERT','UPDATE') AND has_any_column_privilege('mondo_public', c.oid, p)))
GROUP BY 1 ORDER BY 1"
echo "== instrument_state columns visible for a PRIVATE instrument"
P -c "SELECT * FROM mondo.instrument_state WHERE instrument_id='$PRIV_INST'" -x | cut -c1-140
echo "== revisions of the private instrument"
P -c "SELECT left(r::text,200) FROM mondo.revisions r WHERE instrument_id='$PRIV_INST'"
echo "== outbox rows mentioning the invited response on a private instrument"
P -c "SELECT left(o::text, 600) FROM keiro.keiro_outbox o WHERE o::text LIKE '%$INV_RESP%' OR o::text LIKE '%$PRIV_INST%' LIMIT 3"
echo "== outbox columns"; psql -XAt -c "SELECT string_agg(column_name||':'||data_type, ', ') FROM information_schema.columns WHERE table_schema='keiro' AND table_name='keiro_outbox'"
echo "== timers"; psql -XAt -c "SELECT string_agg(column_name||':'||data_type, ', ') FROM information_schema.columns WHERE table_schema='keiro' AND table_name='keiro_timers'"
P -c "SELECT left(t::text, 300) FROM keiro.keiro_timers t WHERE t::text LIKE '%$INV_RESP%' LIMIT 2"
echo "== response_state rows for invited responses (expect 0)"
P -c "SELECT count(*) FROM mondo.response_state WHERE response_id IN ('$INV_RESP', '$(jq -r .on_public.response run/invited.json)')"
