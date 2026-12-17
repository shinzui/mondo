module Mondo.Response.Withdrawal (withdrawRespondentResponse) where

import Data.Time (getCurrentTime)
import Hasql.Transaction qualified as Tx
import Mondo.App.Config (AppConfig)
import Mondo.Instrument.Command (mintCommandId)
import Mondo.Integration.Producer (prepareResponseWithdrawn)
import Mondo.Invitation.Command (CommandId)
import Mondo.Removal
import Mondo.Response.Admission
import Mondo.Response.Authoring
import Mondo.Response.Command hiding (ResponseEnded)
import Mondo.Response.Fold (ResponseHistory (..))
import Mondo.Response.Reservation (ResponseRecord (..))

withdrawRespondentResponse :: AppConfig -> RespondentAccess -> (CommandId -> RemovalId -> Tx.Transaction Bool) -> IO (Either ResponseProblem RemovalId)
withdrawRespondentResponse config access claim =
  readRespondentDocument config access >>= \case
    Left refusal -> pure (Left refusal)
    Right document -> do
      mintedJob <- mintRemovalId
      mintedCommand <- mintCommandId
      now <- getCurrentTime
      case (mintedJob, mintedCommand) of
        (Right job, Right command) -> do
          let invitation = accessInvitation access
              response = document.record.responseId
              event = WithdrawResponseData response command now
          notice <- prepareResponseWithdrawn invitation document.history.opening event
          case notice of
            Left _ -> pure (Left ResponseDependencyUnavailable)
            Right enqueue -> do
              let guard =
                    readerReservation access >>= \case
                      Left problem -> pure (Left (AdmissionFailed problem))
                      Right (_, live)
                        | live.responseId == response -> do
                            removal <- beginRemoval job (RespondentWithdrawal invitation response) (maybe (pure False) (claim command))
                            case removal of
                              Right (Just accepted) -> enqueue accepted >> pure (Right ())
                              Right Nothing -> pure (Left (AdmissionFailed ResponseAbsent))
                              Left RemovalReceiptConflict -> pure (Left ResponseReceiptConflict)
                              Left _ -> pure (Left ResponseDependencyUnavailable)
                      _ -> pure (Left (AdmissionFailed ResponseAbsent))
              decision <- runResponseCommand config (WithdrawResponse event) guard
              pure $ case decision of
                ResponseAccepted -> Right job
                ResponseGuardRefused problem -> Left problem
                ResponseSilent _ -> Left (AdmissionFailed ResponseAbsent)
                ResponseRefused _ -> Left (AdmissionFailed ResponseAbsent)
                _ -> Left ResponseDependencyUnavailable
        _ -> pure (Left ResponseDependencyUnavailable)
