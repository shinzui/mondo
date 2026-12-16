-- Replay cannot reconstruct this mapping because the Response stream omits
-- the Invitation identifier. This table is independent of all rebuild groups.
CREATE TABLE mondo.response_identity (
    invitation_id text PRIMARY KEY,
    response_id text NOT NULL UNIQUE,
    instrument_id text NOT NULL,
    revision bigint NOT NULL CHECK (revision > 0)
);
CREATE INDEX response_identity_instrument ON mondo.response_identity (instrument_id);

CREATE TABLE mondo.response_state (
    response_id text PRIMARY KEY,
    instrument_id text NOT NULL,
    revision bigint NOT NULL CHECK (revision > 0),
    state text NOT NULL CHECK (state IN ('in_progress', 'submitted', 'expired')),
    save_count bigint NOT NULL DEFAULT 0 CHECK (save_count >= 0),
    opened_at timestamptz NOT NULL,
    submitted_at timestamptz
);
