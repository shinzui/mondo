CREATE TABLE mondo.timer_targets (
    timer_id uuid PRIMARY KEY,
    invitation_id text NOT NULL,
    expected_deadline timestamptz NOT NULL
);
CREATE INDEX invitation_timer_lookup ON mondo.timer_targets (invitation_id);
