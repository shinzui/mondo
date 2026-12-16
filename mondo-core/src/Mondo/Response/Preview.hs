module Mondo.Response.Preview (ResponsePreview (..), readResponsePreview) where

import Data.Text (Text)
import Kiroku.Store.Transaction (runTransaction)
import Mondo.App.Config (AppConfig (..))
import Mondo.Instrument.Definition (Definition (..))
import Mondo.Instrument.Persistence (InstrumentAuthority (..), RevisionRow (..), loadAuthorityShared, loadRevision)
import Mondo.Invitation.Persistence qualified as Invitation
import Mondo.Invitation.Precondition qualified as Invitation
import Mondo.Postgres.Runner (runStore)
import Mondo.Response.Admission
import Mondo.Response.Participation (Participation, participation)
import Mondo.Response.Reservation qualified as Response
import Numeric.Natural (Natural)

data ResponsePreview = ResponsePreview
  { invitation :: !Invitation.InvitationRow,
    title :: !Text,
    retentionDays :: !Natural,
    consentText :: !Text,
    participation :: !Participation
  }
  deriving stock (Eq, Show)

readResponsePreview :: AppConfig -> RespondentAccess -> IO (Either ResponseAdmission ResponsePreview)
readResponsePreview config access = do
  result <-
    runStore config.store $
      runTransaction $
        authenticateInvitation access >>= \case
          Left refusal -> pure (Left refusal)
          Right invitation -> do
            now <- Invitation.databaseNow
            binding <- fmap (hideDue now) <$> reservationOn invitation
            allowed <- case access of
              SubjectAccess {} -> pure (Right ())
              LinkAccess {} -> case binding of
                Right (Response.Reserved record) | record.state == Response.Submitted -> pure (Right ())
                Right Response.Spent -> pure (Right ())
                Right _ ->
                  Invitation.checkOutstanding invitation >>= \case
                    Right _ -> pure (Right ())
                    Left Invitation.AdmissionChanged -> pure (Left ResponseAdmissionUnavailable)
                    Left _ -> pure (Left RespondentLinkMissing)
                Left problem -> pure (Left problem)
            case allowed >> binding of
              Left refusal -> pure (Left refusal)
              Right reservation -> do
                authority <- loadAuthorityShared invitation.instrumentId
                revision <- loadRevision invitation.instrumentId invitation.revisionNumber
                title <- Invitation.invitationInstrumentTitle invitation.instrumentId
                pure $ case (authority >>= (.retentionDays), revision, title) of
                  (Just days, Just pinned, Just instrumentTitle) ->
                    Right (ResponsePreview invitation instrumentTitle days pinned.definition.consentText (participation reservation))
                  _ -> Left ResponseAdmissionUnavailable
  pure (either (const (Left ResponseAdmissionUnavailable)) id result)
  where
    hideDue now (Response.Reserved response) | Response.retentionPassed now response = Response.Spent
    hideDue _ reservation = reservation
