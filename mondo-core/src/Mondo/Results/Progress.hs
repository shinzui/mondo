module Mondo.Results.Progress
  ( InvitationProgress (..),
    instrumentProgress,
    instrumentInvitations,
  )
where

import Data.List.NonEmpty (NonEmpty (..))
import Data.Text (Text)
import Data.Time (UTCTime)
import Hasql.Decoders qualified as Decode
import Hasql.DynamicStatements.Snippet (Snippet)
import Hasql.DynamicStatements.Snippet qualified as Snippet
import Hasql.Transaction qualified as Tx
import Mondo.App.Config (AppConfig)
import Mondo.Instrument.Identity (InstrumentId, instrumentIdText)
import Mondo.Instrument.Persistence (InstrumentAuthority (..))
import Mondo.Invitation.Command (InvitationId, invitationIdText, parseInvitationId)
import Mondo.Response.Participation (Participation, participationOn)
import Mondo.Response.Reservation (parseResponseState)
import Mondo.Results.Policy
import Mondo.Results.Reader
import Mondo.Subject (Caller)
import Numeric.Natural (Natural)
import Relay.Pagination (Connection, PageRequest)
import Relay.Pagination.Hasql

data InvitationProgress = InvitationProgress
  { invitationId :: !InvitationId,
    revision :: !Natural,
    respondentKind :: !Text,
    subject :: !(Maybe Text),
    invitationState :: !Text,
    participation :: !Participation,
    issuedAt :: !UTCTime
  }
  deriving stock (Eq, Show)

instrumentProgress :: AppConfig -> Caller -> InstrumentId -> IO (Either ResultsError ProgressTotals)
instrumentProgress config caller instrument =
  readSnapshot config progressGroups $
    instrumentReader caller instrument $ \authority disclosure -> do
      (asked, started, submitted) <- countParticipation instrument
      visitors <- countVisitorSubmissions instrument
      pure (Right (progressTotals disclosure authority.voluntary asked started submitted visitors))

instrumentInvitations :: AppConfig -> Caller -> InstrumentId -> PageRequest -> IO (Either ResultsError (Connection InvitationProgress))
instrumentInvitations config caller instrument page =
  readSnapshot config progressGroups $
    instrumentReader caller instrument $ \authority disclosure -> do
      (asked, started, submitted) <- countParticipation instrument
      let visible = canListInvitations disclosure authority.voluntary asked started submitted
          filterRows
            | not visible = " WHERE false"
            | authority.voluntary = " WHERE response_state='submitted'"
            | otherwise = mempty
          base = "SELECT * FROM (" <> progressRows instrument <> ") selected" <> filterRows
          order = SortSpec (KeyColumn "issued_at" Desc (.issuedAt) timestamptzKey :| [KeyColumn "invitation_id" Desc (invitationIdText . (.invitationId)) textKey])
      scopedPage ("invitations/" <> instrumentIdText instrument) order page base invitationProgressRow

countParticipation :: InstrumentId -> Tx.Transaction (Natural, Natural, Natural)
countParticipation instrument =
  Tx.statement () $
    Snippet.toStatement
      ( "SELECT count(*),count(response_state),count(*) FILTER (WHERE response_state='submitted')"
          <> " FROM ("
          <> progressRows instrument
          <> ") counted"
      )
      (Decode.singleRow ((,,) <$> naturalColumn <*> naturalColumn <*> naturalColumn))

-- | Visitor responses read from the inline authority rows, so the total is
-- current even while the projection worker is paused.
countVisitorSubmissions :: InstrumentId -> Tx.Transaction Natural
countVisitorSubmissions instrument =
  Tx.statement () $
    Snippet.toStatement
      ( "SELECT count(*) FROM mondo.response_state WHERE visitor AND state='submitted'"
          <> " AND retention_due_at>transaction_timestamp() AND instrument_id="
          <> Snippet.param (instrumentIdText instrument)
      )
      (Decode.singleRow naturalColumn)

progressRows :: InstrumentId -> Snippet
progressRows instrument =
  "SELECT invited.invitation_id,invited.revision,coalesce(invited.subject_kind,'link-holder') AS respondent_kind,"
    <> " invited.subject_ref,invited.state,reservation.invitation_id IS NOT NULL AS reserved,live.state AS response_state,invited.created_at AS issued_at"
    <> " FROM mondo.invitation_identity invited"
    <> " LEFT JOIN mondo.response_identity reservation ON reservation.invitation_id=invited.invitation_id"
    <> " LEFT JOIN mondo.response_state live ON (live.response_id,live.instrument_id,live.revision)=(reservation.response_id,invited.instrument_id,invited.revision)"
    <> " AND live.retention_due_at>transaction_timestamp()"
    <> " WHERE invited.instrument_id="
    <> Snippet.param (instrumentIdText instrument)
    <> " AND invited.identity_policy='attributed'"

invitationProgressRow :: Decode.Row InvitationProgress
invitationProgressRow =
  InvitationProgress
    <$> requiredColumn (Decode.refine parseInvitationId Decode.text)
    <*> naturalColumn
    <*> requiredColumn Decode.text
    <*> optionalColumn Decode.text
    <*> requiredColumn Decode.text
    <*> (participationOn <$> requiredColumn Decode.bool <*> optionalColumn (Decode.refine parseResponseState Decode.text))
    <*> requiredColumn Decode.timestamptz
