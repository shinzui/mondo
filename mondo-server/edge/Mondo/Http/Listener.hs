-- | The probe-aware listener both HTTP processes run: readiness turns true
-- when the socket accepts, and a termination signal drains it first.
module Mondo.Http.Listener (serve, serveWith) where

import Control.Concurrent (forkIO, threadDelay)
import Control.Monad (void, when)
import Data.IORef (atomicModifyIORef', newIORef, readIORef, writeIORef)
import Mondo.App.Config (AppConfig (..))
import Mondo.Postgres.Pool (databaseReachable)
import Network.Wai (Application)
import Network.Wai.Handler.Warp qualified as Warp
import Servant.Health (ProbeCheck)
import Servant.Health.Check (boolCheck, newFailureTracker, safeCheck, sequenceChecks, withProbeTimeout)
import System.Posix.Signals (Handler (Catch), installHandler, sigINT, sigTERM)

serve :: AppConfig -> Int -> (ProbeCheck -> ProbeCheck -> IO Application) -> IO ()
serve = serveWith id

-- | Serve with further listener settings, applied after the shared ones.
serveWith :: (Warp.Settings -> Warp.Settings) -> AppConfig -> Int -> (ProbeCheck -> ProbeCheck -> IO Application) -> IO ()
serveWith adjust config port makeApp = do
  accepting <- newIORef False
  stopping <- newIORef False
  trackLive <- newFailureTracker
  trackReady <- newFailureTracker
  let liveness = trackLive (safeCheck "process" (boolCheck "all" (pure True)))
      readiness =
        trackReady . sequenceChecks $
          [ safeCheck "accepting" (boolCheck "accepting" (readIORef accepting)),
            withProbeTimeout 1000000 "postgres" $
              safeCheck "postgres" (boolCheck "postgres" (databaseReachable config.store))
          ]
      install closeListener = do
        let drain = do
              shouldClose <- atomicModifyIORef' stopping (\alreadyStopping -> (True, not alreadyStopping))
              when shouldClose $ do
                writeIORef accepting False
                void (forkIO (threadDelay 500000 >> closeListener))
        void (installHandler sigTERM (Catch drain) Nothing)
        void (installHandler sigINT (Catch drain) Nothing)
      warp =
        adjust
          . Warp.setPort port
          . Warp.setGracefulShutdownTimeout (Just 10)
          . Warp.setInstallShutdownHandler install
          . Warp.setBeforeMainLoop (writeIORef accepting True)
          $ Warp.defaultSettings
  application <- makeApp liveness readiness
  Warp.runSettings warp application
