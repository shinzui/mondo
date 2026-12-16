module Mondo.Workers.Subscription (runSubscription) where

import Control.Concurrent.Async (race)
import Control.Exception (finally)
import Effectful (Limit (Unlimited), Persistence (Persistent), UnliftStrategy (ConcUnlift), liftIO, runEff, withEffToIO)
import Mondo.App.Config (AppConfig (..))
import Mondo.Instrument.Worker (instrumentProcessor)
import Mondo.Invitation.Worker (invitationCloseProcessor, invitationViewProcessor)
import Mondo.Response.Worker (responseExpiryProcessor, responseViewProcessor)
import Shibuya.App (ProcessorId (..), defaultAppConfig, runApp, stopApp, waitApp)
import Shibuya.Telemetry.Effect (runTracing)

runSubscription :: AppConfig -> IO () -> IO ()
runSubscription config waitForStop = runEff . runTracing config.tracer $ do
  processor <- instrumentProcessor config
  closeProcessor <- invitationCloseProcessor config
  viewProcessor <- invitationViewProcessor config
  responseExpiry <- responseExpiryProcessor config
  responseView <- responseViewProcessor config
  handle <-
    runApp
      defaultAppConfig
      [ (ProcessorId "instrument-projection", processor),
        (ProcessorId "invitation-close", closeProcessor),
        (ProcessorId "invitation-view", viewProcessor),
        (ProcessorId "response-expiry", responseExpiry),
        (ProcessorId "response-view", responseView)
      ]
      >>= either (liftIO . fail . show) pure
  withEffToIO (ConcUnlift Persistent Unlimited) $ \unlift -> do
    stopped <- race waitForStop (unlift (waitApp handle)) `finally` unlift (stopApp handle)
    case stopped of
      Left () -> pure ()
      Right () -> fail "A Mondo subscription stopped."
