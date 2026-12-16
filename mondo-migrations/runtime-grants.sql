\set ON_ERROR_STOP on

GRANT USAGE ON SCHEMA mondo, keiro, kiroku, pgmigrate TO :"runtime_role";
GRANT SELECT, INSERT, UPDATE, DELETE ON ALL TABLES IN SCHEMA keiro, kiroku TO :"runtime_role";
GRANT USAGE, SELECT ON ALL SEQUENCES IN SCHEMA keiro, kiroku TO :"runtime_role";

GRANT SELECT, INSERT, UPDATE, DELETE ON
    mondo.instrument_state, mondo.instruments, mondo.command_receipts, mondo.fact_deliveries,
    mondo.invitation_identity, mondo.invitation_links, mondo.invitation_receipt_members, mondo.invitations, mondo.timer_targets,
    mondo.response_identity, mondo.response_state, mondo.responses
    TO :"runtime_role";
GRANT SELECT, INSERT ON mondo.instrument_drafts, mondo.revisions, mondo.question_domains TO :"runtime_role";
REVOKE UPDATE, DELETE, TRUNCATE ON mondo.revisions FROM :"runtime_role";

-- Read-only migration readiness checks use the ledger in the installed plan.
GRANT SELECT ON ALL TABLES IN SCHEMA pgmigrate TO :"runtime_role";
