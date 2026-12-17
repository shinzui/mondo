{-# LANGUAGE PackageImports #-}

-- | The signed token issued with a public form. It names the instrument and
-- the revision and holds the time of issue, in milliseconds so that a short
-- minimum fill time is exact, and a random nonce; it carries no
-- answer and no client address. The nonce is the submission's request key,
-- so one token admits one response.
module Mondo.Public.FormToken
  ( TokenKeys (..),
    TokenPayload (..),
    TokenProblem (..),
    issueToken,
    epochMilliseconds,
    encodeToken,
    verifyToken,
    nonceText,
  )
where

import Crypto.Hash (SHA256)
import Crypto.MAC.HMAC (HMAC, hmac, hmacGetDigest)
import Crypto.Random (getRandomBytes)
import Data.Bits (shiftL, shiftR, (.&.), (.|.))
import Data.ByteString (ByteString)
import Data.ByteString qualified as Bytes
import Data.Int (Int64)
import Data.Text (Text)
import Data.Text qualified as Text
import Data.Text.Encoding qualified as Text
import Data.Time (UTCTime)
import Data.Time.Clock.POSIX (utcTimeToPOSIXSeconds)
import Data.Word (Word8)
import Mondo.Instrument.Identity (InstrumentId, instrumentIdText, parseInstrumentId)
import Numeric.Natural (Natural)
import "ram" Data.ByteArray qualified as Ram
import "ram" Data.ByteArray.Encoding qualified as Ram

-- | The current signing key and previous keys that still verify, so tokens
-- issued before a rotation keep working until they expire.
data TokenKeys = TokenKeys
  { current :: !ByteString,
    previous :: ![ByteString]
  }

data TokenPayload = TokenPayload
  { instrument :: !InstrumentId,
    revision :: !Natural,
    -- | Milliseconds since the epoch.
    issuedAt :: !Int64,
    -- | 16 random bytes.
    nonce :: !ByteString
  }
  deriving stock (Eq, Show)

data TokenProblem = TokenMalformed | TokenNotAuthentic
  deriving stock (Eq, Show)

formatVersion :: Word8
formatVersion = 1

issueToken :: TokenKeys -> InstrumentId -> Natural -> UTCTime -> IO Text
issueToken keys instrument revision now = do
  nonce <- getRandomBytes 16
  pure (encodeToken keys (TokenPayload instrument revision (epochMilliseconds now) nonce))

-- | @base64url(payload).base64url(HMAC-SHA256(key, payload))@.
encodeToken :: TokenKeys -> TokenPayload -> Text
encodeToken keys payload =
  let body = serialize payload
   in base64 body <> "." <> base64 (signature keys.current body)

verifyToken :: TokenKeys -> Text -> Either TokenProblem TokenPayload
verifyToken keys token = case Text.splitOn "." token of
  [encodedBody, encodedSignature]
    | Right body <- unbase64 encodedBody,
      Right presented <- unbase64 encodedSignature ->
        if any (\key -> Ram.constEq presented (signature key body)) (keys.current : keys.previous)
          then maybe (Left TokenMalformed) Right (deserialize body)
          else Left TokenNotAuthentic
  _ -> Left TokenMalformed

epochMilliseconds :: UTCTime -> Int64
epochMilliseconds = floor . (* 1000) . utcTimeToPOSIXSeconds

-- | The nonce as request-key material.
nonceText :: TokenPayload -> Text
nonceText payload = Text.decodeUtf8 (Ram.convertToBase Ram.Base16 payload.nonce)

signature :: ByteString -> ByteString -> ByteString
signature key body = Ram.convert (hmacGetDigest (hmac key body :: HMAC SHA256))

serialize :: TokenPayload -> ByteString
serialize payload =
  let instrument = Text.encodeUtf8 (instrumentIdText payload.instrument)
   in Bytes.concat
        [ Bytes.singleton formatVersion,
          Bytes.singleton (fromIntegral (Bytes.length instrument)),
          instrument,
          word64 (fromIntegral payload.revision),
          word64 (fromIntegral payload.issuedAt),
          payload.nonce
        ]

deserialize :: ByteString -> Maybe TokenPayload
deserialize raw = do
  (version, afterVersion) <- Bytes.uncons raw
  if version /= formatVersion then Nothing else pure ()
  (size, afterSize) <- Bytes.uncons afterVersion
  let (instrumentBytes, rest) = Bytes.splitAt (fromIntegral size) afterSize
  if Bytes.length instrumentBytes /= fromIntegral size || Bytes.length rest /= 32 then Nothing else pure ()
  instrument <- either (const Nothing) Just (parseInstrumentId (Text.decodeUtf8Lenient instrumentBytes))
  let (revisionBytes, afterRevision) = Bytes.splitAt 8 rest
      (issuedBytes, nonce) = Bytes.splitAt 8 afterRevision
  pure (TokenPayload instrument (fromIntegral (unword64 revisionBytes)) (fromIntegral (unword64 issuedBytes)) nonce)

word64 :: Integer -> ByteString
word64 value = Bytes.pack [fromIntegral ((value `shiftR` (8 * index)) .&. 0xff) | index <- [7, 6 .. 0]]

unword64 :: ByteString -> Integer
unword64 = Bytes.foldl' (\total byte -> (total `shiftL` 8) .|. fromIntegral byte) 0

base64 :: ByteString -> Text
base64 = Text.decodeUtf8 . Ram.convertToBase Ram.Base64URLUnpadded

unbase64 :: Text -> Either String ByteString
unbase64 = Ram.convertFromBase Ram.Base64URLUnpadded . Text.encodeUtf8
