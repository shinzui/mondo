module Mondo.Server.Boot (runServer, serve) where

import Control.Concurrent (forkIO, threadDelay)
import Control.Monad (forM_, void, when)
import Data.IORef (atomicModifyIORef', newIORef, readIORef, writeIORef)
import Data.Text qualified as Text
import Database.PostgreSQL.Migrate (MigrationPlan)
import Mondo.App.Config (AppConfig (..), withAppConfig)
import Mondo.Postgres.Pool (databaseReachable)
import Mondo.Server.App (mkRuntimeApp)
import Mondo.Server.Config (ServerSettings (..), loadServerSettings)
import Mondo.Server.Identity (loadTokenDirectory)
import Network.Wai (Application)
import Network.Wai.Handler.Warp qualified as Warp
import Servant.Health (ProbeCheck)
import Servant.Health.Check (boolCheck, newFailureTracker, safeCheck, sequenceChecks, withProbeTimeout)
import System.IO (BufferMode (LineBuffering), hSetBuffering, stderr, stdout)
import System.Posix.Signals (Handler (Catch), installHandler, sigINT, sigTERM)

runServer :: MigrationPlan -> IO ()
runServer plan = do
  hSetBuffering stdout LineBuffering
  hSetBuffering stderr LineBuffering
  settings <- loadServerSettings
  forM_ settings $ \server -> do
    tokens <- loadTokenDirectory (Text.unpack server.tokenFile) >>= either (fail . Text.unpack) pure
    withAppConfig plan server.app $ \config ->
      serve config server.port (mkRuntimeApp config tokens)

serve :: AppConfig -> Int -> (ProbeCheck -> ProbeCheck -> IO Application) -> IO ()
serve config port makeApp = do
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
        Warp.setPort port
          . Warp.setGracefulShutdownTimeout (Just 10)
          . Warp.setInstallShutdownHandler install
          . Warp.setBeforeMainLoop (writeIORef accepting True)
          $ Warp.defaultSettings
  application <- makeApp liveness readiness
  Warp.runSettings warp application
