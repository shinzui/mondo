\set ON_ERROR_STOP on

-- The public endpoint's role. It starts from no privilege and receives only
-- what startup and one visitor submission need. Apply it as the database
-- owner after the migrations, for an existing login role, and again after
-- every upgrade:
--   psql --set=public_role=<role> --file=mondo-migrations/public-grants.sql
--
-- Where a statement needs a privilege that would also expose or change other
-- rows, row-level security confines the role. Each such table keeps one
-- permissive policy that leaves every other role exactly as before, and a
-- restrictive policy that applies to this role alone. The table owner is not
-- subject to either. The script can be applied any number of times.

GRANT USAGE ON SCHEMA mondo, keiro, keiro_read, kiroku, pgmigrate TO :"public_role";

-- Startup: the migration ledger, the registered catalog and one boolean
-- about response replay. Nothing here is written.
GRANT SELECT ON ALL TABLES IN SCHEMA pgmigrate TO :"public_role";
GRANT EXECUTE ON FUNCTION mondo.response_view_needs_replay() TO :"public_role";
GRANT SELECT ON keiro.keiro_projection_rebuild_groups, keiro.keiro_read_models, keiro.keiro_projection_target_generations TO :"public_role";

-- Reading the form takes a shared lock on the serving state of the rebuild
-- groups and on the instrument's authority row. A row lock needs UPDATE on
-- one column; the restrictive policy lets the role lock and never change.
GRANT UPDATE (updated_at) ON keiro.keiro_projection_rebuild_groups TO :"public_role";
GRANT SELECT, UPDATE (updated_at) ON mondo.instrument_state TO :"public_role";
GRANT SELECT ON mondo.revisions, mondo.question_domains TO :"public_role";

-- The event store. An append inserts the stream, its events and their links,
-- and adds the event count to the $all row's version, the only column the
-- role may change. Hydrating a new stream still runs the stream read, which
-- names the payload column, so the role may select events but sees none of
-- them. Row-level security below confines each statement to the new stream.
REVOKE UPDATE ON kiroku.streams FROM :"public_role";
GRANT SELECT, INSERT ON kiroku.streams TO :"public_role";
GRANT UPDATE (stream_version) ON kiroku.streams TO :"public_role";
GRANT SELECT, INSERT ON kiroku.stream_events, kiroku.events TO :"public_role";
GRANT USAGE, SELECT ON ALL SEQUENCES IN SCHEMA kiroku TO :"public_role";

-- The append transaction: the visitor's receipt, the authority row, its
-- retention timer and the answer-free fact.
GRANT SELECT, INSERT, DELETE ON mondo.command_receipts TO :"public_role";
GRANT SELECT, INSERT ON mondo.response_state TO :"public_role";
GRANT SELECT, INSERT, DELETE ON mondo.timer_targets TO :"public_role";
GRANT INSERT ON mondo.fact_deliveries TO :"public_role";
-- The daily cap reads today's admissions and increments the hour's count.
GRANT SELECT, INSERT ON mondo.public_intake_counts TO :"public_role";
GRANT UPDATE (count) ON mondo.public_intake_counts TO :"public_role";
-- Usage exchange reads batches, publishes without supplying a timestamp
-- and removes only old rows under the policy below.
GRANT SELECT, DELETE ON mondo.public_rate_usage TO :"public_role";
GRANT INSERT (batch_id, replica, process_spent, scopes, classes, digests, spent)
    ON mondo.public_rate_usage TO :"public_role";
-- The retention timer and the outbox row are inserted with ON CONFLICT DO
-- NOTHING, so neither is ever updated.
REVOKE UPDATE ON keiro.keiro_timers, keiro.keiro_outbox FROM :"public_role";
GRANT SELECT, INSERT ON keiro.keiro_timers, keiro.keiro_outbox TO :"public_role";
GRANT USAGE, SELECT ON ALL SEQUENCES IN SCHEMA keiro TO :"public_role";

-- Row-level confinement --------------------------------------------------

