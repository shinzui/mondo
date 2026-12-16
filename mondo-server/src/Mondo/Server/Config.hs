module Mondo.Server.Config (ServerSettings (..), loadServerSettings) where

import Data.Text (Text)
import Data.Text qualified as Text
import Mondo.App.Settings
import Settei

data ServerSettings = ServerSettings
  { app :: !Settings,
    port :: !Int,
    tokenFile :: !Text
  }

loadServerSettings :: IO (Maybe ServerSettings)
loadServerSettings = loadSettings "Run the Mondo HTTP server" config rules environment
  where
    config =
      ServerSettings
        <$> settingsConfig
        <*> withDefault
          (publicSetting (keyOf "http.port") "HTTP bind port" boundedIntegralDecoder)
          (constantDefault (RuleName "default-http-port") "Mondo HTTP port" 8080)
        <*> required (publicSetting (keyOf "auth.token-file") "Mounted standalone API token file" textDecoder)

    rules =
      settingsValidators (.app)
        <> [ check
               (InvariantRule "http-port")
               [keyOf "http.port"]
               "Use a TCP port from 1 to 65535."
               (\settings -> settings.port >= 1 && settings.port <= 65535),
             check
               (InvariantRule "token-file")
               [keyOf "auth.token-file"]
               "Provide a token file path."
               (not . Text.null . Text.strip . (.tokenFile))
           ]

    environment = environmentKeys <> [("MONDO_HTTP_PORT", "http.port"), ("MONDO_API_TOKEN_FILE", "auth.token-file")]
