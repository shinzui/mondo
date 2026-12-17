-- | The settings of the public process: the shared settings, read the same
-- way the server reads them, and its own listener and intake bounds.
module Mondo.Public.Config (PublicSettings (..), loadPublicSettings, publicSettingsConfig) where

import Data.Maybe (isJust)
import Mondo.App.Settings
import Settei

data PublicSettings = PublicSettings
  { app :: !Settings,
    port :: !Int,
    -- | Bytes the process buffers of one request body.
    requestBytes :: !Int,
    -- | Answer entries one submission may carry.
    fields :: !Int
  }

loadPublicSettings :: IO (Maybe PublicSettings)
loadPublicSettings = loadSettings "Run the Mondo public form endpoint" publicSettingsConfig rules environment
  where
    rules =
      settingsValidators (.app)
        <> [ check
               (InvariantRule "public-port")
               [keyOf "public.port"]
               "Use a TCP port from 1 to 65535."
               (\settings -> settings.port >= 1 && settings.port <= 65535),
             check
               (InvariantRule "public-request-bytes")
               [keyOf "public.request-bytes"]
               "Allow from 1024 to 1048576 bytes in a public request body."
               (\settings -> settings.requestBytes >= 1024 && settings.requestBytes <= 1048576),
             check
               (InvariantRule "public-fields")
               [keyOf "public.fields"]
               "Allow from 1 to 1000 answer entries in a public submission."
               (\settings -> settings.fields >= 1 && settings.fields <= 1000),
             check
               (InvariantRule "public-visitor-lookup-key")
               [keyOf "receipts.visitor-lookup-key"]
               "The public endpoint accepts visitor submissions and needs the visitor lookup key."
               (isJust . (.visitorLookupKey) . (.app))
           ]
    environment =
      environmentKeys
        <> [ ("MONDO_PUBLIC_HTTP_PORT", "public.port"),
             ("MONDO_PUBLIC_REQUEST_BYTES", "public.request-bytes"),
             ("MONDO_PUBLIC_FIELD_LIMIT", "public.fields")
           ]

publicSettingsConfig :: Config PublicSettings
publicSettingsConfig =
  PublicSettings
    <$> settingsConfig
    <*> setting "public.port" "Public HTTP bind port" 8081
    <*> setting "public.request-bytes" "Bytes in a public request body" 65536
    <*> setting "public.fields" "Answer entries in a public submission" 200
  where
    setting name description value =
      withDefault
        (publicSetting (keyOf name) description boundedIntegralDecoder)
        (constantDefault (RuleName ("default-" <> name)) description value)
