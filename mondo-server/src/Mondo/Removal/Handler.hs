module Mondo.Removal.Handler (operatorRemovalHandlers, refusedRemoval, renderRemovalStatus, visitorDiscardHandlers, refusedDiscards) where

import Control.Monad.IO.Class (liftIO)
import Data.Text (Text)
import Data.Text qualified as Text
import Data.Time (UTCTime)
import Data.Time.Format.ISO8601 (iso8601Show)
import Kiroku.Store.Transaction (runTransaction)
import Mondo.Api.Problem qualified as Problem
import Mondo.App.Config (AppConfig (..))
import Mondo.App.Settings (Limits (..), Settings (..))
import Mondo.Authorization (Decision (Permit), authorizeOperator)
import Mondo.Instrument.Command (mintCommandId)
import Mondo.Instrument.Identity (InstrumentId, instrumentIdText, parseInstrumentId)
import Mondo.Instrument.Persistence (InstrumentAuthority (..), loadAuthority)
import Mondo.Invitation.Command (invitationIdText, parseInvitationId)
import Mondo.Invitation.Handler (InvitationRuntime (..))
import Mondo.Postgres.Runner (runStore)
import Mondo.Receipt
import Mondo.Removal
import Mondo.Removal.Api qualified as Api
import Mondo.Response.DiscardApi qualified as Discard
import Mondo.Response.Identity (parseResponseId, responseIdText)
import Mondo.Server.Seam (withReceipt)
import Mondo.Subject (Caller (..), SubjectKind (..), callerOwner, parseSubjectRef, subjectKindText, subjectRefText)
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
parseErasure request = case (request.kind, request.subject, request.invitationId, request.responseId) of
  (Just kind, Just subject, Nothing, Nothing) -> EraseSubject <$> parseKind kind <*> parseSubjectRef subject
  (Nothing, Nothing, Just invitation, Nothing) -> either (const Nothing) (Just . EraseLinkHolder) (parseInvitationId invitation)
  (Nothing, Nothing, Nothing, Just response) -> either (const Nothing) (Just . EraseVisitorResponse) (parseResponseId response)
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
  EraseVisitorResponse response -> ["visitor-response", responseIdText response]

renderRemovalStatus :: RemovalReport -> Api.RemovalStatus
renderRemovalStatus report =
  Api.RemovalStatus (removalIdText report.removalId) report.cause state report.startedAt report.completedAt report.streamCount
  where
    state
      | Just _ <- report.completedAt = "complete"
      | report.waitingOnLease = "waiting_on_lease"
      | otherwise = "pending"

-- Discarding visitor responses ---------------------------------------------

visitorDiscardHandlers :: InvitationRuntime -> Caller -> Text -> Discard.VisitorDiscardApi (AsServerT Handler)
visitorDiscardHandlers runtime caller raw = case parseInstrumentId raw of
  Left _ -> refusedDiscards Problem.InstrumentNotFound
  Right instrument ->
    Discard.VisitorDiscardApi
      { previewDiscard = \from to -> liftIO $ permitted instrument $ do
          counted <- runStore runtime.config.store (runTransaction (countDiscardable instrument from to))
          pure $ case counted of
            Right (Just count) -> Problem.Success (Discard.DiscardCount count)
            Right Nothing -> Problem.resultFor Problem.InvalidRequest
            Left _ -> Problem.resultFor Problem.DependencyUnavailable,
        discardWindow = \rawKey request -> liftIO $ case parseRequestKey rawKey of
          Nothing -> pure (Discard.DiscardOutcome (Problem.resultFor Problem.InvalidRequest))
          Just key ->
            permittedWith (Discard.DiscardOutcome . Problem.resultFor) instrument $
              runDiscard runtime caller instrument key (DiscardWindow request.submittedFrom request.submittedTo request.expectedCount),
        discardResponse = \rawResponse rawKey -> liftIO $ case (parseRequestKey rawKey, parseResponseId rawResponse) of
          (Nothing, _) -> pure (Problem.resultFor Problem.InvalidRequest)
          (_, Left _) -> permitted instrument (pure (Problem.resultFor Problem.ResponseNotFound))
          (Just key, Right response) -> permitted instrument $ do
            outcome <- runDiscard runtime caller instrument key (DiscardOne response)
            pure $ case outcome of
              Discard.DiscardOutcome result -> result
              -- One response always has a target or a refusal.
              Discard.DiscardNothing -> Problem.resultFor Problem.ResponseNotFound,
        discardStatus = \rawRemoval -> liftIO $ permitted instrument $ case parseRemovalId rawRemoval of
          Left _ -> pure (Problem.resultFor Problem.RemovalNotFound)
          Right job -> do
            known <- runStore runtime.config.store (runTransaction (readRemoval job))
            pure $ case known of
              Right (Just report)
                | report.cause == "discard" && report.instrument == Just raw -> Problem.Success (renderDiscardStatus report)
              Right _ -> Problem.resultFor Problem.RemovalNotFound
              Left _ -> Problem.resultFor Problem.DependencyUnavailable
      }
  where
    permitted :: InstrumentId -> IO (Problem.Result a) -> IO (Problem.Result a)
    permitted = permittedWith Problem.resultFor

    -- An unknown instrument and another owner's are the same 404; an agent
    -- acting for the owner is refused unless it is the operator.
    permittedWith :: (Problem.ProblemCode -> b) -> InstrumentId -> IO b -> IO b
    permittedWith refuse instrument action = do
      authority <- runStore runtime.config.store (runTransaction (loadAuthority instrument))
      case authority of
        Left _ -> pure (refuse Problem.DependencyUnavailable)
        Right Nothing -> pure (refuse Problem.InstrumentNotFound)
        Right (Just row)
          | authorizeOperator caller == Permit -> action
          | callerOwner caller /= row.owner -> pure (refuse Problem.InstrumentNotFound)
          | caller.kind /= Person -> pure (refuse Problem.DiscardRequiresPerson)
          | otherwise -> action

