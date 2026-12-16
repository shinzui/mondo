module Mondo.ProjectionCatalog.ProjectionCatalogHoles
  ( applyInstrumentStateWriterLive,
    applyInstrumentStateWriterReplay,
    applyInstrumentWriterLive,
    instrumentWriterIdempotencyKey,
    applyInstrumentWriterReplay,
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
import Mondo.Generated.Nominals (commandIdText, identityPolicyText, instrumentIdText)
import Mondo.Instrument.Event
import Mondo.Instrument.Title (instrumentTitleText)
import Mondo.Subject (subjectKindText, subjectRefText)

applyInstrumentStateWriterLive :: InstrumentEvent -> RecordedEvent -> Tx.Transaction ()
applyInstrumentStateWriterLive event@(InstrumentCreated created) recorded = do
  applyInstrumentStateWriterReplay event recorded
  let GlobalPosition position = recorded.globalPosition
  Tx.statement (commandIdText created.commandId, position) $
    preparable
      "UPDATE mondo.command_receipts SET committed_position = $2 WHERE command_id = $1"
      ((fst >$< textParam) <> (snd >$< Encode.param (Encode.nonNullable Encode.int8)))
      Decode.noResult

applyInstrumentStateWriterReplay :: InstrumentEvent -> RecordedEvent -> Tx.Transaction ()
applyInstrumentStateWriterReplay event _ = case validateStoredInstrumentEvent event of
  Left _ -> rejectStoredEvent
  Right (InstrumentCreated created) ->
    Tx.statement created $
      preparable
        "INSERT INTO mondo.instrument_state (instrument_id, owner_subject, identity_policy) VALUES ($1,$2,$3) ON CONFLICT (instrument_id) DO NOTHING"
        ( ((instrumentIdText . (.instrumentId)) >$< textParam)
            <> ((subjectRefText . (.owner)) >$< textParam)
            <> ((identityPolicyText . (.identityPolicy)) >$< textParam)
        )
        Decode.noResult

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

textParam :: Encode.Params Text
textParam = Encode.param (Encode.nonNullable Encode.text)

rejectStoredEvent :: Tx.Transaction ()
rejectStoredEvent = Tx.sql "DO $$ BEGIN RAISE EXCEPTION 'Invalid stored Instrument event'; END $$"
