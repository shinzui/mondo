module Mondo.Workers.Registry (runWorkers) where

import Control.Concurrent (threadDelay)
import Control.Concurrent.Async (withAsync)
import Control.Monad (forever)
import Kiroku.Store.Transaction (runTransaction)
import Mondo.App.Config (AppConfig (..))
import Mondo.Integration.Worker (withFactPublisher)
import Mondo.Invitation.Worker (withInvitationTimers)
import Mondo.Postgres.Runner (runStore)
import Mondo.Receipt (expireReceipts)
import Mondo.Removal.Worker (withRemovalWorker)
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
      threadDelay 60000000
