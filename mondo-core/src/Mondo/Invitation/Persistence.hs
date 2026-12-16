module Mondo.Invitation.Persistence
  ( InvitationRow (..),
    InvitationState (..),
    invitationStateText,
    MemberReceipt (..),
    InvitationDisposition (..),
    findInvitation,
    lockInvitation,
    findSubjectInvitation,
    findRecipientInvitation,
    lookupMember,
    recordMember,
    databaseNow,
    applyInvitationAuthority,
    revokeActiveLink,
    activeLinkMatches,
    resolveActiveLink,
    linkExpiry,
    invitationInstrumentTitle,
    outstandingAfter,
  )
where

import Data.Functor.Contravariant ((>$<))
import Data.Text (Text)
import Data.Time (UTCTime)
import Hasql.Decoders qualified as Decode
import Hasql.Encoders qualified as Encode
import Hasql.Statement (preparable)
import Hasql.Transaction qualified as Tx
import Mondo.Generated.Nominals
import Mondo.Instrument.Identity (parseIdentityPolicy)
import Mondo.Invitation.Generated.Domain
import Mondo.Invitation.Types
import Mondo.Subject (SubjectRef, parseSubjectRef, subjectRefText)
import Numeric.Natural (Natural)

data InvitationState = Issued | Declined | Revoked | Expired
  deriving stock (Eq, Show)

invitationStateText :: InvitationState -> Text
invitationStateText = \case
  Issued -> "issued"
  Declined -> "declined"
  Revoked -> "revoked"
  Expired -> "expired"

data InvitationRow = InvitationRow
  { invitationId :: !InvitationId,
    instrumentId :: !InstrumentId,
    revisionNumber :: !Natural,
    identityPolicy :: !IdentityPolicy,
    voluntary :: !Bool,
    subject :: !(Maybe SubjectRef),
    subjectKind :: !(Maybe SubjectKind),
    state :: !InvitationState,
    deadline :: !(Maybe UTCTime),
    lastLinkNumber :: !Natural,
    createdAt :: !UTCTime
  }
  deriving stock (Eq, Show)

data InvitationDisposition = Created | Existing
  deriving stock (Eq, Show)

data MemberReceipt = MemberReceipt
  { invitationId :: !InvitationId,
    disposition :: !InvitationDisposition,
    linkNumber :: !(Maybe Natural)
  }
  deriving stock (Eq, Show)

findInvitation :: InvitationId -> Tx.Transaction (Maybe InvitationRow)
findInvitation = queryById ""

lockInvitation :: InvitationId -> Tx.Transaction (Maybe InvitationRow)
lockInvitation = queryById " FOR UPDATE"

queryById :: Text -> InvitationId -> Tx.Transaction (Maybe InvitationRow)
queryById lock invitation =
  Tx.statement invitation $
    preparable (invitationSelect <> " WHERE invitation_id = $1" <> lock) invitationParam (Decode.rowMaybe invitationRow)

findSubjectInvitation :: InstrumentId -> (SubjectKind, SubjectRef) -> Tx.Transaction (Maybe InvitationRow)
findSubjectInvitation instrument (kind, subject) =
  Tx.statement (instrument, kind, subject) $
    preparable
      (invitationSelect <> " WHERE instrument_id=$1 AND subject_kind=$2 AND subject_ref=$3 FOR SHARE")
      (((\(value, _, _) -> value) >$< instrumentParam) <> ((\(_, value, _) -> subjectKindText value) >$< textParam) <> ((\(_, _, value) -> subjectRefText value) >$< textParam))
      (Decode.rowMaybe invitationRow)

findRecipientInvitation :: InstrumentId -> Text -> Tx.Transaction (Maybe InvitationRow)
findRecipientInvitation instrument recipient =
  Tx.statement (instrument, recipient) $
    preparable
      (invitationSelect <> " WHERE instrument_id=$1 AND recipient_ref=$2 FOR SHARE")
      ((fst >$< instrumentParam) <> (snd >$< textParam))
      (Decode.rowMaybe invitationRow)

invitationSelect :: Text
invitationSelect = "SELECT invitation_id, instrument_id, revision, identity_policy, voluntary, subject_ref, subject_kind, state, deadline, last_link_number, created_at FROM mondo.invitation_identity"

