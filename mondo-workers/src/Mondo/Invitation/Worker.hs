module Mondo.Invitation.Worker (withInvitationTimers, invitationCloseProcessor, invitationViewProcessor) where

import Control.Concurrent (threadDelay)
import Control.Concurrent.Async (link, withAsync)
import Control.Monad (forever, void)
import Data.Foldable (traverse_)
import Data.List (unsnoc)
import Data.Time (UTCTime, getCurrentTime)
import Effectful (Eff, IOE, liftIO, (:>))
import Keiro.Codec (Codec (..))
import Keiro.Projection (CatalogAsyncApplyOutcome (..))
import Keiro.Stream (categoryName)
import Keiro.Telemetry (recordSubscriptionOutcome, withSubscriptionProcessSpan)
import Keiro.Timer qualified as Timer
import Kiroku.Store.Subscription.Types (SubscriptionName (..), SubscriptionTarget (..))
import Kiroku.Store.Transaction (runTransaction)
import Kiroku.Store.Types (EventId (..), RecordedEvent (..))
import Mondo.App.Config (AppConfig (..))
import Mondo.Instrument.Command (mintCommandId)
import Mondo.Instrument.Event qualified as Instrument
import Mondo.Instrument.Identity (InstrumentId)
import Mondo.Invitation.Command
import Mondo.Invitation.Persistence
import Mondo.Invitation.Precondition
import Mondo.Invitation.ReadModel (deliverInvitationView, resolveInvitationViewDelivery)
import Mondo.Invitation.Timer
import Mondo.Postgres.Runner (runStore)
import Mondo.Removal (RemovalFailure, RemovalId, RemovalReport (..), readRemoval)
import Mondo.Removal.Timer (findRemovalTimer, findRetentionTimer, removalTimerPurpose, retentionTimerPurpose)
import Mondo.Response.Retention (applyResponseRetention)
import Shibuya.Adapter.Kiroku (KirokuAdapterConfig (..), defaultKirokuAdapterConfig, kirokuAdapter, kirokuProcessor)
import Shibuya.App (QueueProcessor)
import Shibuya.Core.Ack (AckDecision (..), HaltReason (..))
import Shibuya.Core.Ingested (Message (..))
import Shibuya.Core.Types (Envelope (..))
import Shibuya.Telemetry.Correlation (TraceCorrelation (..))
import System.IO (hPutStrLn, stderr)

withInvitationTimers :: AppConfig -> (RemovalId -> IO (Either RemovalFailure Bool)) -> IO a -> IO a
withInvitationTimers config resumeRemoval action = withAsync poll (\worker -> link worker >> action)
  where
    options =
      Timer.defaultTimerWorkerOptions
        { Timer.maxAttempts = Just 12,
          Timer.requeueStuckAfter = Just 15,
          Timer.tracer = Just config.tracer
        }
    poll = forever $ do
      now <- getCurrentTime
      result <-
        runStore config.store $
          Timer.runTimerWorkerWith (Just config.metrics) options now (liftIO . fireDeadline config resumeRemoval)
      case result of
        Right (Just _) -> pure ()
        Right Nothing -> threadDelay 250000
        Left _ -> do
          hPutStrLn stderr "Mondo could not claim timers."
          threadDelay 1000000

fireDeadline :: AppConfig -> (RemovalId -> IO (Either RemovalFailure Bool)) -> Timer.TimerRow -> IO (Maybe EventId)
fireDeadline config resumeRemoval timer
  | timer.processManagerName == retentionTimerPurpose = do
      target <- runStore config.store (runTransaction (findRetentionTimer timer.timerId))
      case target of
        Left _ -> fail "Mondo could not read a response retention target."
        Right Nothing -> finish False
        Right (Just (response, stage, deadline)) ->
          applyResponseRetention config response (Just (stage, deadline)) >>= \case
            Right accepted -> finish accepted
            Left _ -> fail "Mondo could not start a due response removal."
  | timer.processManagerName == removalTimerPurpose = do
      target <- runStore config.store (runTransaction (findRemovalTimer timer.timerId))
      case target of
        Left _ -> fail "Mondo could not read a pending removal timer."
        Right Nothing -> finish False
        Right (Just job) ->
          resumeRemoval job >>= \case
            Right True -> finish True
            Right False -> do
              status <- runStore config.store (runTransaction (readRemoval job))
              case status of
                Right (Just report) | Just _ <- report.completedAt -> finish True
                _ -> fail "The Mondo removal is still pending."
            Left _ -> fail "Mondo could not resume removal."
  | timer.processManagerName /= timerPurpose = pure Nothing
  | otherwise = do
      target <- runStore config.store (runTransaction (findTimerTarget timer.timerId))
      case target of
        Left _ -> fail "Mondo could not read an invitation timer target."
        Right Nothing -> finish False
        Right (Just (invitation, expected)) -> do
          due <- runStore config.store (runTransaction databaseNow)
          case due of
            Right now
              | now >= expected ->
                  expireInvitation config invitation (Just expected) now >>= \case
                    Just True -> finish True
                    Just False -> finish False
                    Nothing -> fail "Mondo could not expire an invitation."
              | otherwise -> pure Nothing
            Left _ -> fail "Mondo could not check the invitation deadline."
  where
    finish fired = do
      let identity@(Timer.TimerId opaque) = timer.timerId
      retired <- runStore config.store $ runTransaction $ do
        removeTimerTarget identity
        if fired then pure () else void (Timer.cancelTimerTx identity)
      case retired of
        Left _ -> fail "Mondo could not retire an invitation timer."
        -- Keiro records a completion UUID. Use the opaque timer identity
        -- so a retained fired timer cannot point to an Invitation event.
        Right () -> pure (if fired then Just (EventId opaque) else Nothing)

