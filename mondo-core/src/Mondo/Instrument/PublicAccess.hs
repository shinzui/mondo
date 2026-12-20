-- | Whether visitors may answer an instrument, and the limits that apply.
--
-- The value is stored as one versioned JSON document in the Instrument
-- stream and in @mondo.instrument_state.public_access@. A field absent from
-- a stored document takes the fixed version-1 default below, never the
-- running process's configuration, so replay cannot change policy.
module Mondo.Instrument.PublicAccess
  ( PublicAccess (..),
    defaultPublicAccess,
    storedDefaultDailyCap,
    Origin,
    parseOrigin,
    originText,
    successUrlOrigin,
    PublicAccessInput (..),
    PublicAccessProblem (..),
    ValidPublicAccess,
    validPublicAccess,
    validatePublicAccess,
    publicAccessFixtures,
    maximumOrigins,
    maximumSuccessUrlLength,
  )
where

import Data.Aeson (FromJSON (..), ToJSON (..), object, withObject, withText, (.!=), (.:?), (.=))
import Data.Char (isAscii, isAsciiLower, isDigit, isPrint, isSpace)
import Data.List (nub)
import Data.List.NonEmpty (NonEmpty (..))
import Data.Maybe (fromMaybe, isNothing)
import Data.Text (Text)
import Data.Text qualified as Text
import Keiro.Codec.Structural (FixtureCases (..))
import Mondo.App.Settings (Limits (..))
import Mondo.Instrument.Locale (Locale (..), localeTag, parseLocale)
import Numeric.Natural (Natural)
import Text.Read (readMaybe)

-- | A scheme, a lower-case host and a port that is not the scheme's default.
data Origin = Origin
  { scheme :: !Text,
    host :: !Text,
    port :: !(Maybe Int)
  }
  deriving stock (Eq, Ord, Show)

originText :: Origin -> Text
originText origin = origin.scheme <> "://" <> origin.host <> maybe "" ((":" <>) . Text.pack . show) origin.port

-- | Accept the form a browser sends in its @Origin@ header. Plain @http@ is
-- accepted only for a loopback host. A path, a query, a fragment, user
-- information and a wildcard are refused.
parseOrigin :: Text -> Maybe Origin
parseOrigin raw = do
  (scheme, rest) <- case Text.breakOn "://" raw of
    (prefix, suffix) | not (Text.null suffix) -> Just (Text.toLower prefix, Text.drop 3 suffix)
    _ -> Nothing
  if Text.any (`elem` ("/?#@*\\" :: String)) rest || Text.null rest || Text.any (\c -> not (isAscii c && isPrint c) || isSpace c) rest
    then Nothing
    else pure ()
  (hostPart, portPart) <- splitPort (Text.toLower rest)
  host <- validHost hostPart
  port <- traverse parsePort portPart
  defaultPort <- case scheme of
    "https" -> Just 443
    "http" | host `elem` loopbackHosts -> Just 80
    _ -> Nothing
  pure (Origin scheme host (if port == Just defaultPort then Nothing else port))
  where
    loopbackHosts = ["localhost", "127.0.0.1", "[::1]"]
    splitPort authority
      | "[::1]" `Text.isPrefixOf` authority = case Text.drop 5 authority of
          "" -> Just ("[::1]", Nothing)
          suffix | Just digits <- Text.stripPrefix ":" suffix -> Just ("[::1]", Just digits)
          _ -> Nothing
      | otherwise = case Text.splitOn ":" authority of
          [hostOnly] -> Just (hostOnly, Nothing)
          [hostOnly, digits] -> Just (hostOnly, Just digits)
          _ -> Nothing
    parsePort digits
      | not (Text.null digits) && Text.length digits <= 5 && Text.all isDigit digits,
        Just number <- readMaybe (Text.unpack digits),
        number >= 1 && number <= (65535 :: Int) =
          Just number
      | otherwise = Nothing
    validHost value
      | value == "[::1]" = Just value
      | Text.null value || Text.length value > 253 = Nothing
      | all validLabel (Text.splitOn "." value) = Just value
      | otherwise = Nothing
    validLabel label =
      not (Text.null label)
        && Text.length label <= 63
        && Text.all (\c -> isAsciiLower c || isDigit c || c == '-') label
        && Text.head label /= '-'
        && Text.last label /= '-'

-- | The origin of a success URL: its @https@ authority, read the way it is
-- read when the owner sets it, so that the check at that time and every
-- later use name the same origin.
successUrlOrigin :: Text -> Maybe Origin
successUrlOrigin url = do
  rest <- Text.stripPrefix "https://" url
  parseOrigin ("https://" <> Text.takeWhile (`notElem` ("/?#" :: String)) rest)

data PublicAccess = PublicAccess
  { enabled :: !Bool,
    allowedOrigins :: ![Origin],
    plainPost :: !Bool,
    proofOfWork :: !Bool,
    dailyCap :: !Natural,
    successUrl :: !(Maybe Text),
    locale :: !Locale
  }
  deriving stock (Eq, Show)

-- | The daily cap a version-1 document means when it omits the field.
storedDefaultDailyCap :: Natural
storedDefaultDailyCap = 1000