invitationRow :: Decode.Row InvitationRow
invitationRow =
  InvitationRow
    <$> column (Decode.refine parseInvitationId Decode.text)
    <*> column (Decode.refine parseInstrumentId Decode.text)
    <*> column naturalValue
    <*> column (Decode.refine (fromMaybeField "identity policy" . parseIdentityPolicy) Decode.text)
    <*> column Decode.bool
    <*> Decode.column (Decode.nullable (Decode.refine (fromMaybeField "subject" . parseSubjectRef) Decode.text))
    <*> Decode.column (Decode.nullable (Decode.refine (fromMaybeField "subject kind" . parseSubjectKind) Decode.text))
    <*> column (Decode.refine parseState Decode.text)
    <*> Decode.column (Decode.nullable Decode.timestamptz)
    <*> column naturalValue
    <*> column Decode.timestamptz
  where
    parseState = \case
      "issued" -> Right Issued
      "declined" -> Right Declined
      "revoked" -> Right Revoked
      "expired" -> Right Expired
      _ -> Left "Invalid invitation state"

lookupMember :: CommandId -> Int -> Tx.Transaction (Maybe MemberReceipt)
lookupMember parent position =
  Tx.statement (parent, position) $
    preparable
      "SELECT invitation_id, disposition, link_number FROM mondo.invitation_receipt_members WHERE parent_command_id=$1 AND member_position=$2"
      ((fst >$< commandParam) <> ((fromIntegral . snd) >$< Encode.param (Encode.nonNullable Encode.int4)))
      ( Decode.rowMaybe $
          MemberReceipt
            <$> column (Decode.refine parseInvitationId Decode.text)
            <*> column (Decode.refine parseDisposition Decode.text)
            <*> Decode.column (Decode.nullable naturalValue)
      )
  where
    parseDisposition = \case
      "created" -> Right Created
      "existing" -> Right Existing
      _ -> Left "Invalid invitation receipt disposition"

recordMember :: CommandId -> Int -> MemberReceipt -> Tx.Transaction ()
recordMember parent position member =
  Tx.statement (parent, position, member) $
    preparable
      "INSERT INTO mondo.invitation_receipt_members (parent_command_id, member_position, invitation_id, disposition, link_number) VALUES ($1,$2,$3,$4,$5)"
      ( ((\(value, _, _) -> value) >$< commandParam)
          <> ((\(_, value, _) -> fromIntegral value) >$< Encode.param (Encode.nonNullable Encode.int4))
          <> ((\(_, _, value) -> value.invitationId) >$< invitationParam)
          <> ((\(_, _, value) -> dispositionText value.disposition) >$< textParam)
          <> ((\(_, _, value) -> fromIntegral <$> value.linkNumber) >$< Encode.param (Encode.nullable Encode.int8))
      )
      Decode.noResult
  where
    dispositionText Created = "created"
    dispositionText Existing = "existing"

databaseNow :: Tx.Transaction UTCTime
databaseNow = Tx.statement () (preparable "SELECT clock_timestamp()" Encode.noParams (Decode.singleRow (column Decode.timestamptz)))

applyInvitationAuthority :: InvitationEvent -> Tx.Transaction ()
applyInvitationAuthority = \case
  SubjectInvited event ->
    insertInvitation $
      InvitationInsert
        event.invitationId
        event.instrumentId
        event.revisionNumber
        event.identityPolicy
        event.voluntary
        (Just event.subject)
        (Just event.subjectKind)
        Nothing
        (deadlineTime event.deadline)
        0
        event.changedAt
  LinkHolderInvited event -> do
    insertInvitation $
      InvitationInsert
        event.invitationId
        event.instrumentId
        event.revisionNumber
        event.identityPolicy
        event.voluntary
        Nothing
        Nothing
        event.recipientReference.recipientText
        (deadlineTime event.deadline)
        event.linkNumber
        event.changedAt
    insertLink event.invitationId event.linkNumber event.digest event.linkExpiresAt
  LinkIssued event -> do
    revokeActiveLink event.invitationId Nothing event.changedAt
    insertLink event.invitationId event.linkNumber event.digest event.linkExpiresAt
    Tx.statement event $
      preparable
        "UPDATE mondo.invitation_identity SET last_link_number=$2, updated_at=$3 WHERE invitation_id=$1"
        (((.invitationId) >$< invitationParam) <> ((.linkNumber) >$< naturalParam) <> ((.changedAt) >$< timeParam))
        Decode.noResult
  LinkRevoked event -> revokeActiveLink event.invitationId (Just event.linkNumber) event.changedAt
  InvitationRevoked event -> finish event.invitationId Revoked event.changedAt
  InvitationDeclined event -> finish event.invitationId Declined event.changedAt
  InvitationExpired event -> finish event.invitationId Expired event.changedAt
  InvitationExpiredOnClose event -> finish event.invitationId Expired event.changedAt
  InvitationDeadlineExtended event ->
    Tx.statement event $
      preparable
        "UPDATE mondo.invitation_identity SET deadline=$2, updated_at=$3 WHERE invitation_id=$1"
        (((.invitationId) >$< invitationParam) <> ((deadlineTime . (.deadline)) >$< optionalTimeParam) <> ((.changedAt) >$< timeParam))
        Decode.noResult
  where
    finish invitation state at = do
      Tx.statement (invitation, state, at) $
        preparable
          "UPDATE mondo.invitation_identity SET state=$2, updated_at=$3 WHERE invitation_id=$1"
          (((\(value, _, _) -> value) >$< invitationParam) <> ((\(_, value, _) -> invitationStateText value) >$< textParam) <> ((\(_, _, value) -> value) >$< timeParam))
          Decode.noResult
      revokeActiveLink invitation Nothing at

