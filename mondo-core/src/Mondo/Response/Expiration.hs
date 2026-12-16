module Mondo.Response.Expiration (expireResponseForInvitation) where

import Data.Time (getCurrentTime)
import Kiroku.Store.Transaction (runTransaction)
import Mondo.App.Config (AppConfig (..))
import Mondo.Instrument.Command (mintCommandId)
import Mondo.Invitation.Command (InvitationId)
import Mondo.Invitation.Persistence qualified as Invitation
import Mondo.Postgres.Runner (runStore)
import Mondo.Response.Admission (reservationOn)
import Mondo.Response.Command
import Mondo.Response.Identity (ResponseId)
import Mondo.Response.Reservation qualified as Response

-- Called from the Invitation ending subscription. A submitted or already
-- expired response is stable under redelivery.
expireResponseForInvitation :: AppConfig -> InvitationId -> IO (Either () Bool)
expireResponseForInvitation config invitation = do
  target <- runStore config.store (runTransaction eligible)
  case target of
    Right (Right (Just response)) -> apply response
    Right (Right Nothing) -> pure (Right False)
    _ -> pure (Left ())
  where
    eligible =
      Invitation.lockInvitation invitation >>= \case
        Just row
          | row.state /= Invitation.Issued -> do
              now <- Invitation.databaseNow
              reservationOn row >>= \case
                Right (Response.Reserved response) | response.state == Response.InProgress && not (Response.retentionPassed now response) -> pure (Right (Just response.responseId))
                Right _ -> pure (Right Nothing)
                Left _ -> pure (Left ())
        _ -> pure (Right Nothing)

    apply :: ResponseId -> IO (Either () Bool)
    apply response = do
      allocated <- mintCommandId
      at <- getCurrentTime
      case allocated of
        Left _ -> pure (Left ())
        Right command -> do
          let guard =
                eligible >>= \case
                  Right (Just current) | current == response -> pure (Right ())
                  Right _ -> pure (Left True)
                  Left () -> pure (Left False)
          runResponseCommand config (ExpireResponse (ExpireResponseData response command at)) guard >>= \case
            ResponseAccepted -> pure (Right True)
            ResponseSilent _ -> pure (Right False)
            ResponseGuardRefused True -> pure (Right False)
            _ -> pure (Left ())
