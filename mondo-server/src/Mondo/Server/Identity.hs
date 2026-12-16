{-# LANGUAGE PackageImports #-}
{-# LANGUAGE TypeFamilies #-}
{-# OPTIONS_GHC -Wno-orphans #-}

module Mondo.Server.Identity
  ( TokenDirectory,
    loadTokenDirectory,
    authenticateBearer,
  )
where

import Control.Exception (IOException, try)
import Control.Monad (guard)
import Crypto.Hash (Digest, SHA256, hash)
import Data.Aeson (FromJSON (..), eitherDecodeStrict', withObject, (.!=), (.:), (.:?))
import Data.Aeson.KeyMap qualified as KeyMap
import Data.ByteString (ByteString)
import Data.ByteString qualified as ByteString
import Data.ByteString.Char8 qualified as Ascii
import Data.CaseInsensitive qualified as CaseInsensitive
import Data.Map.Strict qualified as Map
import Data.Set qualified as Set
import Data.Text (Text)
import Data.Text.Encoding qualified as Text
import Mondo.Api.Auth (Authenticated)
import Mondo.Subject (Caller (..), SubjectKind (..), parseSubjectRef)
import Servant.Server.Experimental.Auth (AuthServerData)
import "ram" Data.ByteArray qualified as Bytes
import "ram" Data.ByteArray.Encoding (Base (Base16), convertFromBase)

type instance AuthServerData Authenticated = Caller

newtype TokenDirectory = TokenDirectory [(ByteString, Caller)]

data TokenConfig = TokenConfig
  { sha256 :: !Text,
    subject :: !Text,
    kind :: !Text,
    actsFor :: !(Maybe Text),
    operator :: !Bool
  }

instance FromJSON TokenConfig where
  parseJSON = withObject "API token entry" $ \entry -> do
    let allowed = ["sha256", "subject", "kind", "actsFor", "operator"]
    guard (all (`elem` allowed) (KeyMap.keys entry))
    TokenConfig
      <$> entry .: "sha256"
      <*> entry .: "subject"
      <*> entry .: "kind"
      <*> entry .:? "actsFor"
      <*> entry .:? "operator" .!= False

loadTokenDirectory :: FilePath -> IO (Either Text TokenDirectory)
loadTokenDirectory file = do
  contents <- try @IOException (ByteString.readFile file)
  pure $ do
    bytes <- either (const (Left "Unable to read the mounted API token file.")) Right contents
    raw <- either (const (Left "The API token file is malformed.")) Right (eitherDecodeStrict' bytes)
    entries <- traverse parseEntry raw
    if uniqueDigests entries && consistentSubjects entries
      then Right (TokenDirectory entries)
      else Left "The API token file contains a duplicate digest or conflicting subject kinds."

parseEntry :: TokenConfig -> Either Text (ByteString, Caller)
parseEntry entry = do
  digest <- case convertFromBase Base16 (Text.encodeUtf8 entry.sha256) of
    Right value | ByteString.length value == 32 -> Right value
    _ -> Left "Every API token digest must be a hexadecimal SHA-256 value."
  subject <-
    maybe (Left "Every API token needs a valid subject reference.") Right (parseSubjectRef entry.subject)
  kind <- case entry.kind of
    "person" -> Right Person
    "agent" -> Right Agent
    _ -> Left "Every API token must declare person or agent."
  delegatedOwner <- case (kind, entry.actsFor) of
    (_, Nothing) -> Right Nothing
    (Agent, Just raw) ->
      maybe (Left "An agent token's delegated owner must be a valid person reference.") (Right . Just) (parseSubjectRef raw)
    (Person, Just _) -> Left "Only agent tokens may name a delegated owner."
  pure (digest, Caller subject kind delegatedOwner entry.operator)

uniqueDigests :: [(ByteString, Caller)] -> Bool
uniqueDigests entries = Set.size (Set.fromList (map fst entries)) == length entries

consistentSubjects :: [(ByteString, Caller)] -> Bool
consistentSubjects entries =
  let identities = concatMap (claimKind . snd) entries
      allKinds = Map.fromListWith Set.union [(subject, Set.singleton kind) | (subject, kind) <- identities]
   in all ((== 1) . Set.size) allKinds
  where
    claimKind caller = (caller.subject, caller.kind) : [(owner, Person) | Just owner <- [caller.delegatedOwner]]

authenticateBearer :: TokenDirectory -> ByteString -> Maybe Caller
authenticateBearer (TokenDirectory entries) header = do
  [scheme, token] <- pure (Ascii.words header)
  guard (CaseInsensitive.mk scheme == "Bearer")
  let presented = Bytes.convert (hash token :: Digest SHA256) :: ByteString
  pureMatch presented
  where
    pureMatch presented = foldl' (match presented) Nothing entries
    match presented found (digest, caller)
      | Bytes.constEq presented digest = Just caller
      | otherwise = found
