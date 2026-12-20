module Mondo.Workers.Registry (runWorkers) where

import Control.Concurrent (threadDelay)
import Control.Concurrent.Async (withAsync)
import Control.Monad (forever)
import Kiroku.Store.Transaction (runTransaction)
import Mondo.App.Config (AppConfig (..))
import Mondo.App.Settings (Settings (..))
import Mondo.Integration.Worker (withFactPublisher)
import Mondo.Invitation.Worker (withInvitationTimers)
import Mondo.Postgres.Runner (runStore)
import Mondo.Public.RateUsage (pruneRateUsage)
import Mondo.Receipt (expireReceipts)
import Mondo.Removal.Worker (withRemovalWorker)
import Mondo.Response.Intake (pruneIntakeCounts)
import Mondo.Workers.Subscription (runSubscription)
import System.IO (hPutStrLn, stderr)

runWorkers :: AppConfig -> IO () -> IO ()
runWorkers config waitForShutdown =
  withFactPublisher config $
    withRemovalWorker config $ \resumeRemoval ->
      withInvitationTimers config resumeRemoval $
        withAsync sweep (const (runSubscription config waitForShutdown))
  where
    sweep = forever $ do
      result <- runStore config.store (runTransaction expireReceipts)
      case result of
        Left _ -> hPutStrLn stderr "Mondo could not remove expired command receipts."
        Right () -> pure ()
      pruneIntake (10 :: Int)
      rateUsage <- runStore config.store (runTransaction pruneRateUsage)
      case rateUsage of
        Left _ -> hPutStrLn stderr "Mondo could not remove old public rate usage."
        Right _ -> pure ()
      threadDelay 60000000

    -- Old intake counts go in batches of a thousand, at most ten a sweep.
    pruneIntake remaining
      | remaining <= 0 = pure ()
      | otherwise = do
          pruned <- runStore config.store (runTransaction (pruneIntakeCounts config.settings.intakeCountDays))
          case pruned of
            Left _ -> hPutStrLn stderr "Mondo could not remove old public intake counts."
            Right removed
              | removed >= 1000 -> pruneIntake (remaining - 1)
              | otherwise -> pure ()
