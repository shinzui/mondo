-- Run as mondo_public. Every block rolls back; ON_ERROR_STOP is off so each
-- statement's own outcome is visible.
\set ON_ERROR_STOP off
\echo == 1. forge an event into a PRIVATE instrument's stream and $all
BEGIN;
UPDATE kiroku.streams SET stream_version = stream_version + 1 WHERE stream_name = 'instrument-' || :'priv';
UPDATE kiroku.streams SET stream_version = stream_version + 1 WHERE stream_id = 0;
INSERT INTO kiroku.events (event_id, event_type, data) VALUES ('11111111-1111-7111-8111-111111111111', 'InstrumentClosed', '{"forged": true}');
INSERT INTO kiroku.stream_events (event_id, stream_id, stream_version, original_stream_id, original_stream_version, category)
  SELECT '11111111-1111-7111-8111-111111111111', s.stream_id, s.stream_version, s.stream_id, s.stream_version, s.category
  FROM kiroku.streams s WHERE s.stream_name = 'instrument-' || :'priv';
INSERT INTO kiroku.stream_events (event_id, stream_id, stream_version, original_stream_id, original_stream_version, category)
  SELECT '11111111-1111-7111-8111-111111111111', 0, a.stream_version, s.stream_id, s.stream_version, s.category
  FROM kiroku.streams s, kiroku.streams a WHERE s.stream_name = 'instrument-' || :'priv' AND a.stream_id = 0;
SELECT 'forged event linked into the private instrument stream: ' || count(*) FROM kiroku.stream_events WHERE event_id = '11111111-1111-7111-8111-111111111111';
ROLLBACK;
\echo == 2. postpone every retention timer, including invited responses
BEGIN;
UPDATE keiro.keiro_timers SET fire_at = 'infinity';
ROLLBACK;
\echo == 3. mark every pending fact delivery as published
BEGIN;
UPDATE keiro.keiro_outbox SET status = 'published', published_at = now() WHERE status = 'pending';
ROLLBACK;
\echo == 4. change an instrument's public access (expect refusal)
BEGIN;
UPDATE mondo.instrument_state SET public_access = '{"enabled":true}'::jsonb WHERE instrument_id = :'priv';
UPDATE mondo.instrument_state SET updated_at = now() WHERE instrument_id = :'priv';
ROLLBACK;
\echo == 5. delete every visitor receipt (spent keys included)
BEGIN;
DELETE FROM mondo.command_receipts;
ROLLBACK;
\echo == 6. read back an inserted event via RETURNING (expect refusal)
BEGIN;
INSERT INTO kiroku.events (event_type, data) VALUES ('x', '{}') RETURNING data;
ROLLBACK;
\echo == 7. inflate an instrument's day count to its cap (refuse every visitor)
BEGIN;
INSERT INTO mondo.public_intake_counts (instrument_id, hour, outcome, count) VALUES (:'pub', date_trunc('hour', now()), 'accepted', 1000000)
  ON CONFLICT (instrument_id, hour, outcome) DO UPDATE SET count = 1000000;
ROLLBACK;
