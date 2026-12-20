-- | Start the public process: verify the database without writing the
-- projection catalog, then listen with tight connection bounds.
module Mondo.Public.Boot (runPublic, withRateExchange) where

import Control.Concurrent.Async (withAsync)
import Control.Monad (forM_)
import Data.String (fromString)
import Data.Text qualified as Text
import Data.Time (getCurrentTime)
import Database.PostgreSQL.Migrate (MigrationPlan)
import Effectful (runEff)
import Mondo.App.Config (AppConfig (..), withVerifiedAppConfig)
import Mondo.Http.Listener (serveWith)
import Mondo.Public.App (mkPublicApp, mkPublicAppWith)
import Mondo.Public.Automation (AutomationSettings (..))
import Mondo.Public.Config (PublicSettings (..), loadPublicSettings)
import Mondo.Public.Counters (newCounters, newRateExchangeRecorder, runFlusher)
import Mondo.Public.FormToken (TokenKeys (..))
import Mondo.Public.RateExchange (ExchangeBackend (..), ExchangeSettings (..), newExchanger, newReplicaId, runExchanger)
import Mondo.Public.RateExchange.Postgres (runRateExchangePostgres)
import Mondo.Public.RateLimit (monotonicSeconds, newSharingLimiter)
import Network.Wai.Handler.Warp qualified as Warp
import System.IO (BufferMode (LineBuffering), hSetBuffering, stderr, stdout)

runPublic :: MigrationPlan -> IO ()
runPublic plan = do
  hSetBuffering stdout LineBuffering
  hSetBuffering stderr LineBuffering
  loaded <- loadPublicSettings
  forM_ loaded $ \settings ->
    withVerifiedAppConfig plan settings.app $ \config -> do
      counters <- newCounters config.meter
      let serve = serveWith (listener . maybe id (Warp.setHost . fromString . Text.unpack) settings.host) config settings.port
      withAsync (runFlusher config counters) $ \_ ->
        withRateExchange
          settings.exchange.backend
          (serve (mkPublicApp counters config settings))
          ( do
              limiter <- newSharingLimiter settings.rate monotonicSeconds getCurrentTime settings.automation.keys.current
              replica <- newReplicaId
              record <- newRateExchangeRecorder config.meter
              exchanger <- newExchanger limiter settings.exchange monotonicSeconds record
              withAsync (runEff (runRateExchangePostgres config replica (runExchanger exchanger))) $ \_ ->
                serve (mkPublicAppWith limiter counters config settings)
          )
  where
    -- An idle connection is closed after 15 seconds, the request line and
    -- headers together may not exceed 8 KiB, and no Server header names
    -- the software.
    listener =
      Warp.setTimeout 15
        . Warp.setMaxTotalHeaderLength 8192
        . Warp.setServerName ""

-- | Only the selected mode is started. Local mode owns no exchange thread.
withRateExchange :: ExchangeBackend -> IO a -> IO a -> IO a
withRateExchange ExchangeNone local _ = local
withRateExchange ExchangePostgres _ shared = shared
