module Mondo.Integration.Worker (withFactPublisher) where

import Control.Concurrent (threadDelay)
import Control.Concurrent.Async (link, withAsync)
import Control.Monad (forM, forever, when)
import Effectful (liftIO)
import Keiro.Outbox (PublishOutcome (..), outboxMaintenancePass, publishClaimedOutbox)
import Keiro.Outbox.Types qualified as Outbox
import Kiroku.Store.Transaction (runTransaction)
import Mondo.App.Config (AppConfig (..))
import Mondo.App.Settings (Settings (..), revealSecret)
import Mondo.Integration.Producer (DeliveryAttempt (..), claimDelivery, finishDelivery, removeFinishedDeliveries)
import Mondo.Integration.Webhook (openWebhook, publishWebhook)
import Mondo.Postgres.Runner (runStore)
import System.IO (hPutStrLn, stderr)
import System.Timeout (timeout)

withFactPublisher :: AppConfig -> IO a -> IO a
withFactPublisher config action =
  case (config.settings.webhookUrl, config.settings.webhookSigningKey) of
    (Nothing, _) -> do
      hPutStrLn stderr "Mondo webhook delivery is disabled."
      action
    (Just _, Nothing) -> fail "Mondo webhook signing key is missing."
    (Just url, Just key) -> do
      webhook <- openWebhook url (revealSecret key) config.settings.webhookWaitMillis
      let publish rows = forM rows $ \row -> do
            outcome <- liftIO $ do
              delivery <- runStore config.store (runTransaction (claimDelivery row.outboxId config.settings.webhookWaitMillis))
              case delivery of
                Right Nothing -> publishWebhook webhook Nothing
                Right (Just attempt) -> do
                  published <- timeout (attempt.millis * 1000) (publishWebhook webhook (Just (attempt.identifier, attempt.body)))
                  let outcome = maybe (PublishFailed "Mondo webhook timed out.") id published
                  completed <- runStore config.store (runTransaction (finishDelivery row.outboxId attempt outcome))
                  pure (either (const (PublishFailed "Mondo fact storage is unavailable.")) (const outcome) completed)
                Left _ -> pure (PublishFailed "Mondo fact storage is unavailable.")
            pure (row.outboxId, outcome)
          options = Outbox.defaultPublishOptions {Outbox.batchSize = 1, Outbox.tracer = Just config.tracer}
          maintenance = forever $ do
            result <- runStore config.store $ do
              summary <- outboxMaintenancePass Outbox.defaultMaintenanceOptions (Just config.metrics)
              runTransaction removeFinishedDeliveries
              pure summary
            case result of
              Left _ -> hPutStrLn stderr "Mondo could not maintain the fact outbox."
              Right summary -> when (summary.deadLettered > 0) (hPutStrLn stderr "A Mondo fact exceeded its delivery attempts.")
            threadDelay 10000000
          drain = forever $ do
            result <- runStore config.store (publishClaimedOutbox publish options (Just config.metrics))
            case result of
              Left _ -> do
                hPutStrLn stderr "Mondo could not read the fact outbox."
                threadDelay 1000000
              Right summary -> do
                when (summary.dead > 0) (hPutStrLn stderr "A Mondo fact exceeded its delivery attempts.")
                when (summary.claimed == 0) (threadDelay 250000)
      withAsync maintenance $ \maintainer ->
        withAsync drain $ \publisher -> do
          link maintainer
          link publisher
          action
