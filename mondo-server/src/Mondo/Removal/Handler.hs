module Mondo.Removal.Handler (operatorRemovalHandlers, refusedRemoval, renderRemovalStatus) where

import Control.Monad.IO.Class (liftIO)
import Data.Text (Text)
import Kiroku.Store.Transaction (runTransaction)
import Mondo.Api.Problem qualified as Problem
import Mondo.App.Config (AppConfig (..))
import Mondo.Authorization (Decision (Permit), authorizeOperator)
import Mondo.Instrument.Command (mintCommandId)
import Mondo.Invitation.Command (invitationIdText, parseInvitationId)
import Mondo.Invitation.Handler (InvitationRuntime (..))
import Mondo.Postgres.Runner (runStore)
import Mondo.Receipt
import Mondo.Removal
import Mondo.Removal.Api qualified as Api
import Mondo.Server.Seam (withReceipt)
import Mondo.Subject (Caller, SubjectKind (..), parseSubjectRef, subjectKindText, subjectRefText)
import Servant.Server (Handler)
import Servant.Server.Generic (AsServerT)

operatorRemovalHandlers :: InvitationRuntime -> Caller -> Api.OperatorRemovalApi (AsServerT Handler)
operatorRemovalHandlers runtime caller
  | authorizeOperator caller /= Permit = refusedRemoval
  | otherwise =
      Api.OperatorRemovalApi
        { erase = \rawKey request -> case (parseRequestKey rawKey, parseErasure request) of
            (Just key, Just target) -> liftIO (runErasure runtime caller key target)
            _ -> pure (Api.ErasureOutcome (Problem.resultFor Problem.InvalidRequest)),
          removalStatus = \identifier -> liftIO $ case parseRemovalId identifier of
            Left _ -> pure (Problem.resultFor Problem.RemovalNotFound)
            Right job -> do
              known <- runStore runtime.config.store (runTransaction (readRemoval job))
              pure $ case known of
                Right (Just report) -> Problem.Success (renderRemovalStatus report)
                Right Nothing -> Problem.resultFor Problem.RemovalNotFound
                Left _ -> Problem.resultFor Problem.DependencyUnavailable
        }

refusedRemoval :: Api.OperatorRemovalApi (AsServerT Handler)
refusedRemoval =
  Api.OperatorRemovalApi
    { erase = \_ _ -> pure (Api.ErasureOutcome (Problem.resultFor Problem.Forbidden)),
      removalStatus = \_ -> pure (Problem.resultFor Problem.Forbidden)
    }

parseErasure :: Api.ErasureRequest -> Maybe ErasureTarget
parseErasure request = case (request.kind, request.subject, request.invitationId) of
  (Just kind, Just subject, Nothing) -> EraseSubject <$> parseKind kind <*> parseSubjectRef subject
  (Nothing, Nothing, Just invitation) -> either (const Nothing) (Just . EraseLinkHolder) (parseInvitationId invitation)
  _ -> Nothing
  where
    parseKind "person" = Just Person
    parseKind "agent" = Just Agent
    parseKind _ = Nothing

runErasure :: InvitationRuntime -> Caller -> RequestKey -> ErasureTarget -> IO Api.ErasureResult
runErasure runtime caller key target =
  withReceipt runtime.config runtime.keys input rejected attempt (pure . renderAttempt) recover
  where
    input = ReceiptInput (ErasureActor caller) key "erase-respondent" Nothing (targetFields target)
    rejected = Api.ErasureOutcome . Problem.resultFor

    attempt = do
      minted <- mintRemovalId
      command <- mintCommandId
      case (minted, command) of
        (Right job, Right commandId) -> do
          let claim = \case
                Just identifier -> (== Claimed) <$> claimReceipt runtime.keys runtime.window input commandId (removalIdText identifier)
                Nothing -> pure False
          accepted <- runStore runtime.config.store (runTransaction (beginRemoval job (OperatorErasure caller target) claim))
          pure (either (const (Left RemovalUnavailable)) id accepted)
        _ -> pure (Left RemovalUnavailable)

    renderAttempt = \case
      Left RemovalForbidden -> rejected Problem.Forbidden
      Left RemovalUnavailable -> rejected Problem.DependencyUnavailable
      Left RemovalReceiptConflict -> rejected Problem.RequestKeyConflict
      Left _ -> rejected Problem.DependencyUnavailable
      Right Nothing -> Api.ErasureNoTarget
      Right (Just identifier) -> Api.ErasureOutcome (Problem.Success (Api.RemovalAccepted (removalIdText identifier)))

    recover receipt = case parseRemovalId receipt.resourceId of
      Left _ -> pure (rejected Problem.RemovalNotFound)
      Right job -> do
        known <- runStore runtime.config.store (runTransaction (readRemoval job))
        pure $ case known of
          Right (Just _) -> renderAttempt (Right (Just job))
          Right Nothing -> rejected Problem.RemovalNotFound
          Left _ -> rejected Problem.DependencyUnavailable

targetFields :: ErasureTarget -> [Text]
targetFields = \case
  EraseSubject kind subject -> ["subject", subjectKindText kind, subjectRefText subject]
  EraseLinkHolder invitation -> ["link", invitationIdText invitation]

renderRemovalStatus :: RemovalReport -> Api.RemovalStatus
renderRemovalStatus report =
  Api.RemovalStatus (removalIdText report.removalId) report.cause state report.startedAt report.completedAt report.streamCount
  where
    state
      | Just _ <- report.completedAt = "complete"
      | report.waitingOnLease = "waiting_on_lease"
      | otherwise = "pending"
