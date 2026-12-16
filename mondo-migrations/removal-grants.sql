\set ON_ERROR_STOP on

GRANT USAGE ON SCHEMA kiroku TO :"removal_role";
GRANT SELECT ON ALL TABLES IN SCHEMA kiroku TO :"removal_role";
GRANT UPDATE ON kiroku.streams, kiroku.history_retention_coordinator TO :"removal_role";
GRANT DELETE ON kiroku.events, kiroku.stream_events, kiroku.streams, kiroku.dead_letters TO :"removal_role";