ALTER TABLE kiroku.events ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS mondo_unrestricted ON kiroku.events;
CREATE POLICY mondo_unrestricted ON kiroku.events USING (true) WITH CHECK (true);
DROP POLICY IF EXISTS mondo_public_hidden ON kiroku.events;
CREATE POLICY mondo_public_hidden ON kiroku.events AS RESTRICTIVE FOR SELECT TO :"public_role" USING (false);
-- A visitor submission appends one event of one type.
DROP POLICY IF EXISTS mondo_public_visitor_events ON kiroku.events;
CREATE POLICY mondo_public_visitor_events ON kiroku.events AS RESTRICTIVE FOR INSERT TO :"public_role"
    WITH CHECK (event_type = 'VisitorResponseSubmitted');

-- The role creates response streams and moves only the $all row, and sees
-- no other stream.
ALTER TABLE kiroku.streams ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS mondo_unrestricted ON kiroku.streams;
CREATE POLICY mondo_unrestricted ON kiroku.streams USING (true) WITH CHECK (true);
DROP POLICY IF EXISTS mondo_public_response_streams ON kiroku.streams;
CREATE POLICY mondo_public_response_streams ON kiroku.streams AS RESTRICTIVE FOR SELECT TO :"public_role"
    USING (stream_id = 0 OR category = 'response');
DROP POLICY IF EXISTS mondo_public_new_response ON kiroku.streams;
CREATE POLICY mondo_public_new_response ON kiroku.streams AS RESTRICTIVE FOR INSERT TO :"public_role"
    WITH CHECK (category = 'response');
DROP POLICY IF EXISTS mondo_public_all_only ON kiroku.streams;
CREATE POLICY mondo_public_all_only ON kiroku.streams AS RESTRICTIVE FOR UPDATE TO :"public_role"
    USING (stream_id = 0) WITH CHECK (stream_id = 0);
-- One visitor event moves $all by exactly one. The trigger fires for this
-- role alone, so every other append is untouched.
CREATE OR REPLACE FUNCTION mondo.refuse_public_all_jump() RETURNS trigger
LANGUAGE plpgsql AS $$
BEGIN
    RAISE EXCEPTION 'The public role may advance $all by one event';
END;
$$;
DROP TRIGGER IF EXISTS mondo_public_all_by_one ON kiroku.streams;
CREATE TRIGGER mondo_public_all_by_one BEFORE UPDATE ON kiroku.streams FOR EACH ROW
    WHEN (current_user = :'public_role' AND NEW.stream_version IS DISTINCT FROM OLD.stream_version + 1)
    EXECUTE FUNCTION mondo.refuse_public_all_jump();

-- Every link the role inserts belongs to the stream this session created in
-- the same statement: the sequence's current value is that stream's id, and
-- its one event is at version 1. A policy cannot look the new stream up,
-- because a statement's subqueries do not see its own inserts.
ALTER TABLE kiroku.stream_events ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS mondo_unrestricted ON kiroku.stream_events;
CREATE POLICY mondo_unrestricted ON kiroku.stream_events USING (true) WITH CHECK (true);
DROP POLICY IF EXISTS mondo_public_own_links ON kiroku.stream_events;
CREATE POLICY mondo_public_own_links ON kiroku.stream_events AS RESTRICTIVE FOR INSERT TO :"public_role"
    WITH CHECK (
        original_stream_id = currval('kiroku.streams_stream_id_seq')
        AND original_stream_version = 1
        AND ((stream_id = original_stream_id AND stream_version = 1)
             OR (stream_id = 0 AND category = 'response'))
    );

ALTER TABLE mondo.command_receipts ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS mondo_unrestricted ON mondo.command_receipts;
CREATE POLICY mondo_unrestricted ON mondo.command_receipts USING (true) WITH CHECK (true);
DROP POLICY IF EXISTS mondo_public_visitors ON mondo.command_receipts;
CREATE POLICY mondo_public_visitors ON mondo.command_receipts AS RESTRICTIVE TO :"public_role"
    USING (actor_kind = 'visitor') WITH CHECK (actor_kind = 'visitor');
-- Only an expired receipt is cleared, so a spent key stays spent.
DROP POLICY IF EXISTS mondo_public_expired_only ON mondo.command_receipts;
CREATE POLICY mondo_public_expired_only ON mondo.command_receipts AS RESTRICTIVE FOR DELETE TO :"public_role"
    USING (expires_at <= statement_timestamp());

