module Mondo.App.Settings
  ( SecretText,
    revealSecret,
    Limits (..),
    Settings (..),
    settingsConfig,
    settingsValidators,
    environmentKeys,
    keyOf,
    loadSettings,
  )
where

import Data.Text (Text)
import Data.Text qualified as Text
import Data.Text.IO qualified as Text
import Options.Applicative qualified as Options
import Settei
import Settei.Env
import Settei.Kubernetes qualified as Kubernetes
import Settei.Optparse
import Settei.Yaml qualified as Yaml
import System.Exit qualified as Exit
import System.IO (stderr)

newtype SecretText = SecretText Text

revealSecret :: SecretText -> Text
revealSecret (SecretText value) = value

data Limits = Limits
  { questions :: !Int,
    options :: !Int,
    textAnswerCharacters :: !Int,
    audience :: !Int,
    requestBytes :: !Int,
    publicDailyCap :: !Int,
    publicDailyCapMaximum :: !Int,
    discardResponses :: !Int
  }
  deriving stock (Eq, Show)

data Settings = Settings
  { databaseUrl :: !SecretText,
    poolSize :: !Int,
    schema :: !Text,
    telemetryEndpoint :: !(Maybe Text),
    receiptKey :: !SecretText,
    previousReceiptKeys :: ![SecretText],
    receiptHours :: !Int,
    visitorLookupKey :: !(Maybe SecretText),
    viewWaitMillis :: !Int,
    webhookUrl :: !(Maybe Text),
    webhookSigningKey :: !(Maybe SecretText),
    webhookWaitMillis :: !Int,
    linkDefaultDays :: !Int,
    linkMaximumDays :: !Int,
    -- | Days of public intake counts the worker keeps after a day ends.
    intakeCountDays :: !Int,
    limits :: !Limits
  }

settingsConfig :: Config Settings
settingsConfig =
  Settings
    <$> secret "database.url" "PostgreSQL connection URL"
    <*> defaultSetting "database.pool-size" "Database pool connections" boundedIntegralDecoder 8
    <*> defaultSetting "database.schema" "Application-owned PostgreSQL schema" textDecoder "mondo"
    <*> optional (publicSetting (keyOf "telemetry.endpoint") "OTLP HTTP endpoint" textDecoder)
    <*> secret "receipts.fingerprint-key" "Secret used to fingerprint command input"
    <*> ( maybe [] id
            <$> optional
              (secretSetting (keyOf "receipts.previous-fingerprint-keys") "Previous fingerprint keys, one per line" (map SecretText . Text.lines <$> textDecoder))
        )
    <*> defaultSetting "receipts.hours" "Hours to retain accepted command receipts" boundedIntegralDecoder 24
    <*> optional (secretSetting (keyOf "receipts.visitor-lookup-key") "Secret every process accepting visitor writes shares to find visitor receipts" (SecretText <$> textDecoder))
    <*> defaultSetting "query.wait-ms" "Maximum wait for the view after an append" boundedIntegralDecoder 1000
    <*> optional (publicSetting (keyOf "webhook.url") "Endpoint for committed facts" textDecoder)
    <*> optional (secretSetting (keyOf "webhook.signing-key") "Signing key for committed facts" (SecretText <$> textDecoder))
    <*> defaultSetting "webhook.wait-ms" "Maximum time for one webhook attempt" boundedIntegralDecoder 3000
    <*> defaultSetting "links.default-days" "Link lifetime without an invitation deadline" boundedIntegralDecoder 30
    <*> defaultSetting "links.maximum-days" "Maximum link lifetime" boundedIntegralDecoder 180
    <*> defaultSetting "public.intake-count-days" "Days of public intake counts kept after each UTC day ends" boundedIntegralDecoder 90
    <*> ( Limits
            <$> defaultSetting "limits.questions" "Questions in a revision" boundedIntegralDecoder 200
            <*> defaultSetting "limits.options" "Options in one closed question" boundedIntegralDecoder 100
            <*> defaultSetting "limits.text-characters" "Characters in one text answer" boundedIntegralDecoder 10000
            <*> defaultSetting "limits.audience" "Subjects in an issuance request" boundedIntegralDecoder 1000
            <*> defaultSetting "limits.request-bytes" "Bytes in an HTTP request body" boundedIntegralDecoder 1048576
            <*> defaultSetting "limits.public-daily-cap" "Default visitor responses one instrument accepts in a UTC day" boundedIntegralDecoder 1000
            <*> defaultSetting "limits.public-daily-cap-maximum" "Largest daily visitor cap an owner may set" boundedIntegralDecoder 100000
            <*> defaultSetting "limits.discard-responses" "Visitor responses one discard may remove" boundedIntegralDecoder 10000
        )

