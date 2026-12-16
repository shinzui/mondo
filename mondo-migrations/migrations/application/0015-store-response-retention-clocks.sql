ALTER TABLE mondo.response_state ADD COLUMN retention_due_at timestamptz;

WITH expiry_times AS (
    SELECT stream.stream_name, (event.data->>'changedAt')::timestamptz AS expired_at
    FROM kiroku.streams stream
    JOIN kiroku.stream_events membership USING (stream_id)
    JOIN kiroku.events event USING (event_id)
    WHERE stream.category='response' AND event.event_type='ResponseExpired'
)
UPDATE mondo.response_state response
SET retention_due_at=(
    CASE response.state
      WHEN 'expired' THEN coalesce(
        (SELECT expired_at FROM expiry_times WHERE stream_name='response-'||response.response_id),
        response.opened_at
      )
      ELSE coalesce(response.submitted_at,response.opened_at)
    END
) + instrument.retention_days * interval '24 hours'
FROM mondo.instrument_state instrument
WHERE instrument.instrument_id=response.instrument_id AND response.state<>'withdrawn';

CREATE INDEX response_retention_due ON mondo.response_state (retention_due_at,response_id)
    WHERE state IN ('in_progress','submitted','expired');

ALTER TABLE mondo.timer_targets ALTER COLUMN invitation_id DROP NOT NULL;
ALTER TABLE mondo.timer_targets ADD COLUMN response_id text;
ALTER TABLE mondo.timer_targets ADD COLUMN response_stage text;
ALTER TABLE mondo.timer_targets ADD COLUMN removal_id text;
ALTER TABLE mondo.timer_targets ADD CONSTRAINT timer_target_kind CHECK (
    num_nonnulls(invitation_id,response_id,removal_id)=1 AND
    ((response_id IS NULL AND response_stage IS NULL) OR
     (response_id IS NOT NULL AND response_stage IS NOT NULL AND response_stage IN ('in_progress','submitted','expired')))
);
CREATE INDEX timer_response_lookup ON mondo.timer_targets (response_id) WHERE response_id IS NOT NULL;
CREATE INDEX timer_removal_lookup ON mondo.timer_targets (removal_id) WHERE removal_id IS NOT NULL;
