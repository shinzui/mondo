CREATE TABLE mondo.fact_deliveries (
    outbox_id uuid PRIMARY KEY,
    delivery_id text NOT NULL UNIQUE,
    instrument_id text NOT NULL,
    actor_subject text NOT NULL,
    body bytea NOT NULL,
    created_at timestamptz NOT NULL
);

CREATE INDEX fact_deliveries_actor ON mondo.fact_deliveries (actor_subject);
