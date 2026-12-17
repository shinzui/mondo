-- Public intake counted by instrument, UTC hour and outcome. A row names an
-- instrument and an hour and no respondent, client address or answer. The
-- daily cap reads today's `accepted` rows inside the append transaction.
CREATE TABLE mondo.public_intake_counts (
    instrument_id text NOT NULL,
    hour timestamptz NOT NULL CHECK (extract(epoch FROM hour)::bigint % 3600 = 0),
    outcome text NOT NULL CHECK (outcome IN (
        'accepted', 'replayed', 'invalid_answers', 'dropped_decoy', 'dropped_too_fast',
        'dropped_work', 'refused_token', 'refused_origin', 'refused_rate', 'refused_cap',
        'invalid_request', 'unavailable', 'read'
    )),
    count bigint NOT NULL CHECK (count > 0),
    PRIMARY KEY (instrument_id, hour, outcome)
);

-- The worker prunes old hours in bounded batches.
CREATE INDEX public_intake_counts_hour ON mondo.public_intake_counts (hour);