ALTER TABLE mondo.response_state ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS mondo_unrestricted ON mondo.response_state;
CREATE POLICY mondo_unrestricted ON mondo.response_state USING (true) WITH CHECK (true);
DROP POLICY IF EXISTS mondo_public_visitors ON mondo.response_state;
CREATE POLICY mondo_public_visitors ON mondo.response_state AS RESTRICTIVE TO :"public_role"
    USING (visitor) WITH CHECK (visitor);

ALTER TABLE mondo.timer_targets ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS mondo_unrestricted ON mondo.timer_targets;
CREATE POLICY mondo_unrestricted ON mondo.timer_targets USING (true) WITH CHECK (true);
DROP POLICY IF EXISTS mondo_public_visitors ON mondo.timer_targets;
CREATE POLICY mondo_public_visitors ON mondo.timer_targets AS RESTRICTIVE TO :"public_role"
    USING (EXISTS (SELECT 1 FROM mondo.response_state live WHERE live.response_id = timer_targets.response_id AND live.visitor))
    WITH CHECK (EXISTS (SELECT 1 FROM mondo.response_state live WHERE live.response_id = timer_targets.response_id AND live.visitor));

ALTER TABLE mondo.instrument_state ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS mondo_unrestricted ON mondo.instrument_state;
CREATE POLICY mondo_unrestricted ON mondo.instrument_state USING (true) WITH CHECK (true);
DROP POLICY IF EXISTS mondo_public_lock_only ON mondo.instrument_state;
CREATE POLICY mondo_public_lock_only ON mondo.instrument_state AS RESTRICTIVE FOR UPDATE TO :"public_role"
    USING (true) WITH CHECK (false);
-- Only instruments open to visitors are visible, with their published
-- definitions. Any other instrument is as absent as an unknown one.
DROP POLICY IF EXISTS mondo_public_open_only ON mondo.instrument_state;
CREATE POLICY mondo_public_open_only ON mondo.instrument_state AS RESTRICTIVE FOR SELECT TO :"public_role"
    USING ((public_access ->> 'enabled')::boolean IS TRUE);

ALTER TABLE mondo.revisions ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS mondo_unrestricted ON mondo.revisions;
CREATE POLICY mondo_unrestricted ON mondo.revisions USING (true) WITH CHECK (true);
DROP POLICY IF EXISTS mondo_public_open_only ON mondo.revisions;
CREATE POLICY mondo_public_open_only ON mondo.revisions AS RESTRICTIVE FOR SELECT TO :"public_role"
    USING (EXISTS (SELECT 1 FROM mondo.instrument_state open WHERE open.instrument_id = revisions.instrument_id));

ALTER TABLE mondo.question_domains ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS mondo_unrestricted ON mondo.question_domains;
CREATE POLICY mondo_unrestricted ON mondo.question_domains USING (true) WITH CHECK (true);
DROP POLICY IF EXISTS mondo_public_open_only ON mondo.question_domains;
CREATE POLICY mondo_public_open_only ON mondo.question_domains AS RESTRICTIVE FOR SELECT TO :"public_role"
    USING (EXISTS (SELECT 1 FROM mondo.instrument_state open WHERE open.instrument_id = question_domains.instrument_id));

ALTER TABLE keiro.keiro_projection_rebuild_groups ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS mondo_unrestricted ON keiro.keiro_projection_rebuild_groups;
CREATE POLICY mondo_unrestricted ON keiro.keiro_projection_rebuild_groups USING (true) WITH CHECK (true);
DROP POLICY IF EXISTS mondo_public_lock_only ON keiro.keiro_projection_rebuild_groups;
CREATE POLICY mondo_public_lock_only ON keiro.keiro_projection_rebuild_groups AS RESTRICTIVE FOR UPDATE TO :"public_role"
    USING (true) WITH CHECK (false);

-- Rate usage becomes eligible for deletion after two minutes.
ALTER TABLE mondo.public_rate_usage ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS mondo_unrestricted ON mondo.public_rate_usage;
CREATE POLICY mondo_unrestricted ON mondo.public_rate_usage USING (true) WITH CHECK (true);
DROP POLICY IF EXISTS mondo_public_expired_only ON mondo.public_rate_usage;
CREATE POLICY mondo_public_expired_only ON mondo.public_rate_usage AS RESTRICTIVE FOR DELETE TO :"public_role"
    USING (published_at <= statement_timestamp() - interval '2 minutes');
