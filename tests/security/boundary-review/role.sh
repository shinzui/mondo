#!/usr/bin/env bash
# Row 8: what the mondo_public role can read and change. Run inside q.sh.
set -u
psql -Xq -c "ANALYZE" >/dev/null
P() { psql -XAt -U mondo_public -v ON_ERROR_STOP=0 "$@" 2>&1; }
echo "== privileges on every table in mondo, kiroku, keiro"
psql -XAt -F' ' -c "
SELECT n.nspname||'.'||c.relname,
  string_agg(p, ',' ORDER BY p)
FROM pg_class c JOIN pg_namespace n ON n.oid=c.relnamespace
CROSS JOIN unnest(ARRAY['SELECT','INSERT','UPDATE','DELETE']) p
WHERE n.nspname IN ('mondo','kiroku','keiro','keiro_read') AND c.relkind IN ('r','p','v','m')
  AND (has_table_privilege('mondo_public', c.oid, p) OR has_any_column_privilege('mondo_public', c.oid, p))
GROUP BY 1, c.relrowsecurity ORDER BY 1"
echo "== tables with RLS on"
psql -XAt -c "SELECT n.nspname||'.'||c.relname FROM pg_class c JOIN pg_namespace n ON n.oid=c.relnamespace WHERE c.relrowsecurity ORDER BY 1"
echo "== answer tables (expect permission denied)"
for t in mondo.responses mondo.response_answers mondo.response_path_steps mondo.response_identity mondo.invitation_identity mondo.instrument_drafts mondo.removal_audit mondo.removal_streams; do
  printf '%-32s ' "$t"; P -c "SELECT count(*) FROM $t" | head -1; done
echo "== kiroku.events rows visible / payload"
P -c "SELECT count(*) FROM kiroku.events"
echo "== pg_stats on kiroku.events (RLS bypass via statistics?)"
P -c "SELECT attname, left(coalesce(most_common_vals::text, histogram_bounds::text, '<none>'), 80) FROM pg_stats WHERE schemaname='kiroku' AND tablename='events'"
echo "== marker answers anywhere the role can read"
for t in $(psql -XAt -c "SELECT n.nspname||'.'||c.relname FROM pg_class c JOIN pg_namespace n ON n.oid=c.relnamespace WHERE n.nspname IN ('mondo','kiroku','keiro','keiro_read','pgmigrate') AND c.relkind IN ('r','v','m') AND has_table_privilege('mondo_public', c.oid, 'SELECT')"); do
  hit=$(P -c "SELECT count(*) FROM $t x WHERE x::text ~ '(INVITED-SECRET-ANSWER|invited@example\.com|ada@example\.com|Replay me|SECRET-TITLE)'" | head -1)
  rows=$(P -c "SELECT count(*) FROM $t" | head -1)
  printf '%-48s rows=%-6s marker_hits=%s\n' "$t" "$rows" "$hit"
done
