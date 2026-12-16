CREATE TABLE mondo.invitation_identity (
    invitation_id text PRIMARY KEY,
    instrument_id text NOT NULL,
    subject_ref text,
    subject_kind text CHECK (subject_kind IN ('person', 'agent')),
    recipient_ref text CHECK (char_length(recipient_ref) BETWEEN 1 AND 256),
    revision bigint NOT NULL CHECK (revision > 0),
    identity_policy text NOT NULL CHECK (identity_policy IN ('attributed', 'confidential', 'anonymous')),
    voluntary boolean NOT NULL,
    state text NOT NULL CHECK (state IN ('issued', 'declined', 'revoked', 'expired')),
    deadline timestamptz,
    last_link_number bigint NOT NULL DEFAULT 0 CHECK (last_link_number >= 0),
    created_at timestamptz NOT NULL,
    updated_at timestamptz NOT NULL,
    CHECK ((subject_ref IS NULL) = (subject_kind IS NULL)),
    CHECK (subject_ref IS NULL OR (recipient_ref IS NULL AND last_link_number = 0)),
    CHECK (subject_ref IS NOT NULL OR last_link_number > 0)
);

CREATE UNIQUE INDEX invitation_one_per_subject
    ON mondo.invitation_identity (instrument_id, subject_kind, subject_ref)
    WHERE subject_ref IS NOT NULL;
CREATE UNIQUE INDEX invitation_one_per_recipient
    ON mondo.invitation_identity (instrument_id, recipient_ref)
    WHERE recipient_ref IS NOT NULL;
CREATE INDEX invitation_subject_lookup
    ON mondo.invitation_identity (subject_kind, subject_ref, invitation_id)
    WHERE subject_ref IS NOT NULL;
CREATE INDEX invitation_close_scan
    ON mondo.invitation_identity (instrument_id, invitation_id)
    WHERE state = 'issued';

CREATE TABLE mondo.invitation_links (
    digest bytea PRIMARY KEY CHECK (octet_length(digest) = 32),
    invitation_id text NOT NULL REFERENCES mondo.invitation_identity (invitation_id),
    link_number bigint NOT NULL CHECK (link_number > 0),
    expires_at timestamptz NOT NULL,
    revoked_at timestamptz,
    UNIQUE (invitation_id, link_number)
);
CREATE UNIQUE INDEX invitation_one_active_link
    ON mondo.invitation_links (invitation_id) WHERE revoked_at IS NULL;

-- A member position identifies exactly one subject within the parent receipt's
-- fingerprinted, sorted, duplicate-free audience. No raw audience is stored.
CREATE TABLE mondo.invitation_receipt_members (
    parent_command_id text NOT NULL REFERENCES mondo.command_receipts (command_id) ON DELETE CASCADE,
    member_position integer NOT NULL CHECK (member_position >= 0),
    invitation_id text NOT NULL,
    disposition text NOT NULL CHECK (disposition IN ('created', 'existing')),
    link_number bigint CHECK (link_number > 0),
    PRIMARY KEY (parent_command_id, member_position)
);
CREATE INDEX invitation_receipt_dependency ON mondo.invitation_receipt_members (invitation_id, parent_command_id);