invitationCloseProcessor :: (IOE :> es) => AppConfig -> Eff es (QueueProcessor es)
invitationCloseProcessor config = do
  let name = "mondo-expire-invitations-on-close"
      subscription = defaultKirokuAdapterConfig (SubscriptionName name) (Category (categoryName Instrument.instrumentCategory))
  adapter <- kirokuAdapter config.store subscription
  pure $ kirokuProcessor adapter $ \ingested -> liftIO $
    withSubscriptionProcessSpan (Just config.tracer) LinkOnly name ingested.envelope $ \spanContext -> do
      let event = ingested.envelope.payload
      verdict <- case Instrument.instrumentEventCodec.decode event.eventType event.payload of
        Right closed@Instrument.InstrumentClosed {} -> drainClosed config (fst (Instrument.instrumentEventIdentity closed))
        Right _ -> pure AckOk
        Left _ -> pure (AckHalt (HaltFatal "Invalid stored Instrument event."))
      recordSubscriptionOutcome spanContext verdict
      pure verdict

invitationViewProcessor :: (IOE :> es) => AppConfig -> Eff es (QueueProcessor es)
invitationViewProcessor config = do
  (identity, projection, name, subscription, category, checkpoint) <-
    either (liftIO . fail . show) pure resolveInvitationViewDelivery
  let settings = (defaultKirokuAdapterConfig subscription (Category category)) {missingCheckpointPolicy = checkpoint}
      apply event =
        runStore config.store (deliverInvitationView config identity projection event) >>= \case
          Right CatalogAsyncApplied -> pure AckOk
          Right CatalogAsyncDuplicate -> pure AckOk
          Right CatalogAsyncFenced {} -> threadDelay 250000 >> apply event
          Left _ -> threadDelay 1000000 >> apply event
          _ -> pure (AckHalt (HaltFatal "Invitation view is unavailable."))
  adapter <- kirokuAdapter config.store settings
  pure $ kirokuProcessor adapter $ \ingested -> liftIO $
    withSubscriptionProcessSpan (Just config.tracer) LinkOnly name ingested.envelope $ \spanContext -> do
      verdict <- apply ingested.envelope.payload
      recordSubscriptionOutcome spanContext verdict
      pure verdict

drainClosed :: AppConfig -> InstrumentId -> IO AckDecision
drainClosed config instrument = scan Nothing
  where
    scan after = do
      batch <- runStore config.store (runTransaction (outstandingAfter instrument after))
      case batch of
        Right [] -> pure AckOk
        Right candidates -> do
          traverse_ expire candidates
          scan (snd <$> unsnoc candidates)
        Left _ -> threadDelay 1000000 >> scan after

    expire invitation = do
      now <- getCurrentTime
      outcome <- expireInvitation config invitation Nothing now
      case outcome of
        Just _ -> pure ()
        Nothing -> threadDelay 1000000 >> expire invitation

expireInvitation :: AppConfig -> InvitationId -> Maybe UTCTime -> UTCTime -> IO (Maybe Bool)
expireInvitation config invitation expected now = do
  command <- mintCommandId
  case command of
    Left _ -> pure Nothing
    Right cmd -> do
      let expire = case expected of
            Just scheduled -> ExpireInvitation (ExpireInvitationData invitation scheduled cmd now)
            Nothing -> ExpireInvitationOnClose (ExpireInvitationOnCloseData invitation cmd now)
          guard = lockInvitation invitation >>= maybe (pure (Left AdmissionNotFound)) (checkExpiration expected)
      result <- runInvitationCommand config expire guard
      pure $ case result of
        InvitationAccepted -> Just True
        InvitationNoChange _ -> Just False
        InvitationRefused InvitationNotFound -> Just False
        InvitationGuardRefused _ -> Just False
        _ -> Nothing
