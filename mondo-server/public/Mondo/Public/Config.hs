-- | The settings of the public process: the shared settings, read the same
-- way the server reads them, and its own listener and intake bounds.
module Mondo.Public.Config (PublicSettings (..), loadPublicSettings, publicSettingsConfig) where

import Data.ByteString qualified as Bytes
import Data.Maybe (isJust)
import Data.Text (Text)
import Data.Text qualified as Text
import Data.Text.Encoding qualified as Text
import Mondo.App.Settings
import Mondo.Instrument.Locale (Locale (..), localeTag, parseLocale, supportedLocales)
import Mondo.Instrument.PublicAccess (parseOrigin)
import Mondo.Instrument.PublicAccess qualified as PublicAccess
import Mondo.Public.Automation (AutomationSettings (..))
import Mondo.Public.ClientKey (TrustedProxies, noTrustedProxies, parseTrustedProxies)
import Mondo.Public.FormToken (TokenKeys (..))
import Mondo.Public.RateExchange (ExchangeBackend (..), ExchangeSettings (..))
import Mondo.Public.RateLimit (RateSettings (..))
import Settei

data PublicSettings = PublicSettings
  { app :: !Settings,
    port :: !Int,
    -- | The interface to listen on, such as the proxy's network. Every
    -- interface when unset.
    host :: !(Maybe Text),
    -- | Bytes the process buffers of one request body.
    requestBytes :: !Int,
    -- | Answer entries one submission may carry.
    fields :: !Int,
    -- | Proxies whose @X-Forwarded-For@ names the client.
    trustedProxies :: !TrustedProxies,
    rate :: !RateSettings,
    exchange :: !ExchangeSettings,
    automation :: !AutomationSettings,
    -- | The origin visitors' browsers see this process at. A post of the
    -- served form names it in @Origin@.
    baseOrigin :: !PublicAccess.Origin,
    locale :: !Locale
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
               (InvariantRule "public-rate-exchange-seconds")
               [keyOf "public.rate.exchange-seconds"]
               "Exchange usage every 1 to 30 seconds."
               (\settings -> settings.exchange.seconds >= 1 && settings.exchange.seconds <= 30),
             check
               (InvariantRule "public-rate-exchange-entries")
               [keyOf "public.rate.exchange-entries"]
               "Publish 100 to 100000 rate entries per round."
               (\settings -> settings.exchange.entries >= 100 && settings.exchange.entries <= 100000),
             check
               (InvariantRule "public-form-token-keys")
               (map keyOf ["public.form-token-key", "public.previous-form-token-keys"])
               "Use form token keys of at least 32 bytes."
               (\settings -> all ((>= 32) . Bytes.length) (settings.automation.keys.current : settings.automation.keys.previous)),
             check
               (InvariantRule "public-form-token-age")
               (map keyOf ["public.form-token-minimum-seconds", "public.form-token-maximum-seconds", "receipts.hours"])
               "Keep the minimum fill time from 0 below the maximum token age, and the maximum age below the receipt window, so that a token cannot outlive its receipt."
               ( \settings ->
                   settings.automation.minimumSeconds >= 0
                     && settings.automation.minimumSeconds < settings.automation.maximumSeconds
                     && settings.automation.maximumSeconds < settings.app.receiptHours * 3600
               ),
             check
               (InvariantRule "public-proof-of-work-bits")
               [keyOf "public.proof-of-work-bits"]
               "Ask for 8 to 24 bits of proof of work."
               (\settings -> settings.automation.workBits >= 8 && settings.automation.workBits <= 24),
             check
               (InvariantRule "public-visitor-lookup-key")
               [keyOf "receipts.visitor-lookup-key"]
               "The public endpoint accepts visitor submissions and needs the visitor lookup key."
               (isJust . (.visitorLookupKey) . (.app))
           ]
    environment =
      environmentKeys
        <> [ ("MONDO_PUBLIC_HTTP_PORT", "public.port"),
             ("MONDO_PUBLIC_HTTP_HOST", "public.host"),
             ("MONDO_PUBLIC_REQUEST_BYTES", "public.request-bytes"),
             ("MONDO_PUBLIC_FIELD_LIMIT", "public.fields"),
             ("MONDO_PUBLIC_TRUSTED_PROXIES", "public.trusted-proxies"),
             ("MONDO_PUBLIC_RATE_CLIENT_SUBMISSIONS_PER_MINUTE", "public.rate.client-submissions-per-minute"),
             ("MONDO_PUBLIC_RATE_CLIENT_READS_PER_MINUTE", "public.rate.client-reads-per-minute"),
             ("MONDO_PUBLIC_RATE_GLOBAL_SUBMISSIONS_PER_SECOND", "public.rate.global-submissions-per-second"),
             ("MONDO_PUBLIC_RATE_TRACKED_CLIENTS", "public.rate.tracked-clients"),
             ("MONDO_PUBLIC_RATE_EXCHANGE", "public.rate.exchange"),
             ("MONDO_PUBLIC_RATE_EXCHANGE_SECONDS", "public.rate.exchange-seconds"),
             ("MONDO_PUBLIC_RATE_EXCHANGE_ENTRIES", "public.rate.exchange-entries"),
             ("MONDO_PUBLIC_FORM_TOKEN_KEY", "public.form-token-key"),
             ("MONDO_PUBLIC_PREVIOUS_FORM_TOKEN_KEYS", "public.previous-form-token-keys"),
             ("MONDO_PUBLIC_FORM_TOKEN_MINIMUM_SECONDS", "public.form-token-minimum-seconds"),
             ("MONDO_PUBLIC_FORM_TOKEN_MAXIMUM_SECONDS", "public.form-token-maximum-seconds"),
             ("MONDO_PUBLIC_PROOF_OF_WORK_BITS", "public.proof-of-work-bits"),
             ("MONDO_PUBLIC_BASE_URL", "public.base-url"),
             ("MONDO_PUBLIC_LOCALE", "public.locale")
           ]