refusedDiscards :: Problem.ProblemCode -> Discard.VisitorDiscardApi (AsServerT Handler)
refusedDiscards reason =
  Discard.VisitorDiscardApi
    { previewDiscard = \_ _ -> pure (Problem.resultFor reason),
      discardWindow = \_ _ -> pure (Discard.DiscardOutcome (Problem.resultFor reason)),
      discardResponse = \_ _ -> pure (Problem.resultFor reason),
      discardStatus = \_ -> pure (Problem.resultFor reason)
    }

-- | The resource a receipt records for a window that held nothing.
noDiscardMarker :: Text
noDiscardMarker = "no-discard"

runDiscard :: InvitationRuntime -> Caller -> InstrumentId -> RequestKey -> DiscardTarget -> IO Discard.DiscardWindowResult
runDiscard runtime caller instrument key target =
  withReceipt runtime.config runtime.keys input rejected attempt render recover
  where
    input = ReceiptInput (BearerActor caller) key "discard-visitor-responses" (Just (instrumentIdText instrument)) (targetValues target)
    rejected = Discard.DiscardOutcome . Problem.resultFor
    limit = runtime.config.settings.limits.discardResponses

    attempt = do
      minted <- mintRemovalId
      command <- mintCommandId
      case (minted, command) of
        (Right job, Right commandId) -> do
          let claim resource = (== Claimed) <$> claimReceipt runtime.keys runtime.window input commandId (maybe noDiscardMarker removalIdText resource)
          begun <- runStore runtime.config.store (runTransaction (beginRemoval job (VisitorDiscard caller instrument target limit) claim))
          pure (either (const (Left RemovalUnavailable)) id begun)
        _ -> pure (Left RemovalUnavailable)

    render = \case
      Right Nothing -> pure Discard.DiscardNothing
      Right (Just job) -> started job
      Left failure -> pure (rejected (discardProblem failure))

    started job = do
      known <- runStore runtime.config.store (runTransaction (readRemoval job))
      pure $ case known of
        Right (Just report) | report.instrument == Just (instrumentIdText instrument) -> Discard.DiscardOutcome (Problem.Success (Discard.DiscardStarted (removalIdText job) report.streamCount))
        Right _ -> rejected Problem.RemovalNotFound
        Left _ -> rejected Problem.DependencyUnavailable

    recover receipt
      | receipt.resourceId == noDiscardMarker = pure Discard.DiscardNothing
      | otherwise = either (const (pure (rejected Problem.RemovalNotFound))) started (parseRemovalId receipt.resourceId)

targetValues :: DiscardTarget -> [Text]
targetValues = \case
  DiscardOne response -> ["one", responseIdText response]
  DiscardWindow from to expected -> ["window", stamp from, stamp to, Text.pack (show expected)]
  where
    stamp :: UTCTime -> Text
    stamp = Text.pack . iso8601Show

discardProblem :: RemovalFailure -> Problem.ProblemCode
discardProblem = \case
  RemovalForbidden -> Problem.InstrumentNotFound
  RemovalUnavailable -> Problem.DependencyUnavailable
  RemovalReceiptConflict -> Problem.RequestKeyConflict
  RemovalTargetMissing -> Problem.ResponseNotFound
  RemovalNotDiscardable -> Problem.ResponseNotDiscardable
  RemovalCountChanged -> Problem.DiscardCountChanged
  RemovalTooLarge -> Problem.DiscardTooLarge
  RemovalInvalidWindow -> Problem.InvalidRequest

renderDiscardStatus :: RemovalReport -> Discard.DiscardStatus
renderDiscardStatus report =
  Discard.DiscardStatus (removalIdText report.removalId) report.cause (removalState report) report.startedAt report.completedAt report.streamCount

removalState :: RemovalReport -> Text
removalState report
  | Just _ <- report.completedAt = "complete"
  | report.waitingOnLease = "waiting_on_lease"
  | otherwise = "pending"
