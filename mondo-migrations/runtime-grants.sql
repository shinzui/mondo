\set ON_ERROR_STOP on

GRANT USAGE ON SCHEMA mondo, keiro, keiro_read, kiroku, pgmigrate TO :"runtime_role";
GRANT SELECT, INSERT, UPDATE, DELETE ON ALL TABLES IN SCHEMA keiro TO :"runtime_role";
GRANT SELECT, INSERT, UPDATE ON ALL TABLES IN SCHEMA kiroku TO :"runtime_role";
REVOKE DELETE ON ALL TABLES IN SCHEMA kiroku FROM :"runtime_role";
GRANT USAGE, SELECT ON ALL SEQUENCES IN SCHEMA keiro, kiroku TO :"runtime_role";

GRANT SELECT, INSERT, UPDATE, DELETE ON
    mondo.instrument_state, mondo.instruments, mondo.command_receipts, mondo.fact_deliveries,
    mondo.invitation_identity, mondo.invitation_links, mondo.invitation_receipt_members, mondo.invitations, mondo.timer_targets,
    mondo.response_identity, mondo.response_state, mondo.responses, mondo.response_answers, mondo.response_path_steps,
    mondo.removal_dependencies, mondo.removal_streams, mondo.removal_subjects
    TO :"runtime_role";
GRANT SELECT, INSERT, UPDATE ON mondo.removal_audit TO :"runtime_role";
-- Core submissions count admissions; the worker prunes old hours.
GRANT SELECT, INSERT, UPDATE, DELETE ON mondo.public_intake_counts TO :"runtime_role";
GRANT SELECT, DELETE ON mondo.public_rate_usage TO :"runtime_role";
GRANT SELECT, INSERT, UPDATE ON mondo.removal_notices TO :"runtime_role";
GRANT SELECT, INSERT ON mondo.instrument_drafts, mondo.revisions, mondo.question_domains TO :"runtime_role";
REVOKE UPDATE, DELETE, TRUNCATE ON mondo.revisions FROM :"runtime_role";

-- Read-only migration readiness checks use the ledger in the installed plan.
GRANT SELECT ON ALL TABLES IN SCHEMA pgmigrate TO :"runtime_role";
GRANT SELECT ON keiro_read.projection_group_status_v1 TO :"runtime_role";