data InvitationInsert = InvitationInsert
  { invitation :: !InvitationId,
    instrument :: !InstrumentId,
    revision :: !Natural,
    policy :: !IdentityPolicy,
    voluntary :: !Bool,
    subject :: !(Maybe SubjectRef),
    kind :: !(Maybe SubjectKind),
    recipient :: !(Maybe Text),
    deadline :: !(Maybe UTCTime),
    linkNumber :: !Natural,
    at :: !UTCTime
  }

insertInvitation :: InvitationInsert -> Tx.Transaction ()
insertInvitation new =
  Tx.statement new $
    preparable
      "INSERT INTO mondo.invitation_identity (invitation_id, instrument_id, revision, identity_policy, voluntary, subject_ref, subject_kind, recipient_ref, deadline, last_link_number, state, created_at, updated_at) VALUES ($1,$2,$3,$4,$5,$6,$7,$8,$9,$10,'issued',$11,$11)"
      ( ((.invitation) >$< invitationParam)
          <> ((.instrument) >$< instrumentParam)
          <> ((.revision) >$< naturalParam)
          <> ((identityPolicyText . (.policy)) >$< textParam)
          <> ((.voluntary) >$< Encode.param (Encode.nonNullable Encode.bool))
          <> ((fmap subjectRefText . (.subject)) >$< optionalTextParam)
          <> ((fmap subjectKindText . (.kind)) >$< optionalTextParam)
          <> ((.recipient) >$< optionalTextParam)
          <> ((.deadline) >$< optionalTimeParam)
          <> ((.linkNumber) >$< naturalParam)
          <> ((.at) >$< timeParam)
      )
      Decode.noResult

insertLink :: InvitationId -> Natural -> LinkDigest -> UTCTime -> Tx.Transaction ()
insertLink invitation number digest expires =
  Tx.statement (invitation, number, digest, expires) $
    preparable
      "INSERT INTO mondo.invitation_links (invitation_id,link_number,digest,expires_at) VALUES ($1,$2,$3,$4)"
      (((\(value, _, _, _) -> value) >$< invitationParam) <> ((\(_, value, _, _) -> value) >$< naturalParam) <> ((\(_, _, value, _) -> value) >$< digestParam) <> ((\(_, _, _, value) -> value) >$< timeParam))
      Decode.noResult

revokeActiveLink :: InvitationId -> Maybe Natural -> UTCTime -> Tx.Transaction ()
revokeActiveLink invitation number at =
  Tx.statement (invitation, number, at) $
    preparable
      "UPDATE mondo.invitation_links SET revoked_at=$3 WHERE invitation_id=$1 AND ($2::bigint IS NULL OR link_number=$2) AND revoked_at IS NULL"
      (((\(value, _, _) -> value) >$< invitationParam) <> ((\(_, value, _) -> fromIntegral <$> value) >$< Encode.param (Encode.nullable Encode.int8)) <> ((\(_, _, value) -> value) >$< timeParam))
      Decode.noResult

