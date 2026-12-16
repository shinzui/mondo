ALTER TABLE mondo.response_identity ALTER COLUMN response_id DROP NOT NULL;
ALTER TABLE mondo.response_identity ALTER COLUMN instrument_id DROP NOT NULL;
ALTER TABLE mondo.response_identity ALTER COLUMN revision DROP NOT NULL;
ALTER TABLE mondo.response_identity ADD CONSTRAINT response_reservation_live_or_spent CHECK (
    (response_id IS NULL AND instrument_id IS NULL AND revision IS NULL)
    OR (response_id IS NOT NULL AND instrument_id IS NOT NULL AND revision IS NOT NULL)
);

ALTER TABLE mondo.command_receipts ADD COLUMN suppressed boolean NOT NULL DEFAULT false;
ALTER TABLE mondo.command_receipts DROP CONSTRAINT command_receipts_actor_kind_check;
ALTER TABLE mondo.command_receipts ADD CONSTRAINT command_receipts_actor_kind_check
    CHECK (actor_kind IN ('person','agent','link','operator'));

CREATE TABLE mondo.removal_audit (
    removal_id text PRIMARY KEY,
    cause text NOT NULL CHECK (cause IN ('erasure','withdrawal','retention')),
    authorized_by text NOT NULL CHECK (authorized_by IN ('operator','respondent','retention-policy')),
    started_at timestamptz NOT NULL DEFAULT statement_timestamp(),
    completed_at timestamptz,
    verified_count bigint CHECK (verified_count >= 0),
    CHECK ((completed_at IS NULL) = (verified_count IS NULL)),
    CHECK ((cause,authorized_by) IN (('erasure','operator'),('withdrawal','respondent'),('retention','retention-policy')))
);
CREATE INDEX removal_unfinished ON mondo.removal_audit (started_at,removal_id) WHERE completed_at IS NULL;

CREATE FUNCTION mondo.keep_removal_decision() RETURNS trigger
LANGUAGE plpgsql AS $$
BEGIN
    IF TG_OP = 'DELETE' THEN RAISE EXCEPTION 'A removal decision cannot be deleted'; END IF;
    IF (NEW.removal_id,NEW.cause,NEW.authorized_by,NEW.started_at)
        IS DISTINCT FROM (OLD.removal_id,OLD.cause,OLD.authorized_by,OLD.started_at)
        OR OLD.completed_at IS NOT NULL OR NEW.completed_at IS NULL THEN
        RAISE EXCEPTION 'A removal decision can only be completed once';
    END IF;
    RETURN NEW;
END;
$$;
CREATE TRIGGER keep_removal_decision BEFORE UPDATE OR DELETE ON mondo.removal_audit
    FOR EACH ROW EXECUTE FUNCTION mondo.keep_removal_decision();

CREATE TABLE mondo.removal_streams (
    removal_id text NOT NULL REFERENCES mondo.removal_audit (removal_id),
    target_kind text NOT NULL CHECK (target_kind IN ('invitation','response')),
    target_id text NOT NULL,
    invitation_id text NOT NULL,
    through_position bigint NOT NULL CHECK (through_position >= 0),
    deleted boolean NOT NULL DEFAULT false,
    waiting_on_lease boolean NOT NULL DEFAULT false,
    PRIMARY KEY (target_kind,target_id),
    CHECK (target_kind <> 'invitation' OR target_id = invitation_id)
);
CREATE INDEX removal_streams_job ON mondo.removal_streams (removal_id,target_kind,target_id);
CREATE INDEX removal_streams_invitation ON mondo.removal_streams (invitation_id,removal_id);

CREATE TABLE mondo.removal_dependencies (
    removal_id text NOT NULL REFERENCES mondo.removal_audit (removal_id),
    requires_removal text NOT NULL REFERENCES mondo.removal_audit (removal_id),
    PRIMARY KEY (removal_id,requires_removal),
    CHECK (removal_id <> requires_removal)
);

CREATE TABLE mondo.removal_subjects (
    removal_id text PRIMARY KEY REFERENCES mondo.removal_audit (removal_id),
    subject_kind text NOT NULL CHECK (subject_kind IN ('person','agent')),
    subject_ref text NOT NULL,
    UNIQUE (subject_kind,subject_ref)
);
