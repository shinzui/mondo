module Mondo.InvitationView.ReadModelHoles
  ( InvitationViewRow (..),
    InvitationViewQueryInput,
    InvitationViewQueryResult,
    invitationViewQuery,
    applyInvitationView,
  )
where

import Data.Functor.Contravariant ((>$<))
import Data.List.NonEmpty (NonEmpty (..))
import Data.Text (Text)
import Data.Time (UTCTime)
import Hasql.Decoders qualified as Decode
import Hasql.DynamicStatements.Snippet qualified as Snippet
import Hasql.Encoders qualified as Encode
import Hasql.Statement (preparable)
import Hasql.Transaction qualified as Tx
import Mondo.Generated.Nominals
import Mondo.Invitation.Generated.Domain
import Mondo.Invitation.Types (deadlineTime)
import Mondo.InvitationView.Generated.ReadModelTable (invitationViewQualifiedTable)
import Mondo.Response.Participation (Participation, participationOn)
import Mondo.Response.Reservation (parseResponseState)
import Mondo.Subject (SubjectRef, subjectRefText)
import Numeric.Natural (Natural)
import Relay.Pagination (Connection, CursorError, PageRequest)
import Relay.Pagination.Hasql (KeyColumn (..), SortDirection (..), SortSpec (..), paginate, textKey, timestamptzKey)

data InvitationViewRow = InvitationViewRow
  { invitationId :: !InvitationId,
    instrumentId :: !InstrumentId,
    title :: !Text,
    revision :: !Natural,
    state :: !Text,
    deadline :: !(Maybe UTCTime),
    issuedAt :: !UTCTime,
    endedAt :: !(Maybe UTCTime),
    participation :: !Participation
  }
  deriving stock (Eq, Show)

type InvitationViewQueryInput = (SubjectKind, SubjectRef, PageRequest)

type InvitationViewQueryResult = Either CursorError (Connection InvitationViewRow)

invitationViewQuery :: InvitationViewQueryInput -> Tx.Transaction InvitationViewQueryResult
invitationViewQuery (kind, subject, page) =
  traverse (Tx.statement ()) (paginate order page base invitationRow)
  where
    order =
      SortSpec $
        KeyColumn "issued_at" Desc (.issuedAt) timestamptzKey
          :| [KeyColumn "invitation_id" Desc (invitationIdText . (.invitationId)) textKey]
    base =
      "SELECT invitation.invitation_id, invitation.instrument_id, instrument.title, authority.revision, authority.state, authority.deadline, invitation.issued_at, "
        <> "CASE WHEN authority.state <> 'issued' THEN authority.updated_at END, reservation.invitation_id IS NOT NULL, response.state FROM "
        <> Snippet.sql invitationViewQualifiedTable
        <> " invitation JOIN mondo.invitation_identity authority ON invitation.invitation_id = authority.invitation_id "
        <> "JOIN mondo.instruments instrument ON instrument.instrument_id = invitation.instrument_id "
        <> "LEFT JOIN mondo.response_identity reservation ON reservation.invitation_id = authority.invitation_id "
        <> "LEFT JOIN mondo.response_state response ON response.response_id = reservation.response_id AND response.instrument_id = authority.instrument_id AND response.revision = authority.revision "
        <> "AND response.retention_due_at>transaction_timestamp() "
        <> "WHERE invitation.subject_kind = "
        <> Snippet.param (subjectKindText kind)
        <> " AND invitation.subject_ref = "
        <> Snippet.param (subjectRefText subject)

invitationRow :: Decode.Row InvitationViewRow
invitationRow =
  InvitationViewRow
    <$> column (Decode.refine parseInvitationId Decode.text)
    <*> column (Decode.refine parseInstrumentId Decode.text)
    <*> column Decode.text
    <*> (fromIntegral <$> column Decode.int8)
    <*> column Decode.text
    <*> Decode.column (Decode.nullable Decode.timestamptz)
    <*> column Decode.timestamptz
    <*> Decode.column (Decode.nullable Decode.timestamptz)
    <*> (participationOn <$> column Decode.bool <*> Decode.column (Decode.nullable (Decode.refine parseResponseState Decode.text)))
  where
    column = Decode.column . Decode.nonNullable

data ViewInsert = ViewInsert
  { invitation :: !InvitationId,
    instrument :: !InstrumentId,
    revision :: !Natural,
    subject :: !(Maybe SubjectRef),
    kind :: !(Maybe SubjectKind),
    deadline :: !(Maybe UTCTime),
    issued :: !UTCTime
  }

applyInvitationView :: InvitationEvent -> Tx.Transaction ()
applyInvitationView = \case
  SubjectInvited event ->
    insert $
      ViewInsert
        event.invitationId
        event.instrumentId
        event.revisionNumber
        (Just event.subject)
        (Just event.subjectKind)
        (deadlineTime event.deadline)
        event.changedAt
  LinkHolderInvited event ->
    insert $ ViewInsert event.invitationId event.instrumentId event.revisionNumber Nothing Nothing (deadlineTime event.deadline) event.changedAt
  InvitationRevoked event -> finish event.invitationId "revoked" event.changedAt
  InvitationDeclined event -> finish event.invitationId "declined" event.changedAt
  InvitationExpired event -> finish event.invitationId "expired" event.changedAt
  InvitationExpiredOnClose event -> finish event.invitationId "expired" event.changedAt
  InvitationDeadlineExtended event ->
    Tx.statement event $
      preparable
        ("UPDATE " <> invitationViewQualifiedTable <> " SET deadline=$2 WHERE invitation_id=$1")
        (((.invitationId) >$< idParam) <> ((deadlineTime . (.deadline)) >$< optionalTime))
        Decode.noResult
  LinkIssued _ -> pure ()
  LinkRevoked _ -> pure ()
  where
    insert event =
      Tx.statement event $
        preparable
          ("INSERT INTO " <> invitationViewQualifiedTable <> " (invitation_id,instrument_id,revision,subject_ref,subject_kind,deadline,issued_at,state) VALUES ($1,$2,$3,$4,$5,$6,$7,'issued') ON CONFLICT (invitation_id) DO NOTHING")
          ( ((.invitation) >$< idParam)
              <> ((instrumentIdText . (.instrument)) >$< textParam)
              <> ((fromIntegral . (.revision)) >$< Encode.param (Encode.nonNullable Encode.int8))
              <> ((fmap subjectRefText . (.subject)) >$< optionalText)
              <> ((fmap subjectKindText . (.kind)) >$< optionalText)
              <> ((.deadline) >$< optionalTime)
              <> ((.issued) >$< timeParam)
          )
          Decode.noResult

    finish invitation state at =
      Tx.statement (invitation, state, at) $
        preparable
          ("UPDATE " <> invitationViewQualifiedTable <> " SET state=$2,ended_at=$3 WHERE invitation_id=$1")
          (((\(value, _, _) -> value) >$< idParam) <> ((\(_, value, _) -> value) >$< textParam) <> ((\(_, _, value) -> value) >$< timeParam))
          Decode.noResult

    idParam = invitationIdText >$< textParam
    textParam = Encode.param (Encode.nonNullable Encode.text)
    optionalText = Encode.param (Encode.nullable Encode.text)
    timeParam = Encode.param (Encode.nonNullable Encode.timestamptz)
    optionalTime = Encode.param (Encode.nullable Encode.timestamptz)
