CREATE TABLE mondo.responses (
    response_id text PRIMARY KEY,
    instrument_id text NOT NULL,
    revision bigint NOT NULL CHECK (revision > 0),
    identity_policy text NOT NULL CHECK (identity_policy IN ('attributed', 'confidential', 'anonymous')),
    respondent_kind text NOT NULL CHECK (respondent_kind IN ('person', 'agent', 'link-holder')),
    subject_ref text,
    collection_mode text NOT NULL CHECK (collection_mode IN ('form', 'api', 'conversation')),
    run_reference text,
    state text NOT NULL CHECK (state IN ('in_progress', 'submitted', 'expired')),
    opened_at timestamptz NOT NULL,
    submitted_at timestamptz,
    submitted_path jsonb,
    CHECK ((respondent_kind = 'link-holder') = (subject_ref IS NULL)),
    CHECK (respondent_kind <> 'agent' OR run_reference IS NOT NULL),
    CHECK ((state = 'submitted') = (submitted_at IS NOT NULL AND submitted_path IS NOT NULL))
);
CREATE INDEX responses_instrument_revision ON mondo.responses (instrument_id, revision, response_id);
CREATE INDEX responses_respondent ON mondo.responses (respondent_kind, subject_ref);
