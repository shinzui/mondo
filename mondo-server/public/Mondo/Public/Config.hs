-- | The settings of the public process: the shared settings, read the same
-- way the server reads them, and its own listener and intake bounds.
module Mondo.Public.Config (PublicSettings (..), loadPublicSettings, publicSettingsConfig) where

import Data.Maybe (isJust)
import Mondo.App.Settings
import Mondo.Public.ClientKey (TrustedProxies, noTrustedProxies, parseTrustedProxies)
import Mondo.Public.RateLimit (RateSettings (..))
import Settei

data PublicSettings = PublicSettings
  { app :: !Settings,
    port :: !Int,
    -- | Bytes the process buffers of one request body.
    requestBytes :: !Int,
    -- | Answer entries one submission may carry.
    fields :: !Int,
    -- | Proxies whose @X-Forwarded-For@ names the client.
    trustedProxies :: !TrustedProxies,
    rate :: !RateSettings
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
               (InvariantRule "public-rates")
               (map keyOf ["public.rate.client-submissions-per-minute", "public.rate.client-reads-per-minute", "public.rate.global-submissions-per-second", "public.rate.tracked-clients"])
               "Use positive rates, and track from 1000 to 10000000 clients."
               ( \settings ->
                   all (> 0) [settings.rate.clientSubmissionsPerMinute, settings.rate.clientReadsPerMinute, settings.rate.globalSubmissionsPerSecond]
                     && settings.rate.trackedClients >= 1000
                     && settings.rate.trackedClients <= 10000000
               ),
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
             ("MONDO_PUBLIC_FIELD_LIMIT", "public.fields"),
             ("MONDO_PUBLIC_TRUSTED_PROXIES", "public.trusted-proxies"),
             ("MONDO_PUBLIC_RATE_CLIENT_SUBMISSIONS_PER_MINUTE", "public.rate.client-submissions-per-minute"),
             ("MONDO_PUBLIC_RATE_CLIENT_READS_PER_MINUTE", "public.rate.client-reads-per-minute"),
             ("MONDO_PUBLIC_RATE_GLOBAL_SUBMISSIONS_PER_SECOND", "public.rate.global-submissions-per-second"),
             ("MONDO_PUBLIC_RATE_TRACKED_CLIENTS", "public.rate.tracked-clients")
           ]

publicSettingsConfig :: Config PublicSettings
publicSettingsConfig =
  PublicSettings
    <$> settingsConfig
    <*> setting "public.port" "Public HTTP bind port" 8081
    <*> setting "public.request-bytes" "Bytes in a public request body" 65536
    <*> setting "public.fields" "Answer entries in a public submission" 200
    <*> withDefault
      (publicSetting (keyOf "public.trusted-proxies") "Comma-separated proxy networks whose X-Forwarded-For is believed" (parsedDecoder "IP networks" parseTrustedProxies))
      (constantDefault (RuleName "default-public.trusted-proxies") "No trusted proxy" noTrustedProxies)
    <*> ( RateSettings
            <$> setting "public.rate.client-submissions-per-minute" "Submissions one client may send in a minute" 6
            <*> setting "public.rate.client-reads-per-minute" "Form reads one client may send in a minute" 60
            <*> setting "public.rate.global-submissions-per-second" "Submissions the process accepts in a second" 20
            <*> setting "public.rate.tracked-clients" "Clients the limiter tracks before they share an overflow bucket" 100000
        )
  where
    setting name description value =
      withDefault
        (publicSetting (keyOf name) description boundedIntegralDecoder)
        (constantDefault (RuleName ("default-" <> name)) description value)