-- | What an instrument that was never configured means: no visitor access.
defaultPublicAccess :: Natural -> PublicAccess
defaultPublicAccess cap = PublicAccess False [] False False cap Nothing English

instance ToJSON PublicAccess where
  toJSON access =
    object $
      [ "enabled" .= access.enabled,
        "allowedOrigins" .= map originText access.allowedOrigins,
        "plainPost" .= access.plainPost,
        "proofOfWork" .= access.proofOfWork,
        "dailyCap" .= access.dailyCap,
        "successUrl" .= access.successUrl
      ]
        <> ["locale" .= localeTag access.locale | access.locale /= English]

instance FromJSON PublicAccess where
  parseJSON = withObject "PublicAccess" $ \value -> do
    origins <- value .:? "allowedOrigins" .!= []
    PublicAccess
      <$> value .:? "enabled" .!= False
      <*> traverse storedOrigin origins
      <*> value .:? "plainPost" .!= False
      <*> value .:? "proofOfWork" .!= False
      <*> value .:? "dailyCap" .!= storedDefaultDailyCap
      <*> value .:? "successUrl"
      <*> (value .:? "locale" .!= "en" >>= maybe (fail "Unsupported stored form locale.") pure . parseLocale)
    where
      storedOrigin = withText "Origin" (maybe (fail "Invalid stored origin.") pure . parseOrigin)

-- | The owner's request before defaults are resolved. Origins are raw text
-- so that each invalid one can be reported.
data PublicAccessInput = PublicAccessInput
  { enabled :: !(Maybe Bool),
    allowedOrigins :: !(Maybe [Text]),
    plainPost :: !(Maybe Bool),
    proofOfWork :: !(Maybe Bool),
    dailyCap :: !(Maybe Integer),
    successUrl :: !(Maybe Text),
    locale :: !(Maybe Text)
  }
  deriving stock (Eq, Show)

-- | One reason the settings were refused. The code names the field.
newtype PublicAccessProblem = PublicAccessProblem {code :: Text}
  deriving stock (Eq, Show)

newtype ValidPublicAccess = ValidPublicAccess PublicAccess
  deriving stock (Eq, Show)

validPublicAccess :: ValidPublicAccess -> PublicAccess
validPublicAccess (ValidPublicAccess value) = value

maximumOrigins :: Int
maximumOrigins = 20

maximumSuccessUrlLength :: Int
maximumSuccessUrlLength = 2048

-- | Resolve defaults from the configured limits and check every rule. Every
-- problem is reported, not only the first.
validatePublicAccess :: Limits -> PublicAccessInput -> Either (NonEmpty PublicAccessProblem) ValidPublicAccess
validatePublicAccess limits input =
  case problems of
    first : rest -> Left (PublicAccessProblem first :| map PublicAccessProblem rest)
    [] ->
      Right $
        ValidPublicAccess $
          PublicAccess
            (maybe False id input.enabled)
            parsedOrigins
            plainPost
            proofOfWork
            (fromInteger cap)
            input.successUrl
            (fromMaybe English locale)
  where
    rawOrigins = maybe [] id input.allowedOrigins
    parsed = map parseOrigin rawOrigins
    parsedOrigins = [origin | Just origin <- parsed]
    plainPost = maybe False id input.plainPost
    proofOfWork = maybe False id input.proofOfWork
    locale = maybe (Just English) parseLocale input.locale
    cap = maybe (fromIntegral limits.publicDailyCap) id input.dailyCap
    problems =
      concat
        [ ["origin_invalid" | any (== Nothing) parsed],
          ["origin_duplicate" | length (nub parsedOrigins) /= length parsedOrigins],
          ["too_many_origins" | length rawOrigins > maximumOrigins],
          ["plain_post_requires_origin" | plainPost && null rawOrigins],
          ["plain_post_with_proof_of_work" | plainPost && proofOfWork],
          ["daily_cap_out_of_range" | cap < 1 || cap > fromIntegral limits.publicDailyCapMaximum],
          ["locale_unsupported" | isNothing locale],
          maybe [] successProblems input.successUrl
        ]
    successProblems url
      | Text.length url > maximumSuccessUrlLength || Text.any (\c -> not (isAscii c && isPrint c) || isSpace c) url = ["success_url_invalid"]
      | otherwise = case successUrlOrigin url of
          Nothing -> ["success_url_invalid"]
          Just origin
            | origin `elem` parsedOrigins -> []
            | otherwise -> ["success_url_origin_not_allowed"]

publicAccessFixtures :: FixtureCases PublicAccess
publicAccessFixtures =
  FixtureCases
    ( ("never configured", defaultPublicAccess storedDefaultDailyCap)
        :| [ ( "landing page with a success page",
               PublicAccess True [site, Origin "http" "localhost" (Just 8080)] True False 250 (Just "https://www.example.com/thanks?ref=form") English
             ),
             ("proof of work without plain posts", PublicAccess True [site] False True 1 Nothing English),
             ("Japanese form", PublicAccess True [] False False 30 Nothing Japanese)
           ]
    )
  where
    site = Origin "https" "www.example.com" Nothing
