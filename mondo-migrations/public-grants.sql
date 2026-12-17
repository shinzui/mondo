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

-- The event store. An append inserts the stream, its events and their links.
-- Hydrating a new stream still runs the stream read, which names the payload
-- column, so the role may select events but sees none of them.
GRANT SELECT, INSERT, UPDATE ON kiroku.streams TO :"public_role";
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
GRANT SELECT, INSERT, UPDATE ON keiro.keiro_timers, keiro.keiro_outbox TO :"public_role";
GRANT USAGE, SELECT ON ALL SEQUENCES IN SCHEMA keiro TO :"public_role";

-- Row-level confinement --------------------------------------------------

ALTER TABLE kiroku.events ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS mondo_unrestricted ON kiroku.events;
CREATE POLICY mondo_unrestricted ON kiroku.events USING (true) WITH CHECK (true);
DROP POLICY IF EXISTS mondo_public_hidden ON kiroku.events;
CREATE POLICY mondo_public_hidden ON kiroku.events AS RESTRICTIVE FOR SELECT TO :"public_role" USING (false);

ALTER TABLE mondo.command_receipts ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS mondo_unrestricted ON mondo.command_receipts;
CREATE POLICY mondo_unrestricted ON mondo.command_receipts USING (true) WITH CHECK (true);
DROP POLICY IF EXISTS mondo_public_visitors ON mondo.command_receipts;
CREATE POLICY mondo_public_visitors ON mondo.command_receipts AS RESTRICTIVE TO :"public_role"
    USING (actor_kind = 'visitor') WITH CHECK (actor_kind = 'visitor');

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

ALTER TABLE keiro.keiro_projection_rebuild_groups ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS mondo_unrestricted ON keiro.keiro_projection_rebuild_groups;
CREATE POLICY mondo_unrestricted ON keiro.keiro_projection_rebuild_groups USING (true) WITH CHECK (true);
DROP POLICY IF EXISTS mondo_public_lock_only ON keiro.keiro_projection_rebuild_groups;
CREATE POLICY mondo_public_lock_only ON keiro.keiro_projection_rebuild_groups AS RESTRICTIVE FOR UPDATE TO :"public_role"
    USING (true) WITH CHECK (false);
