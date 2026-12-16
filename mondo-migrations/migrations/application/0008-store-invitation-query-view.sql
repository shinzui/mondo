CREATE TABLE mondo.invitations (
    invitation_id text PRIMARY KEY,
    instrument_id text NOT NULL,
    subject_ref text,
    subject_kind text CHECK (subject_kind IN ('person', 'agent')),
    revision bigint NOT NULL CHECK (revision > 0),
    state text NOT NULL CHECK (state IN ('issued', 'declined', 'revoked', 'expired')),
    deadline timestamptz,
    issued_at timestamptz NOT NULL,
    ended_at timestamptz,
    CHECK ((subject_ref IS NULL) = (subject_kind IS NULL))
);
CREATE INDEX invitations_subject_page ON mondo.invitations
    (subject_kind, subject_ref, issued_at DESC, invitation_id DESC)
    WHERE subject_ref IS NOT NULL;
