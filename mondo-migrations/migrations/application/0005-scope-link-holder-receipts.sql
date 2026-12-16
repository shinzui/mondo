ALTER TABLE mondo.command_receipts DROP CONSTRAINT command_receipts_actor_kind_check;
ALTER TABLE mondo.command_receipts ADD CONSTRAINT command_receipts_actor_kind_check
    CHECK (actor_kind IN ('person', 'agent', 'link'));
