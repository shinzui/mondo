{-# LANGUAGE PackageImports #-}

-- | The built-in automation check: one pure verdict from the settings, the
-- time, the form and what the submission presented, in a fixed order. A
-- behavioral failure (too fast, a filled decoy, missing or wrong proof of
-- work) is a drop, answered as if accepted. A token problem is a refusal a
-- page can act on by reading the form again.
module Mondo.Public.Automation
  ( AutomationSettings (..),
    Encoding (..),
    Presented (..),
    Verdict (..),
    DropReason (..),
    checkSubmission,
    decoyFieldName,
    workAlgorithm,
    validWork,
  )
where

import Crypto.Hash (Digest, SHA256, hash)
import Data.Bits (countLeadingZeros)
import Data.ByteString qualified as Bytes
import Data.Char (isDigit)
import Data.Int (Int64)
import Data.Text (Text)
import Data.Text qualified as Text
import Data.Text.Encoding qualified as Text
import Data.Time (UTCTime)
import Mondo.Api.Problem (ProblemCode (..))
import Mondo.Instrument.PublicAccess (PublicAccess (..), parseOrigin)
import Mondo.Public.FormToken (TokenKeys, TokenPayload (..), epochMilliseconds, nonceText, verifyToken)
import Mondo.Receipt (VisitorKey (..), VisitorKeySource (..), parseVisitorKey)
import Mondo.Response.Visitor (PublicForm (..))
import Numeric.Natural (Natural)
import "ram" Data.ByteArray qualified as Ram

data AutomationSettings = AutomationSettings
  { keys :: !TokenKeys,
    minimumSeconds :: !Int,
    maximumSeconds :: !Int,
    workBits :: !Int
  }

-- | How the submission arrived. A tokenless HTML post may leave its key to
-- be derived from its normalized answers; a JSON caller must name one.
data Encoding = JsonBody | FormBody
  deriving stock (Eq, Show)

data Presented = Presented
  { encoding :: !Encoding,
    revision :: !Natural,
    token :: !(Maybe Text),
    decoy :: !(Maybe Text),
    work :: !(Maybe Text),
    -- | The request's @Origin@ header, when it sent one.
    origin :: !(Maybe Text),
    explicitKey :: !(Maybe Text)
  }
  deriving stock (Eq, Show)

data DropReason = DropTooFast | DropDecoy | DropWork
  deriving stock (Eq, Show)

data Verdict
  = Pass !VisitorKey
  | DeriveAfterValidation
  | -- | Answered as accepted. The key is the one the submission would have
    -- been recorded under, when it has one, so that a retry under it can be
    -- answered the same way.
    Drop !DropReason !(Maybe VisitorKey)
  | Refuse !ProblemCode
  deriving stock (Eq, Show)

-- | The name of the field a person does not see.
decoyFieldName :: Text
decoyFieldName = "website"

-- | The proof of work: a decimal counter such that SHA-256 of the token, a
-- colon and the counter begins with the required number of zero bits.
workAlgorithm :: Text
workAlgorithm = "sha256-leading-zero-bits"

checkSubmission :: AutomationSettings -> UTCTime -> PublicForm -> Presented -> Verdict
checkSubmission settings now form presented = case presented.token of
  Nothing
    | form.access.plainPost && originAllowed -> behavioral Nothing tokenlessKey
    | otherwise -> Refuse FormTokenRequired
  Just raw -> case verifyToken settings.keys raw of
    Left _ -> Refuse FormExpired
    Right payload -> verified raw payload
  where
    -- Steps 2 to 4 for a token that verifies.
    verified raw payload
      | payload.instrument /= form.instrument = Refuse FormExpired
      | payload.issuedAt - clockSkew > millis || age > milliseconds settings.maximumSeconds = Refuse FormExpired
      | payload.revision /= form.revision || presented.revision /= payload.revision = Refuse FormChanged
      | age < milliseconds settings.minimumSeconds = Drop DropTooFast (Just key)
      | otherwise = behavioral (Just raw) (Pass key)
      where
        age = millis - payload.issuedAt
        key = VisitorKey TokenNonce (nonceText payload)
    millis = epochMilliseconds now
    milliseconds :: Int -> Int64
    milliseconds = (* 1000) . fromIntegral
    -- Another replica's clock may run slightly ahead.
    clockSkew = 5000
    originAllowed = case presented.origin >>= parseOrigin of
      Just parsed -> parsed `elem` form.access.allowedOrigins
      Nothing -> False
    -- Steps 5 and 6: the decoy, then the proof of work, which only a
    -- token-bearing submission can carry.
    behavioral raw passing
      | maybe False (not . Text.null) presented.decoy = Drop DropDecoy key
      | form.access.proofOfWork, not (maybe False (\token -> maybe False (validWork settings.workBits token) presented.work) raw) = Drop DropWork key
      | otherwise = passing
      where
        key = case passing of
          Pass visitor -> Just visitor
          _ -> Nothing
    -- Step 7 for a tokenless post.
    tokenlessKey = case presented.explicitKey of
      Just key
        | Just _ <- parseVisitorKey key -> Pass (VisitorKey ExplicitKey key)
        | otherwise -> Refuse InvalidRequest
      Nothing
        | presented.encoding == FormBody -> DeriveAfterValidation
        | otherwise -> Refuse InvalidRequest

validWork :: Int -> Text -> Text -> Bool
validWork bits token counter =
  not (Text.null counter)
    && Text.length counter <= 20
    && Text.all isDigit counter
    && leadingZeroBits (Ram.convert (hash (Text.encodeUtf8 (token <> ":" <> counter)) :: Digest SHA256)) >= bits
  where
    leadingZeroBits digest =
      let (zeros, rest) = Bytes.span (== 0) digest
       in 8 * Bytes.length zeros + maybe 0 (countLeadingZeros . fst) (Bytes.uncons rest)
