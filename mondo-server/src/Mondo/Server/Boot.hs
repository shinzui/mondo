module Mondo.Server.Boot (runServer, serve) where

import Mondo.Http.Listener (serve)

import Control.Monad (forM_)
import Data.Text qualified as Text
import Database.PostgreSQL.Migrate (MigrationPlan)
import Mondo.App.Config (withAppConfig)
import Mondo.Server.App (mkRuntimeApp)
import Mondo.Server.Config (ServerSettings (..), loadServerSettings)
import Mondo.Server.Identity (loadTokenDirectory)
import System.IO (BufferMode (LineBuffering), hSetBuffering, stderr, stdout)

runServer :: MigrationPlan -> IO ()
runServer plan = do
  hSetBuffering stdout LineBuffering
  hSetBuffering stderr LineBuffering
  settings <- loadServerSettings
  forM_ settings $ \server -> do
    tokens <- loadTokenDirectory (Text.unpack server.tokenFile) >>= either (fail . Text.unpack) pure
    withAppConfig plan server.app $ \config ->
      serve config server.port (mkRuntimeApp config tokens)
