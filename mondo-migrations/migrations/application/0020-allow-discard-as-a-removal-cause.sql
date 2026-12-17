-- A discard removes visitor responses that the instrument's owner, as a
-- person, or the operator does not want kept. Its audit names the instrument
-- it was scoped to and nothing of what it removed.
ALTER TABLE mondo.removal_audit DROP CONSTRAINT removal_audit_cause_check;
ALTER TABLE mondo.removal_audit ADD CONSTRAINT removal_audit_cause_check
    CHECK (cause IN ('erasure','withdrawal','retention','discard'));
ALTER TABLE mondo.removal_audit DROP CONSTRAINT removal_audit_authorized_by_check;
ALTER TABLE mondo.removal_audit ADD CONSTRAINT removal_audit_authorized_by_check
    CHECK (authorized_by IN ('operator','respondent','retention-policy','owner'));
ALTER TABLE mondo.removal_audit DROP CONSTRAINT removal_audit_check1;
ALTER TABLE mondo.removal_audit ADD CONSTRAINT removal_audit_cause_authority CHECK ((cause,authorized_by) IN (
    ('erasure','operator'),('withdrawal','respondent'),('retention','retention-policy'),
    ('discard','owner'),('discard','operator')
));
ALTER TABLE mondo.removal_audit ADD COLUMN instrument_id text;
ALTER TABLE mondo.removal_audit ADD CONSTRAINT removal_audit_discard_scope
    CHECK ((cause = 'discard') = (instrument_id IS NOT NULL));

-- The scope is part of the decision: completing an audit cannot change it.
CREATE OR REPLACE FUNCTION mondo.keep_removal_decision() RETURNS trigger
LANGUAGE plpgsql AS $$
BEGIN
    IF TG_OP = 'DELETE' THEN RAISE EXCEPTION 'A removal decision cannot be deleted'; END IF;
    IF (NEW.removal_id,NEW.cause,NEW.authorized_by,NEW.started_at,NEW.instrument_id)
        IS DISTINCT FROM (OLD.removal_id,OLD.cause,OLD.authorized_by,OLD.started_at,OLD.instrument_id)
        OR OLD.completed_at IS NOT NULL OR NEW.completed_at IS NULL THEN
        RAISE EXCEPTION 'A removal decision can only be completed once';
    END IF;
    RETURN NEW;
END;
$$;
