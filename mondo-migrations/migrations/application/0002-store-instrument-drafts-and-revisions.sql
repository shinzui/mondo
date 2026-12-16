ALTER TABLE mondo.instrument_state
    ADD COLUMN state text NOT NULL DEFAULT 'draft' CHECK (state IN ('draft', 'open', 'closed')),
    ADD COLUMN current_revision bigint NOT NULL DEFAULT 0 CHECK (current_revision >= 0),
    ADD COLUMN draft_sequence bigint NOT NULL DEFAULT 0 CHECK (draft_sequence >= 0),
    ADD COLUMN default_deadline timestamptz,
    ADD COLUMN voluntary boolean NOT NULL DEFAULT false,
    ADD COLUMN minimum_group_size bigint NOT NULL DEFAULT 1 CHECK (minimum_group_size > 0),
    ADD COLUMN retention_days bigint CHECK (retention_days > 0),
    ADD COLUMN updated_at timestamptz NOT NULL DEFAULT statement_timestamp();

UPDATE mondo.instrument_state authority
SET updated_at = view.created_at
FROM mondo.instruments view
WHERE authority.instrument_id = view.instrument_id;

ALTER TABLE mondo.instruments
    ADD COLUMN current_revision bigint NOT NULL DEFAULT 0 CHECK (current_revision >= 0);

-- Drafts are addressed by sequence so a live command receipt can recover the
-- exact saved version after a later replacement.
CREATE TABLE mondo.instrument_drafts (
    instrument_id text NOT NULL,
    sequence bigint NOT NULL CHECK (sequence > 0),
    definition jsonb NOT NULL,
    drafter_subject text NOT NULL,
    drafter_kind text NOT NULL CHECK (drafter_kind IN ('person', 'agent')),
    updated_at timestamptz NOT NULL,
    PRIMARY KEY (instrument_id, sequence)
);

CREATE TABLE mondo.revisions (
    instrument_id text NOT NULL,
    number bigint NOT NULL CHECK (number > 0),
    definition jsonb NOT NULL,
    draft_sequence bigint NOT NULL CHECK (draft_sequence > 0),
    published_by text NOT NULL,
    published_at timestamptz NOT NULL,
    PRIMARY KEY (instrument_id, number)
);

-- The first published domain for a question survives intervening revisions
-- that omit it. An admission query needs only the identifiers being published.
CREATE TABLE mondo.question_domains (
    instrument_id text NOT NULL,
    question_id text NOT NULL,
    domain jsonb NOT NULL,
    PRIMARY KEY (instrument_id, question_id)
);

REVOKE ALL ON mondo.revisions FROM PUBLIC;
