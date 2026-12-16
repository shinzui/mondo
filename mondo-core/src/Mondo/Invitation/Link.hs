{-# LANGUAGE PackageImports #-}

module Mondo.Invitation.Link
  ( LinkToken,
    newLinkToken,
    parseLinkToken,
    linkTokenText,
    linkDigest,
    ResolvedLink (..),
    resolveLink,
    checkLink,
    effectiveLinkExpiry,
    parseRecipientReference,
  )
where

import Crypto.Hash (Digest, SHA256, hash)
import Crypto.Random (getRandomBytes)
import Data.ByteString (ByteString)
import Data.ByteString qualified as Bytes
import Data.Char (isPrint)
import Data.Text (Text)
import Data.Text qualified as Text
import Data.Text.Encoding qualified as Text
import Data.Time (UTCTime, addUTCTime)
import Hasql.Transaction qualified as Tx
import Mondo.App.Settings (Settings (..))
import Mondo.Invitation.Persistence
import Mondo.Invitation.Precondition
import Mondo.Invitation.Types (LinkDigest (..), RecipientReference (..))
import Numeric.Natural (Natural)
import "ram" Data.ByteArray qualified as Ram
import "ram" Data.ByteArray.Encoding qualified as Ram

newtype LinkToken = LinkToken ByteString

newLinkToken :: IO LinkToken
newLinkToken = LinkToken <$> getRandomBytes 32

parseLinkToken :: ByteString -> Maybe LinkToken
parseLinkToken input
  | Bytes.length input /= 43 = Nothing
  | otherwise = case Ram.convertFromBase Ram.Base64URLUnpadded input of
      Right raw | Bytes.length raw == 32 && Ram.convertToBase Ram.Base64URLUnpadded raw == input -> Just (LinkToken raw)
      _ -> Nothing

linkTokenText :: LinkToken -> Text
linkTokenText (LinkToken raw) = Text.decodeUtf8 (Ram.convertToBase Ram.Base64URLUnpadded raw)

linkDigest :: LinkToken -> LinkDigest
linkDigest (LinkToken raw) = LinkDigest (Ram.convert (hash raw :: Digest SHA256))

parseRecipientReference :: Maybe Text -> Maybe RecipientReference
parseRecipientReference reference = case reference of
  Nothing -> Just (RecipientReference Nothing)
  Just value
    | not (Text.null value) && Text.length value <= 256 && Text.all isPrint value ->
        Just (RecipientReference reference)
    | otherwise -> Nothing

data ResolvedLink = ResolvedLink
  { invitation :: !InvitationRow,
    number :: !Natural,
    digest :: !LinkDigest
  }

resolveLink :: LinkToken -> Tx.Transaction (Maybe ResolvedLink)
resolveLink token = do
  let digest = linkDigest token
  found <- resolveActiveLink digest
  pure (fmap (\(row, number) -> ResolvedLink row number digest) found)

checkLink :: ResolvedLink -> Tx.Transaction (Maybe InvitationRow)
checkLink credential =
  lockInvitation credential.invitation.invitationId >>= \case
    Just row -> do
      eligible <- checkOutstanding row
      matches <- activeLinkMatches row.invitationId credential.number credential.digest
      pure $ case eligible of
        Right _ | matches && row.lastLinkNumber == credential.number -> Just row
        _ -> Nothing
    Nothing -> pure Nothing

effectiveLinkExpiry :: Settings -> UTCTime -> Maybe UTCTime -> Maybe UTCTime -> Maybe UTCTime
effectiveLinkExpiry settings now deadline supplied =
  let maximumExpiry = addDays settings.linkMaximumDays
      desiredExpiry = case supplied of
        Just requested -> requested
        Nothing -> maybe (addDays settings.linkDefaultDays) id deadline
   in if desiredExpiry > now && desiredExpiry <= maximumExpiry then Just desiredExpiry else Nothing
  where
    addDays days = addUTCTime (fromIntegral days * 86400) now