publicSettingsConfig :: Config PublicSettings
publicSettingsConfig =
  PublicSettings
    <$> settingsConfig
    <*> setting "public.port" "Public HTTP bind port" 8081
    <*> optional (publicSetting (keyOf "public.host") "Interface the public listener binds, such as 10.0.0.5; every interface when unset" textDecoder)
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
    <*> ( ExchangeSettings
            <$> withDefault
              (publicSetting (keyOf "public.rate.exchange") "Backend for sharing rate usage" (parsedDecoder "none or postgres" parseExchange))
              (constantDefault (RuleName "default-public.rate.exchange") "Keep rate usage in one process" ExchangeNone)
            <*> setting "public.rate.exchange-seconds" "Seconds between rate exchange rounds" 2
            <*> setting "public.rate.exchange-entries" "Rate usage entries published per round" 20000
        )
    <*> ( automationSettings
            <$> required (secretSetting (keyOf "public.form-token-key") "Signing key for public form tokens" textDecoder)
            <*> (maybe [] id <$> optional (secretSetting (keyOf "public.previous-form-token-keys") "Previous form token keys that still verify, one per line" (Text.lines <$> textDecoder)))
            <*> setting "public.form-token-minimum-seconds" "Seconds after a form read before its token is accepted" 2
            <*> setting "public.form-token-maximum-seconds" "Seconds a form token is accepted" 7200
            <*> setting "public.proof-of-work-bits" "Leading zero bits of proof of work a form asks for" 16
        )
    <*> required (publicSetting (keyOf "public.base-url") "The absolute URL visitors reach this process at, such as https://forms.example.com" (parsedDecoder "absolute URL" parseBaseUrl))
    <*> withDefault
      (publicSetting (keyOf "public.locale") "Language of the public endpoint's fixed pages" (parsedDecoder localeExpectation parseSettingLocale))
      (constantDefault (RuleName "default-public.locale") "English" English)
  where
    parseExchange "none" = Right ExchangeNone
    parseExchange "postgres" = Right ExchangePostgres
    parseExchange _ = Left "Unsupported rate exchange backend."
    localeExpectation = "one of the form locales " <> Text.intercalate ", " (map localeTag supportedLocales)
    parseSettingLocale = maybe (Left "Unsupported form locale.") Right . parseLocale
    automationSettings current previous minimumSeconds maximumSeconds workBits =
      AutomationSettings
        { keys = TokenKeys (Text.encodeUtf8 current) (map Text.encodeUtf8 previous),
          minimumSeconds,
          maximumSeconds,
          workBits
        }
    setting name description value =
      withDefault
        (publicSetting (keyOf name) description boundedIntegralDecoder)
        (constantDefault (RuleName ("default-" <> name)) description value)

-- | The origin of an absolute URL with no path beyond @/@: @https@, or
-- @http@ for a loopback host, as an allowed origin.
parseBaseUrl :: Text -> Either Text PublicAccess.Origin
parseBaseUrl raw =
  maybe (Left "Use an absolute https URL with no path, such as https://forms.example.com.") Right $
    parseOrigin (maybe raw id (Text.stripSuffix "/" (Text.strip raw)))
