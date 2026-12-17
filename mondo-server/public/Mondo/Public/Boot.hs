-- | Start the public process: verify the database without writing the
-- projection catalog, then listen with tight connection bounds.
module Mondo.Public.Boot (runPublic) where

import Control.Monad (forM_)
import Database.PostgreSQL.Migrate (MigrationPlan)
import Mondo.App.Config (withVerifiedAppConfig)
import Mondo.Http.Listener (serveWith)
import Mondo.Public.App (mkPublicApp)
import Mondo.Public.Config (PublicSettings (..), loadPublicSettings)
import Network.Wai.Handler.Warp qualified as Warp
import System.IO (BufferMode (LineBuffering), hSetBuffering, stderr, stdout)

runPublic :: MigrationPlan -> IO ()
runPublic plan = do
  hSetBuffering stdout LineBuffering
  hSetBuffering stderr LineBuffering
  loaded <- loadPublicSettings
  forM_ loaded $ \settings ->
    withVerifiedAppConfig plan settings.app $ \config ->
      serveWith listener config settings.port (mkPublicApp config settings)
  where
    -- An idle connection is closed after 15 seconds, the request line and
    -- headers together may not exceed 8 KiB, and no Server header names
    -- the software.
    listener =
      Warp.setTimeout 15
        . Warp.setMaxTotalHeaderLength 8192
        . Warp.setServerName ""