settingsValidators :: (a -> Settings) -> [Validator a]
settingsValidators project =
  [ check
      (InvariantRule "intake-count-days")
      [keyOf "public.intake-count-days"]
      "Keep public intake counts for at least one day."
      ((>= 1) . (.intakeCountDays) . project),
    check
      (InvariantRule "database-credentials")
      [keyOf "database.url"]
      "Provide an explicit, non-empty PostgreSQL connection string."
      (not . Text.null . Text.strip . revealSecret . (.databaseUrl) . project),
    check
      (InvariantRule "link-lifetimes")
      (map keyOf ["links.default-days", "links.maximum-days"])
      "Set positive default and maximum link lifetimes, with the default no greater than the maximum."
      (\input -> let settings = project input in settings.linkDefaultDays > 0 && settings.linkMaximumDays >= settings.linkDefaultDays),
    check
      (InvariantRule "owned-schema")
      [keyOf "database.schema"]
      "The migrations own the mondo schema."
      ((== "mondo") . (.schema) . project),
    check
      (InvariantRule "receipt-key-length")
      (map keyOf ["receipts.fingerprint-key", "receipts.previous-fingerprint-keys"])
      "Configure fingerprint keys of at least 32 characters."
      (\input -> let settings = project input in all ((>= 32) . Text.length . revealSecret) (settings.receiptKey : settings.previousReceiptKeys)),
    check
      (InvariantRule "visitor-lookup-key-length")
      [keyOf "receipts.visitor-lookup-key"]
      "Configure a visitor lookup key of at least 32 bytes, or leave it unset to refuse every visitor write."
      (\input -> maybe True ((>= 32) . Text.length . revealSecret) (project input).visitorLookupKey),
    check
      (InvariantRule "webhook-signing-key")
      (map keyOf ["webhook.url", "webhook.signing-key"])
      "Set a fingerprint-independent webhook signing key of at least 32 characters when enabling delivery."
      (\input -> let settings = project input in maybe True (const (maybe False ((>= 32) . Text.length . revealSecret) settings.webhookSigningKey)) settings.webhookUrl),
    check
      (InvariantRule "webhook-timeout")
      [keyOf "webhook.wait-ms"]
      "Use a webhook timeout between 1 and 30000 milliseconds."
      (\input -> let millis = (project input).webhookWaitMillis in millis > 0 && millis <= 30000),
    check
      (InvariantRule "public-daily-cap")
      (map keyOf ["limits.public-daily-cap", "limits.public-daily-cap-maximum"])
      "The default daily visitor cap must not exceed its maximum."
      (\input -> let limits = (project input).limits in limits.publicDailyCap <= limits.publicDailyCapMaximum),
    check
      (InvariantRule "positive-limits")
      (map keyOf positiveKeys)
      "The pool size, wait, retry window and limits must be positive."
      ( \input ->
          let settings = project input
              limits = settings.limits
           in all
                (> 0)
                [ settings.poolSize,
                  settings.receiptHours,
                  settings.viewWaitMillis,
                  limits.questions,
                  limits.options,
                  limits.textAnswerCharacters,
                  limits.audience,
                  limits.requestBytes,
                  limits.publicDailyCap,
                  limits.publicDailyCapMaximum,
                  limits.discardResponses
                ]
      )
  ]
  where
    positiveKeys =
      [ "database.pool-size",
        "receipts.hours",
        "query.wait-ms",
        "limits.questions",
        "limits.options",
        "limits.text-characters",
        "limits.audience",
        "limits.request-bytes",
        "limits.public-daily-cap",
        "limits.public-daily-cap-maximum",
        "limits.discard-responses"
      ]

secret :: Text -> Text -> Config SecretText
secret name description = required (secretSetting (keyOf name) description (SecretText <$> textDecoder))

defaultSetting :: Text -> Text -> Decoder a -> a -> Config a
defaultSetting name description decodeValue value =
  withDefault (publicSetting (keyOf name) description decodeValue) (constantDefault (RuleName name) description value)

keyOf :: Text -> Key
keyOf = either (error . show) id . parseKey

