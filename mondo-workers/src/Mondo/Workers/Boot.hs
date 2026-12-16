module Mondo.Workers.Boot (runWorker) where

import Control.Concurrent.MVar (newEmptyMVar, takeMVar, tryPutMVar)
import Control.Exception (bracket)
import Control.Monad (forM_, void)
import Database.PostgreSQL.Migrate (MigrationPlan)
import Mondo.App.Config (withAppConfig)
import Mondo.Workers.Config (loadWorkerSettings)
import Mondo.Workers.Registry (runWorkers)
import System.IO (BufferMode (LineBuffering), hSetBuffering, stdout)
import System.Posix.Signals (Handler (Catch), installHandler, sigINT, sigTERM)

runWorker :: MigrationPlan -> IO ()
runWorker plan = do
  hSetBuffering stdout LineBuffering
  settings <- loadWorkerSettings
  forM_ settings $ \worker ->
    withAppConfig plan worker $ \config -> runWorkers config waitForShutdown

waitForShutdown :: IO ()
waitForShutdown = do
  stopped <- newEmptyMVar
  let stop = Catch (void (tryPutMVar stopped ()))
      acquire = (,) <$> installHandler sigTERM stop Nothing <*> installHandler sigINT stop Nothing
      release (oldTerm, oldInt) = do
        void (installHandler sigTERM oldTerm Nothing)
        void (installHandler sigINT oldInt Nothing)
  bracket acquire release (const (takeMVar stopped))