activeLinkMatches :: InvitationId -> Natural -> LinkDigest -> Tx.Transaction Bool
activeLinkMatches invitation number digest =
  Tx.statement (invitation, number, digest) $
    preparable
      "SELECT EXISTS (SELECT 1 FROM mondo.invitation_links WHERE invitation_id=$1 AND link_number=$2 AND digest=$3 AND revoked_at IS NULL AND expires_at > clock_timestamp())"
      (((\(value, _, _) -> value) >$< invitationParam) <> ((\(_, value, _) -> value) >$< naturalParam) <> ((\(_, _, value) -> value) >$< digestParam))
      (Decode.singleRow (column Decode.bool))

resolveActiveLink :: LinkDigest -> Tx.Transaction (Maybe (InvitationRow, Natural))
resolveActiveLink digest = do
  found <-
    Tx.statement digest $
      preparable
        "SELECT invitation_id, link_number FROM mondo.invitation_links WHERE digest=$1 AND revoked_at IS NULL AND expires_at > clock_timestamp()"
        digestParam
        (Decode.rowMaybe ((,) <$> column (Decode.refine parseInvitationId Decode.text) <*> column naturalValue))
  case found of
    Nothing -> pure Nothing
    Just (invitation, number) -> do
      row <- findInvitation invitation
      pure $ do
        matching <- row
        if matching.state == Issued && matching.lastLinkNumber == number then Just (matching, number) else Nothing

linkExpiry :: InvitationId -> Natural -> Tx.Transaction (Maybe UTCTime)
linkExpiry invitation number =
  Tx.statement (invitation, number) $
    preparable
      "SELECT expires_at FROM mondo.invitation_links WHERE invitation_id=$1 AND link_number=$2"
      ((fst >$< invitationParam) <> (snd >$< naturalParam))
      (Decode.rowMaybe (column Decode.timestamptz))

invitationInstrumentTitle :: InstrumentId -> Tx.Transaction (Maybe Text)
invitationInstrumentTitle instrument =
  Tx.statement instrument $
    preparable
      "SELECT title FROM mondo.instruments WHERE instrument_id=$1"
      instrumentParam
      (Decode.rowMaybe (column Decode.text))

outstandingAfter :: InstrumentId -> Maybe InvitationId -> Tx.Transaction [InvitationId]
outstandingAfter instrument after =
  Tx.statement (instrument, after) $
    preparable
      "SELECT invitation_id FROM mondo.invitation_identity WHERE instrument_id=$1 AND state='issued' AND ($2::text IS NULL OR invitation_id > $2) ORDER BY invitation_id LIMIT 100"
      ((fst >$< instrumentParam) <> ((fmap invitationIdText . snd) >$< optionalTextParam))
      (Decode.rowList (column (Decode.refine parseInvitationId Decode.text)))

invitationParam :: Encode.Params InvitationId
invitationParam = invitationIdText >$< textParam

instrumentParam :: Encode.Params InstrumentId
instrumentParam = instrumentIdText >$< textParam

commandParam :: Encode.Params CommandId
commandParam = commandIdText >$< textParam

textParam :: Encode.Params Text
textParam = Encode.param (Encode.nonNullable Encode.text)

optionalTextParam :: Encode.Params (Maybe Text)
optionalTextParam = Encode.param (Encode.nullable Encode.text)

naturalParam :: Encode.Params Natural
naturalParam = fromIntegral >$< Encode.param (Encode.nonNullable Encode.int8)

naturalValue :: Decode.Value Natural
naturalValue = fromIntegral <$> Decode.int8

timeParam :: Encode.Params UTCTime
timeParam = Encode.param (Encode.nonNullable Encode.timestamptz)

optionalTimeParam :: Encode.Params (Maybe UTCTime)
optionalTimeParam = Encode.param (Encode.nullable Encode.timestamptz)

digestParam :: Encode.Params LinkDigest
digestParam = (.digestBytes) >$< Encode.param (Encode.nonNullable Encode.bytea)

column :: Decode.Value a -> Decode.Row a
column = Decode.column . Decode.nonNullable

fromMaybeField :: Text -> Maybe a -> Either Text a
fromMaybeField label = maybe (Left ("Invalid " <> label)) Right

parseSubjectKind :: Text -> Maybe SubjectKind
parseSubjectKind = \case
  "person" -> Just Person
  "agent" -> Just Agent
  _ -> Nothing