environmentKeys :: [(Text, Text)]
environmentKeys =
  [ ("DATABASE_URL", "database.url"),
    ("MONDO_DATABASE_POOL_SIZE", "database.pool-size"),
    ("MONDO_SCHEMA", "database.schema"),
    ("OTEL_EXPORTER_OTLP_ENDPOINT", "telemetry.endpoint"),
    ("MONDO_RECEIPT_FINGERPRINT_KEY", "receipts.fingerprint-key"),
    ("MONDO_RECEIPT_PREVIOUS_FINGERPRINT_KEYS", "receipts.previous-fingerprint-keys"),
    ("MONDO_RECEIPT_HOURS", "receipts.hours"),
    ("MONDO_VISITOR_LOOKUP_KEY", "receipts.visitor-lookup-key"),
    ("MONDO_QUERY_WAIT_MS", "query.wait-ms"),
    ("MONDO_WEBHOOK_URL", "webhook.url"),
    ("MONDO_WEBHOOK_SIGNING_KEY", "webhook.signing-key"),
    ("MONDO_WEBHOOK_WAIT_MS", "webhook.wait-ms"),
    ("MONDO_LINK_DEFAULT_DAYS", "links.default-days"),
    ("MONDO_LINK_MAXIMUM_DAYS", "links.maximum-days"),
    ("MONDO_PUBLIC_INTAKE_COUNT_DAYS", "public.intake-count-days"),
    ("MONDO_LIMIT_QUESTIONS", "limits.questions"),
    ("MONDO_LIMIT_OPTIONS", "limits.options"),
    ("MONDO_LIMIT_TEXT_CHARACTERS", "limits.text-characters"),
    ("MONDO_LIMIT_AUDIENCE", "limits.audience"),
    ("MONDO_LIMIT_REQUEST_BYTES", "limits.request-bytes"),
    ("MONDO_LIMIT_PUBLIC_DAILY_CAP", "limits.public-daily-cap"),
    ("MONDO_LIMIT_PUBLIC_DAILY_CAP_MAXIMUM", "limits.public-daily-cap-maximum"),
    ("MONDO_LIMIT_DISCARD_RESPONSES", "limits.discard-responses")
  ]

loadSettings :: String -> Config a -> [Validator a] -> [(Text, Text)] -> IO (Maybe a)
loadSettings description config rules envKeys = do
  (options, secretDirectories) <- Options.execParser parser
  let env =
        either (error . Text.unpack . renderEnvErrorsText) id $
          bindings [binding (EnvName name) (keyOf key) | (name, key) <- envKeys]
      contract = deploymentContract (ContractInputs (inputBindings env) [] Nothing) config
  case prepareDiagnostic options.diagnosticMode (describe config) (Just contract) of
    DiagnosticRendered output -> Text.putStr output >> pure Nothing
    DiagnosticRejected message -> failWith 4 message
    DiagnosticNeedsRuntime mode -> do
      files <- traverse loadYaml options.configPaths
      mounted <- traverse loadSecrets secretDirectories
      environment <- readEnvironmentSource env
      let sources = files <> mounted <> cliSources "command line" options.overrides <> [environment]
          result = resolve (ResolveOptions RejectUnknownKeys) sources config
          validation = either (error . Text.unpack . renderValidatorErrorsText) id (validators config rules)
      case validatedDiagnostic mode (validate validation result) of
        DiagnosticFailure message -> failWith 4 message
        DiagnosticOutput output -> Text.putStr output >> pure Nothing
        DiagnosticContinue settings -> pure (Just settings)
  where
    parser =
      Options.info
        (((,) <$> setteiOptions <*> Options.many secretsOption) Options.<**> Options.helper)
        (Options.fullDesc <> Options.failureCode 2 <> Options.progDesc description)

    secretsOption =
      Options.strOption (Options.long "secrets-dir" <> Options.metavar "DIR" <> Options.help "Read mounted database and receipt secrets")

loadYaml :: FilePath -> IO Source
loadYaml file = do
  result <- Yaml.readYamlSource (Yaml.yamlSourceOptions "Mondo configuration") file
  either (failWith 3 . const "Unable to read a YAML configuration source.") pure result

loadSecrets :: FilePath -> IO Source
loadSecrets directory = do
  let reference = kubernetesRef SecretObject Nothing "mondo-runtime" Nothing
      options = Kubernetes.mountedDirectoryOptions "Mondo runtime secrets" reference
      keys =
        either (error . Text.unpack . Kubernetes.renderKubernetesErrorsText) id $
          Kubernetes.fileBindings
            [ Kubernetes.fileBinding "database-url" (keyOf "database.url"),
              Kubernetes.fileBinding "receipt-fingerprint-key" (keyOf "receipts.fingerprint-key"),
              Kubernetes.fileBinding "visitor-lookup-key" (keyOf "receipts.visitor-lookup-key"),
              Kubernetes.fileBinding "webhook-signing-key" (keyOf "webhook.signing-key")
            ]
  result <- Kubernetes.readMountedDirectorySource options keys directory
  either (failWith 3 . const "Unable to read a mounted Mondo secret source.") pure result

failWith :: Int -> Text -> IO a
failWith code message = Text.hPutStrLn stderr message >> Exit.exitWith (Exit.ExitFailure code)
