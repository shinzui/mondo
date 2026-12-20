-- | Start the public process: verify the database without writing the
-- projection catalog, then listen with tight connection bounds.
module Mondo.Public.Boot (runPublic, withRateExchange) where

import Control.Concurrent.Async (withAsync)
import Control.Monad (forM_)
import Data.String (fromString)
import Data.Text qualified as Text
import Database.PostgreSQL.Migrate (MigrationPlan)
import Mondo.App.Config (AppConfig (..), withVerifiedAppConfig)
import Mondo.Http.Listener (serveWith)
import Mondo.Public.App (mkPublicApp)
import Mondo.Public.Config (PublicSettings (..), loadPublicSettings)
import Mondo.Public.Counters (newCounters, runFlusher)
import Mondo.Public.RateExchange (ExchangeBackend (..), ExchangeSettings (..))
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
          (fail "The PostgreSQL rate exchange is not available yet.")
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
