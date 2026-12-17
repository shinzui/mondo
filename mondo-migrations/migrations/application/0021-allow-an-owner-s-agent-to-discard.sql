-- An agent acting for an instrument's owner may discard its visitor
-- responses. The audit records the role, owner-agent, and never who.
ALTER TABLE mondo.removal_audit DROP CONSTRAINT removal_audit_authorized_by_check;
ALTER TABLE mondo.removal_audit ADD CONSTRAINT removal_audit_authorized_by_check
    CHECK (authorized_by IN ('operator','respondent','retention-policy','owner','owner-agent'));
ALTER TABLE mondo.removal_audit DROP CONSTRAINT removal_audit_cause_authority;
ALTER TABLE mondo.removal_audit ADD CONSTRAINT removal_audit_cause_authority CHECK ((cause,authorized_by) IN (
    ('erasure','operator'),('withdrawal','respondent'),('retention','retention-policy'),
    ('discard','owner'),('discard','owner-agent'),('discard','operator')
));
