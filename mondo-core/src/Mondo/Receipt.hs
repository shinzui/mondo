{-# LANGUAGE PackageImports #-}

module Mondo.Receipt
  ( RequestKey,
    parseRequestKey,
    parseVisitorKey,
    VisitorKey (..),
    VisitorKeySource (..),
    VisitorLookupKey,
    makeVisitorLookupKey,
    visitorRequestKey,
    ReceiptKeyring,
    makeReceiptKeyring,
    ReceiptInput (..),
    ReceiptActor (..),
    ReceiptResult (..),
    ReceiptLookup (..),
    ClaimResult (..),
    lookupReceipt,
    lookupReceiptLocked,
    claimReceipt,
    expireReceipts,
  )
where

import Crypto.Hash (Digest, SHA256, hash)
import Crypto.MAC.HMAC (HMAC, hmac, hmacGetDigest)
import Data.ByteString (ByteString)
import Data.ByteString qualified as ByteString
import Data.Char (isAscii, isPrint)
import Data.Functor.Contravariant ((>$<))
import Data.List (find)
import Data.Text (Text)
import Data.Text qualified as Text
import Data.Text.Encoding qualified as Text
import Data.Time (NominalDiffTime)
import Hasql.Decoders qualified as Decode
import Hasql.Encoders qualified as Encode
import Hasql.Statement (preparable)
import Hasql.Transaction qualified as Tx
import Kiroku.Store.Types (GlobalPosition (..))
import Mondo.Generated.Nominals (CommandId, InstrumentId, InvitationId, commandIdText, instrumentIdText, invitationIdText, parseCommandId)
import Mondo.Subject (Caller (..), callerOwner, subjectKindText, subjectRefText)
import "ram" Data.ByteArray qualified as Bytes

newtype RequestKey = RequestKey Text
  deriving stock (Eq, Ord)

parseRequestKey :: Text -> Maybe RequestKey
parseRequestKey raw
  | not (Text.null raw) && Text.length raw <= 128 && Text.all (\c -> isAscii c && isPrint c) raw =
      Just (RequestKey raw)
  | otherwise = Nothing

requestKeyText :: RequestKey -> Text
requestKeyText (RequestKey value) = value

-- | A visitor's explicit key. It must be long enough that two visitors do
-- not choose the same one by accident.
parseVisitorKey :: Text -> Maybe RequestKey
parseVisitorKey raw = case parseRequestKey raw of
  Just key | Text.length raw >= 16 -> Just key
  _ -> Nothing

data VisitorKeySource = TokenNonce | ExplicitKey | DerivedKey
  deriving stock (Eq, Ord, Show)

-- | Where a visitor's key came from and its material. The material is never
-- stored: only a keyed digest of it is.
data VisitorKey = VisitorKey !VisitorKeySource !Text
  deriving stock (Eq, Ord)

instance Show VisitorKey where
  show (VisitorKey source _) = "VisitorKey " <> show source <> " <redacted>"

-- | The secret every process that accepts visitor writes shares, so that a
-- retry finds the same receipt whichever process receives it.
newtype VisitorLookupKey = VisitorLookupKey ByteString

makeVisitorLookupKey :: Text -> Maybe VisitorLookupKey
makeVisitorLookupKey secret
  | ByteString.length bytes >= 32 = Just (VisitorLookupKey bytes)
  | otherwise = Nothing
  where
    bytes = Text.encodeUtf8 secret

-- | HMAC-SHA256 over the length-framed instrument, key source and material.
visitorRequestKey :: VisitorLookupKey -> InstrumentId -> VisitorKey -> RequestKey
visitorRequestKey (VisitorLookupKey secret) instrument (VisitorKey source material) =
  RequestKey (Text.pack (show (hmacGetDigest (hmac secret encoded :: HMAC SHA256))))
  where
    encoded = ByteString.concat (map framed [instrumentIdText instrument, sourceText, material])
    sourceText = case source of
      TokenNonce -> "token"
      ExplicitKey -> "explicit"
      DerivedKey -> "derived"
    framed value =
      let bytes = Text.encodeUtf8 value
       in Text.encodeUtf8 (Text.pack (show (ByteString.length bytes)) <> ":") <> bytes

data ReceiptKey = ReceiptKey !Text !ByteString

data ReceiptKeyring = ReceiptKeyring !ReceiptKey ![ReceiptKey]

makeReceiptKeyring :: Text -> [Text] -> ReceiptKeyring
makeReceiptKeyring active previous = ReceiptKeyring (key active) (map key previous)
  where
    key secret =
      let bytes = Text.encodeUtf8 secret
       in ReceiptKey (Text.pack (show (hash bytes :: Digest SHA256))) bytes

-- | A visitor has no identity, so a visitor's receipt is scoped to the
-- instrument it was submitted to.
data ReceiptActor = BearerActor !Caller | LinkActor !InvitationId | ErasureActor !Caller | VisitorActor !InstrumentId

data ReceiptInput = ReceiptInput
  { actor :: !ReceiptActor,
    key :: !RequestKey,
    operation :: !Text,
    target :: !(Maybe Text),
    values :: ![Text]
  }

data ReceiptResult = ReceiptResult
  { resourceId :: !Text,
    commandId :: !CommandId,
    position :: !(Maybe GlobalPosition)
  }
  deriving stock (Eq, Show)

data ReceiptLookup
  = MissingReceipt
  | MatchingReceipt !ReceiptResult
  | MismatchedReceipt
  | ReceiptKeyUnavailable
  deriving stock (Eq, Show)

data ClaimResult = Claimed | ExistingReceipt
  deriving stock (Eq, Show)

data StoredReceipt = StoredReceipt !Bool !(Maybe Text) !(Maybe ByteString) !(Maybe ReceiptResult)

-- Length-prefix each canonical business field, including the delegated owner.
-- The keyring signs no IDs or timestamps minted by the server for the attempt.
fingerprint :: ReceiptKey -> ReceiptInput -> ByteString
fingerprint (ReceiptKey _ secret) input =
  Bytes.convert (hmacGetDigest (hmac secret encoded :: HMAC SHA256))
  where
    encoded = ByteString.concat (map framed fields)
    fields =
      [ input.operation,
        case input.actor of
          BearerActor caller -> subjectRefText (callerOwner caller)
          ErasureActor caller -> subjectRefText caller.subject
          LinkActor invitation -> invitationIdText invitation
          VisitorActor instrument -> instrumentIdText instrument,
        maybe "no-target" (const "target") input.target,
        maybe "" id input.target
      ]
        <> input.values
    framed value =
      let bytes = Text.encodeUtf8 value
          lengthPrefix = Text.encodeUtf8 (Text.pack (show (ByteString.length bytes)) <> ":")
       in lengthPrefix <> bytes

lookupReceipt :: ReceiptKeyring -> ReceiptInput -> Tx.Transaction ReceiptLookup
lookupReceipt = queryReceipt ""

lookupReceiptLocked :: ReceiptKeyring -> ReceiptInput -> Tx.Transaction ReceiptLookup
lookupReceiptLocked = queryReceipt " FOR UPDATE"

queryReceipt :: Text -> ReceiptKeyring -> ReceiptInput -> Tx.Transaction ReceiptLookup
queryReceipt lockingClause (ReceiptKeyring current previous) input = do
  found <-
    Tx.statement input $
      preparable
        ("SELECT suppressed, fingerprint_key_id, fingerprint, resource_id, command_id, committed_position FROM mondo.command_receipts WHERE actor_kind = $1 AND actor_subject = $2 AND request_key = $3 AND expires_at > statement_timestamp()" <> lockingClause)
        receiptScope
        ( Decode.rowMaybe $
            StoredReceipt
              <$> Decode.column (Decode.nonNullable Decode.bool)
              <*> Decode.column (Decode.nullable Decode.text)
              <*> Decode.column (Decode.nullable Decode.bytea)
              <*> ( (\resource command position -> ReceiptResult <$> resource <*> command <*> pure position)
                      <$> Decode.column (Decode.nullable Decode.text)
                      <*> Decode.column (Decode.nullable (Decode.refine parseCommandId Decode.text))
                      <*> Decode.column (Decode.nullable (GlobalPosition <$> Decode.int8))
                  )
        )
  -- A suppressed row may be a spent visitor key with no result left in it,
  -- so suppression is checked before anything else is read.
  pure $ case found of
    Nothing -> MissingReceipt
    Just (StoredReceipt True _ _ _) -> MismatchedReceipt
    Just (StoredReceipt False (Just keyId) (Just recorded) (Just result)) -> matching keyId recorded result
    Just (StoredReceipt False _ _ _) -> ReceiptKeyUnavailable
  where
    matching keyId recorded result =
      case find (\(ReceiptKey identifier _) -> identifier == keyId) (current : previous) of
        Just key
          | Bytes.constEq recorded (fingerprint key input) -> MatchingReceipt result
          | otherwise -> MismatchedReceipt
        Nothing -> ReceiptKeyUnavailable

-- A lost response can be reconstructed from this row only if the append
-- commits. A duplicate claim outside the expiry window wins atomically.
claimReceipt ::
  ReceiptKeyring ->
  NominalDiffTime ->
  ReceiptInput ->
  CommandId ->
  Text ->
  Tx.Transaction ClaimResult
claimReceipt (ReceiptKeyring active@(ReceiptKey keyId _) _) window input command resource = do
  let digest = fingerprint active input
  -- Removing an expired scope also removes its old member dependencies.
  Tx.statement input $
    preparable
      "DELETE FROM mondo.command_receipts WHERE actor_kind = $1 AND actor_subject = $2 AND request_key = $3 AND expires_at <= statement_timestamp()"
      receiptScope
      Decode.noResult
  count <-
    Tx.statement (input, keyId, digest, commandIdText command, resource, realToFrac window) $
      preparable
        "INSERT INTO mondo.command_receipts (actor_kind, actor_subject, request_key, operation, fingerprint_key_id, fingerprint, command_id, resource_id, expires_at) VALUES ($1,$2,$3,$4,$5,$6,$7,$8,statement_timestamp() + make_interval(secs => $9)) ON CONFLICT (actor_kind, actor_subject, request_key) DO NOTHING"
        ( ((\(v, _, _, _, _, _) -> v) >$< receiptScope)
            <> ((\(v, _, _, _, _, _) -> v.operation) >$< textParam)
            <> ((\(_, v, _, _, _, _) -> v) >$< textParam)
            <> ((\(_, _, v, _, _, _) -> v) >$< Encode.param (Encode.nonNullable Encode.bytea))
            <> ((\(_, _, _, v, _, _) -> v) >$< textParam)
            <> ((\(_, _, _, _, v, _) -> v) >$< textParam)
            <> ((\(_, _, _, _, _, v) -> v) >$< Encode.param (Encode.nonNullable Encode.float8))
        )
        Decode.rowsAffected
  pure (if count == 1 then Claimed else ExistingReceipt)

expireReceipts :: Tx.Transaction ()
expireReceipts =
  Tx.statement () $
    preparable
      "DELETE FROM mondo.command_receipts WHERE (actor_kind, actor_subject, request_key) IN (SELECT actor_kind, actor_subject, request_key FROM mondo.command_receipts WHERE expires_at <= statement_timestamp() ORDER BY expires_at LIMIT 1000 FOR UPDATE SKIP LOCKED)"
      Encode.noParams
      Decode.noResult

receiptScope :: Encode.Params ReceiptInput
receiptScope =
  ((fst . actorScope . (.actor)) >$< textParam)
    <> ((snd . actorScope . (.actor)) >$< textParam)
    <> ((requestKeyText . (.key)) >$< textParam)
  where
    actorScope = \case
      BearerActor caller -> (subjectKindText caller.kind, subjectRefText caller.subject)
      LinkActor invitation -> ("link", invitationIdText invitation)
      ErasureActor _ -> ("operator", "erasure")
      VisitorActor instrument -> ("visitor", instrumentIdText instrument)

textParam :: Encode.Params Text
textParam = Encode.param (Encode.nonNullable Encode.text)
