-- A visitor response has no invitation, so its removal target has none.
-- Invitation targets still carry their own identifier, now stated explicitly
-- because a null would otherwise satisfy the old check.
ALTER TABLE mondo.removal_streams ALTER COLUMN invitation_id DROP NOT NULL;
ALTER TABLE mondo.removal_streams DROP CONSTRAINT removal_streams_check;
ALTER TABLE mondo.removal_streams
    ADD CONSTRAINT removal_streams_invitation_target
    CHECK (target_kind <> 'invitation' OR (invitation_id IS NOT NULL AND target_id = invitation_id));
