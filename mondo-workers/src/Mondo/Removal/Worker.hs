module Mondo.Removal.Worker (withRemovalWorker) where

import Control.Concurrent (threadDelay)
import Control.Concurrent.Async (link, withAsync)
import Control.Monad (forM_, forever)
import Data.Text qualified as Text
import Kiroku.Store.Transaction (runTransaction, storeIdentityTx)
import Mondo.App.Config (AppConfig (..))
import Mondo.App.Settings (Settings (..))
import Mondo.Postgres.Runner (runStore, withStore)
import Mondo.Removal (RemovalFailure, RemovalId, finishRemoval, pendingRemovals)
import Mondo.Response.Retention (applyResponseRetention, dueResponses)
import System.Environment (lookupEnv)
import System.IO (hPutStrLn, stderr)

withRemovalWorker :: AppConfig -> ((RemovalId -> IO (Either RemovalFailure Bool)) -> IO a) -> IO a
withRemovalWorker config action = do
  configured <- lookupEnv "MONDO_REMOVAL_DATABASE_URL"
  case configured of
    Nothing -> do
      -- Without the destructive connection no removal or retention sweep runs.
      hPutStrLn stderr "Mondo removal worker is disabled: MONDO_REMOVAL_DATABASE_URL is not set."
      action (const (pure (Right False)))
    Just connection -> withStore (Text.pack connection) config.settings.schema 2 config.metrics $ \destructive -> do
      operational <- runStore config.store (runTransaction storeIdentityTx)
      erasure <- runStore destructive (runTransaction storeIdentityTx)
      case (operational, erasure) of
        (Right application, Right deletion) | application == deletion -> pure ()
        _ -> fail "The removal connection must use the same Kiroku store as the Mondo worker."
      let resume = finishRemoval config destructive
          sweep = forever $ do
            due <- runStore config.store (runTransaction dueResponses)
            case due of
              Left _ -> hPutStrLn stderr "Mondo could not scan due response retention."
              Right responses -> forM_ responses $ \response -> do
                result <- applyResponseRetention config response Nothing
                case result of
                  Left _ -> hPutStrLn stderr "Mondo could not start a due response removal."
                  Right _ -> pure ()
            pending <- runStore config.store (runTransaction pendingRemovals)
            case pending of
              Left _ -> hPutStrLn stderr "Mondo could not read the pending removal worklist."
              Right jobs -> forM_ jobs $ \job -> do
                result <- resume job
                case result of
                  Left _ -> hPutStrLn stderr "Mondo could not advance a pending removal."
                  Right _ -> pure ()
            threadDelay 500000
      withAsync sweep $ \worker -> link worker >> action resume
