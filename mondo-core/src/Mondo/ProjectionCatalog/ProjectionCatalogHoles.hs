module Mondo.ProjectionCatalog.ProjectionCatalogHoles
  ( applyInstrumentStateWriterLive,
    applyInstrumentStateWriterReplay,
    applyInstrumentWriterLive,
    instrumentWriterIdempotencyKey,
    applyInstrumentWriterReplay,
    applyInvitationAuthorityWriterLive,
    applyInvitationAuthorityWriterReplay,
    applyInvitationViewWriterLive,
    applyInvitationViewWriterReplay,
    invitationViewWriterIdempotencyKey,
    applyResponseAuthorityWriterLive,
    applyResponseAuthorityWriterReplay,
    applyResponseViewWriterLive,
    applyResponseViewWriterReplay,
    responseViewWriterIdempotencyKey,
  )
where

import Data.Functor.Contravariant ((>$<))
import Data.Text (Text)
import Hasql.Decoders qualified as Decode
import Hasql.Encoders qualified as Encode
import Hasql.Statement (preparable)
import Hasql.Transaction qualified as Tx
import Keiro.Codec (Codec (..))
import Kiroku.Store.Types (EventId, GlobalPosition (..), RecordedEvent (..))
import Mondo.Generated.Nominals (commandIdText, identityPolicyText, instrumentIdText, invitationIdText, responseIdText)
import Mondo.Instrument.Event
import Mondo.Instrument.Generated.Domain
import Mondo.Instrument.Persistence (applyInstrumentAuthority)
import Mondo.Instrument.Title (instrumentTitleText)
import Mondo.Invitation.Generated.Codec (invitationCodec)
import Mondo.Invitation.Generated.Domain (InvitationEvent)
import Mondo.Invitation.Generated.Domain qualified as Invitation
import Mondo.Invitation.Persistence (applyInvitationAuthority)
import Mondo.InvitationView.ReadModelHoles (applyInvitationView)
import Mondo.Removal.Fence (projectLiveTarget)
import Mondo.Removal.Timer (scheduleResponseRetention)
import Mondo.Response.Generated.Codec (responseCodec)
import Mondo.Response.Generated.Domain (ResponseEvent)
import Mondo.Response.Generated.Domain qualified as Response
import Mondo.Response.Reservation (applyResponseState)
import Mondo.ResponseView.ReadModelHoles (applyResponseView)
import Mondo.Subject (subjectKindText, subjectRefText)

applyInstrumentStateWriterLive :: InstrumentEvent -> RecordedEvent -> Tx.Transaction ()
applyInstrumentStateWriterLive event recorded = do
  applyInstrumentStateWriterReplay event recorded
  let GlobalPosition position = recorded.globalPosition
      (_, command) = instrumentEventIdentity event
  Tx.statement (commandIdText command, position) $
    preparable
      "UPDATE mondo.command_receipts SET committed_position = $2 WHERE command_id = $1"
      ((fst >$< textParam) <> (snd >$< Encode.param (Encode.nonNullable Encode.int8)))
      Decode.noResult

applyInstrumentStateWriterReplay :: InstrumentEvent -> RecordedEvent -> Tx.Transaction ()
applyInstrumentStateWriterReplay event _ = case validateStoredInstrumentEvent event of
  Left _ -> rejectStoredEvent
  Right validated -> applyInstrumentAuthority validated

applyInstrumentWriterLive :: RecordedEvent -> Tx.Transaction ()
applyInstrumentWriterLive recorded =
  case instrumentEventCodec.decode recorded.eventType recorded.payload of
    Left _ -> rejectStoredEvent
    Right event -> applyInstrumentWriterReplay event recorded

instrumentWriterIdempotencyKey :: RecordedEvent -> EventId
instrumentWriterIdempotencyKey = (.eventId)

applyInstrumentWriterReplay :: InstrumentEvent -> RecordedEvent -> Tx.Transaction ()
applyInstrumentWriterReplay event _ = case validateStoredInstrumentEvent event of
  Left _ -> rejectStoredEvent
  Right (InstrumentCreated created) ->
    Tx.statement created $
      preparable
        "INSERT INTO mondo.instruments (instrument_id, owner_subject, drafter_subject, drafter_kind, title, identity_policy, state, created_at) VALUES ($1,$2,$3,$4,$5,$6,'draft',$7) ON CONFLICT (instrument_id) DO NOTHING"
        ( ((instrumentIdText . (.instrumentId)) >$< textParam)
            <> ((subjectRefText . (.owner)) >$< textParam)
            <> ((subjectRefText . (.drafter)) >$< textParam)
            <> ((subjectKindText . (.drafterKind)) >$< textParam)
            <> ((instrumentTitleText . (.title)) >$< textParam)
            <> ((identityPolicyText . (.identityPolicy)) >$< textParam)
            <> ((.createdAt) >$< Encode.param (Encode.nonNullable Encode.timestamptz))
        )
        Decode.noResult
  Right (RevisionPublished revision) ->
    Tx.statement (revision.instrumentId, fromIntegral revision.revisionNumber) $
      preparable
        "UPDATE mondo.instruments SET current_revision=$2 WHERE instrument_id=$1"
        (((instrumentIdText . fst) >$< textParam) <> (snd >$< Encode.param (Encode.nonNullable Encode.int8)))
        Decode.noResult
  Right (InstrumentIdentityPolicyChanged policy) ->
    Tx.statement (policy.instrumentId, identityPolicyText policy.identityPolicy) $
      preparable
        "UPDATE mondo.instruments SET identity_policy=$2 WHERE instrument_id=$1"
        (((instrumentIdText . fst) >$< textParam) <> (snd >$< textParam))
        Decode.noResult
  Right (InstrumentOpened opened) -> updateState opened.instrumentId "open"
  Right (InstrumentClosed closed) -> updateState closed.instrumentId "closed"
  Right DraftReplaced {} -> pure ()
  Right InstrumentSettingsChanged {} -> pure ()
  Right InstrumentDeadlineSet {} -> pure ()
  Right PublicAccessSet {} -> pure ()
  where
    updateState instrument state =
      Tx.statement (instrument, state) $
        preparable
          "UPDATE mondo.instruments SET state=$2 WHERE instrument_id=$1"
          (((instrumentIdText . fst) >$< textParam) <> (snd >$< textParam))
          Decode.noResult

