ALTER TABLE mondo.response_state DROP CONSTRAINT response_state_state_check;
ALTER TABLE mondo.response_state ADD CONSTRAINT response_state_state_check
    CHECK (state IN ('in_progress','submitted','expired','withdrawn'));
ALTER TABLE mondo.fact_deliveries ADD COLUMN blocked_for_removal boolean NOT NULL DEFAULT false;
ALTER TABLE mondo.fact_deliveries ADD COLUMN sending_until timestamptz;
ALTER TABLE mondo.fact_deliveries ADD COLUMN removal_notice text REFERENCES mondo.removal_audit (removal_id);
CREATE UNIQUE INDEX fact_deliveries_removal_notice ON mondo.fact_deliveries (removal_notice) WHERE removal_notice IS NOT NULL;

CREATE TABLE mondo.removal_notices (
    removal_id text PRIMARY KEY REFERENCES mondo.removal_audit (removal_id),
    deliver_until timestamptz NOT NULL,
    disposition text NOT NULL DEFAULT 'pending'
        CHECK (disposition IN ('pending','delivered','rejected','disabled','budget_exhausted','erasure_priority'))
);
