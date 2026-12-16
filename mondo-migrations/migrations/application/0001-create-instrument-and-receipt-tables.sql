CREATE SCHEMA mondo;

-- Command admission reads this index inside the append transaction.
CREATE TABLE mondo.instrument_state (
    instrument_id text PRIMARY KEY,
    owner_subject text NOT NULL,
    identity_policy text NOT NULL CHECK (identity_policy IN ('attributed', 'confidential', 'anonymous'))
);

-- This view is written by the instrument subscription and can be rebuilt.
CREATE TABLE mondo.instruments (
    instrument_id text PRIMARY KEY,
    owner_subject text NOT NULL,
    drafter_subject text NOT NULL,
    drafter_kind text NOT NULL CHECK (drafter_kind IN ('person', 'agent')),
    title text NOT NULL,
    identity_policy text NOT NULL CHECK (identity_policy IN ('attributed', 'confidential', 'anonymous')),
    state text NOT NULL,
    created_at timestamptz NOT NULL
);

-- Only successful commands commit a receipt. A renderer uses the committed
-- position to wait for the view and can resume that wait on retry.
CREATE TABLE mondo.command_receipts (
    actor_kind text NOT NULL CHECK (actor_kind IN ('person', 'agent')),
    actor_subject text NOT NULL,
    request_key text NOT NULL,
    operation text NOT NULL,
    fingerprint bytea NOT NULL CHECK (octet_length(fingerprint) = 32),
    fingerprint_key_id text NOT NULL,
    command_id text NOT NULL UNIQUE,
    resource_id text NOT NULL,
    committed_position bigint,
    expires_at timestamptz NOT NULL,
    PRIMARY KEY (actor_kind, actor_subject, request_key)
);

CREATE INDEX command_receipts_expiry ON mondo.command_receipts (expires_at);