textParam :: Encode.Params Text
textParam = Encode.param (Encode.nonNullable Encode.text)

applyInvitationAuthorityWriterLive :: InvitationEvent -> RecordedEvent -> Tx.Transaction ()
applyInvitationAuthorityWriterLive event _ = applyInvitationAuthority event

applyInvitationAuthorityWriterReplay :: InvitationEvent -> RecordedEvent -> Tx.Transaction ()
applyInvitationAuthorityWriterReplay event recorded = projectLiveTarget (invitationTarget event) recorded (applyInvitationAuthority event)

rejectStoredEvent :: Tx.Transaction ()
rejectStoredEvent = Tx.sql "DO $$ BEGIN RAISE EXCEPTION 'Invalid stored Instrument event'; END $$"

applyInvitationViewWriterLive :: RecordedEvent -> Tx.Transaction ()
applyInvitationViewWriterLive recorded =
  case invitationCodec.decode recorded.eventType recorded.payload of
    Left _ -> Tx.sql "DO $$ BEGIN RAISE EXCEPTION 'Invalid stored Invitation event'; END $$"
    Right event -> applyInvitationViewWriterReplay event recorded

applyInvitationViewWriterReplay :: InvitationEvent -> RecordedEvent -> Tx.Transaction ()
applyInvitationViewWriterReplay event recorded = projectLiveTarget (invitationTarget event) recorded (applyInvitationView event)

invitationViewWriterIdempotencyKey :: RecordedEvent -> EventId
invitationViewWriterIdempotencyKey = (.eventId)

applyResponseAuthorityWriterLive :: ResponseEvent -> RecordedEvent -> Tx.Transaction ()
applyResponseAuthorityWriterLive event _ = do
  applyResponseState event
  case event of
    Response.ResponseOpened opened -> scheduleResponseRetention opened.responseId
    Response.ResponseSubmitted submitted -> scheduleResponseRetention submitted.responseId
    Response.VisitorResponseSubmitted submitted -> scheduleResponseRetention submitted.responseId
    Response.ResponseExpired expired -> scheduleResponseRetention expired.responseId
    _ -> pure ()

applyResponseAuthorityWriterReplay :: ResponseEvent -> RecordedEvent -> Tx.Transaction ()
applyResponseAuthorityWriterReplay event recorded = projectLiveTarget (responseTarget event) recorded (applyResponseState event)

applyResponseViewWriterLive :: RecordedEvent -> Tx.Transaction ()
applyResponseViewWriterLive recorded =
  case responseCodec.decode recorded.eventType recorded.payload of
    Left _ -> Tx.sql "DO $$ BEGIN RAISE EXCEPTION 'Invalid stored Response event'; END $$"
    Right event -> applyResponseViewWriterReplay event recorded

applyResponseViewWriterReplay :: ResponseEvent -> RecordedEvent -> Tx.Transaction ()
applyResponseViewWriterReplay event recorded = projectLiveTarget (responseTarget event) recorded (applyResponseView event)

responseViewWriterIdempotencyKey :: RecordedEvent -> EventId
responseViewWriterIdempotencyKey = (.eventId)

invitationTarget :: InvitationEvent -> Text
invitationTarget =
  invitationIdText . \case
    Invitation.SubjectInvited event -> event.invitationId
    Invitation.LinkHolderInvited event -> event.invitationId
    Invitation.LinkIssued event -> event.invitationId
    Invitation.LinkRevoked event -> event.invitationId
    Invitation.InvitationRevoked event -> event.invitationId
    Invitation.InvitationDeadlineExtended event -> event.invitationId
    Invitation.InvitationDeclined event -> event.invitationId
    Invitation.InvitationExpired event -> event.invitationId
    Invitation.InvitationExpiredOnClose event -> event.invitationId

responseTarget :: ResponseEvent -> Text
responseTarget =
  responseIdText . \case
    Response.ResponseOpened event -> event.responseId
    Response.AnswersSaved event -> event.responseId
    Response.ResponseSubmitted event -> event.responseId
    Response.VisitorResponseSubmitted event -> event.responseId
    Response.ResponseExpired event -> event.responseId
    Response.ResponseWithdrawn event -> event.responseId
