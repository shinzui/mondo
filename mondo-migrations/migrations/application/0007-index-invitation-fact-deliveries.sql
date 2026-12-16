ALTER TABLE mondo.fact_deliveries ALTER COLUMN actor_subject DROP NOT NULL;
ALTER TABLE mondo.fact_deliveries
    ADD COLUMN invitation_id text,
    ADD COLUMN recipient_kind text CHECK (recipient_kind IN ('person', 'agent')),
    ADD COLUMN recipient_subject text,
    ADD CONSTRAINT fact_delivery_recipient_complete
        CHECK ((recipient_kind IS NULL) = (recipient_subject IS NULL));
CREATE INDEX fact_deliveries_invitation ON mondo.fact_deliveries (invitation_id);
CREATE INDEX fact_deliveries_recipient ON mondo.fact_deliveries (recipient_kind, recipient_subject);
