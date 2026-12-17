-- Public access is the owner's versioned settings value. Null means never set.
ALTER TABLE mondo.instrument_state ADD COLUMN public_access jsonb;

-- A visitor response has no reservation in response_identity. This flag is
-- the only authoritative way to tell it apart from an invited response.
ALTER TABLE mondo.response_state ADD COLUMN visitor boolean NOT NULL DEFAULT false;
CREATE INDEX response_state_visitor_submitted ON mondo.response_state (instrument_id, submitted_at)
    WHERE visitor;

ALTER TABLE mondo.responses DROP CONSTRAINT responses_respondent_kind_check;
ALTER TABLE mondo.responses ADD CONSTRAINT responses_respondent_kind_check
    CHECK (respondent_kind IN ('person','agent','link-holder','visitor'));
ALTER TABLE mondo.responses DROP CONSTRAINT responses_check;
ALTER TABLE mondo.responses ADD CONSTRAINT responses_subject_by_kind
    CHECK ((respondent_kind IN ('link-holder','visitor')) = (subject_ref IS NULL));

-- A visitor receipt is scoped to its instrument. When its response is removed
-- the receipt keeps only the spent key digest until it expires.
ALTER TABLE mondo.command_receipts DROP CONSTRAINT command_receipts_actor_kind_check;
ALTER TABLE mondo.command_receipts ADD CONSTRAINT command_receipts_actor_kind_check
    CHECK (actor_kind IN ('person','agent','link','operator','visitor'));
ALTER TABLE mondo.command_receipts ALTER COLUMN fingerprint DROP NOT NULL;
ALTER TABLE mondo.command_receipts ALTER COLUMN fingerprint_key_id DROP NOT NULL;
ALTER TABLE mondo.command_receipts ALTER COLUMN command_id DROP NOT NULL;
ALTER TABLE mondo.command_receipts ALTER COLUMN resource_id DROP NOT NULL;
ALTER TABLE mondo.command_receipts ADD CONSTRAINT command_receipts_complete_or_spent CHECK (
    (fingerprint IS NOT NULL AND fingerprint_key_id IS NOT NULL AND command_id IS NOT NULL AND resource_id IS NOT NULL)
    OR (actor_kind = 'visitor' AND suppressed
        AND fingerprint IS NULL AND fingerprint_key_id IS NULL AND command_id IS NULL
        AND resource_id IS NULL AND committed_position IS NULL)
);
