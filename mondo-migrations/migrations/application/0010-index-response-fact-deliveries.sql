ALTER TABLE mondo.fact_deliveries ADD COLUMN response_id text;
CREATE INDEX fact_deliveries_response ON mondo.fact_deliveries (response_id);
