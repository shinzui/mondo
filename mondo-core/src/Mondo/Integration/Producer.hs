module Mondo.Integration.Producer
  ( PendingInstrumentFact,
    prepareInstrumentFact,
    enqueueInstrumentFact,
    publicFact,
    parsePublicFact,
    loadDelivery,
    removeFinishedDeliveries,
  )
where

import Data.Aeson (Value (..), encode, object, (.=))
import Data.Aeson.KeyMap qualified as Keys
import Data.ByteString (ByteString)
import Data.ByteString.Lazy qualified as Lazy
import Data.Functor.Contravariant ((>$<))
import Data.KindID.V7 qualified as KindId
import Data.Text (Text)
import Data.Text qualified as Text
import Data.Time (UTCTime)
import Data.Time.Format.ISO8601 (iso8601Show)
import Hasql.Decoders qualified as Decode
import Hasql.Encoders qualified as Encode
import Hasql.Statement (preparable)
import Hasql.Transaction qualified as Tx
import Keiro.Integration.Event (IntegrationContentType (ApplicationJson), IntegrationEvent (..), TraceContext)
import Keiro.Outbox (enqueueIntegrationEventTx)
import Keiro.Outbox.Types (OutboxId (..))
import Keiro.Telemetry (traceContextFromCurrentSpan)
import Mondo.Generated.Nominals (DeliveryId, deliveryIdText, parseDeliveryId)
import Mondo.Instrument.Event
import Mondo.Instrument.Identity (InstrumentId, instrumentIdText)
import Mondo.Instrument.Persistence (InstrumentAuthority (..), loadAuthority)
import Mondo.Mondo.Generated.Contract qualified as Contract
import Mondo.Subject (SubjectRef, subjectRefText)

data FactKind = Published !Int | Opened | Closed

data PendingInstrumentFact = PendingInstrumentFact
  { delivery :: !DeliveryId,
    outboxId :: !OutboxId,
    actor :: !SubjectRef,
    at :: !UTCTime,
    instrument :: !InstrumentId,
    kind :: !FactKind,
    trace :: !(Maybe TraceContext)
  }

prepareInstrumentFact :: InstrumentCommand -> IO (Either Text (Maybe PendingInstrumentFact))
prepareInstrumentFact command = case command of
  PublishRevision published -> fmap Just <$> prepare (Published (fromIntegral published.revisionNumber)) published.publishedBy published.changedAt
  OpenInstrument opened -> fmap Just <$> prepare Opened opened.actor opened.changedAt
  CloseInstrument closed -> fmap Just <$> prepare Closed closed.actor closed.changedAt
  _ -> pure (Right Nothing)
  where
    -- The generated ID is allocated once per command attempt, outside the SQL
    -- transaction. The caller's receipt elects only one durable attempt.
    prepare kind actor at = do
      allocated <- KindId.genKindID @"delivery"
      trace <- traceContextFromCurrentSpan
      pure $
        (\delivery -> PendingInstrumentFact delivery (OutboxId (KindId.getUUID allocated)) actor at (fst (instrumentCommandIdentity command)) kind trace)
          <$> parseDeliveryId (KindId.toText allocated)

enqueueInstrumentFact :: PendingInstrumentFact -> Tx.Transaction Bool
enqueueInstrumentFact fact = do
  authority <- loadAuthority fact.instrument
  case authority of
    Nothing -> pure False
    Just live -> do
      let actor = subjectRefText fact.actor
          occurredAt = Text.pack (iso8601Show fact.at)
          revision = fromIntegral live.currentRevision
          payload = case fact.kind of
            Published number -> Contract.RevisionPublished (Contract.RevisionPublishedData fact.delivery occurredAt fact.instrument number actor)
            Opened -> Contract.InstrumentOpened (Contract.InstrumentOpenedData fact.delivery occurredAt fact.instrument revision actor)
            Closed -> Contract.InstrumentClosed (Contract.InstrumentClosedData fact.delivery occurredAt fact.instrument revision actor)
          body = Lazy.toStrict (encode (publicFact payload))
          delivery = deliveryIdText fact.delivery
      Tx.statement (fact, body) $
        preparable
          "INSERT INTO mondo.fact_deliveries (outbox_id, delivery_id, instrument_id, actor_subject, body, created_at) VALUES ($1,$2,$3,$4,$5,$6)"
          ( ((unOutboxId . (.outboxId) . fst) >$< Encode.param (Encode.nonNullable Encode.uuid))
              <> ((deliveryIdText . (.delivery) . fst) >$< textParam)
              <> ((instrumentIdText . (.instrument) . fst) >$< textParam)
              <> ((subjectRefText . (.actor) . fst) >$< textParam)
              <> (snd >$< Encode.param (Encode.nonNullable Encode.bytea))
              <> (((.at) . fst) >$< Encode.param (Encode.nonNullable Encode.timestamptz))
          )
          Decode.noResult
      enqueueIntegrationEventTx fact.outboxId $
        IntegrationEvent
          { messageId = delivery,
            source = "mondo",
            destination = Contract.mondoEventsTopic,
            key = Nothing,
            eventType = "fact.delivery",
            schemaVersion = 1,
            contentType = ApplicationJson,
            schemaReference = Nothing,
            sourceEventId = Nothing,
            sourceGlobalPosition = Nothing,
            payloadBytes = Lazy.toStrict (encode (object ["deliveryId" .= delivery])),
            occurredAt = fact.at,
            causationId = Nothing,
            correlationId = Nothing,
            traceContext = fact.trace,
            attributes = Nothing
          }
      pure True

publicFact :: Contract.MondoPayload -> Value
publicFact payload =
  case Contract.encodeMondoPayload payload of
    Object fields -> Object (Keys.insert "schemaVersion" (Number 1) (Keys.insert "type" (String (wireKind payload)) (Keys.delete "eventKind" fields)))
    other -> other

parsePublicFact :: Value -> Either Text Contract.MondoPayload
parsePublicFact (Object fields) =
  case (Keys.lookup "schemaVersion" fields, Keys.lookup "type" fields) of
    (Just (Number 1), Just (String kind)) -> do
      generated <- case kind of
        "revision.published" -> Right "RevisionPublished"
        "instrument.opened" -> Right "InstrumentOpened"
        "instrument.closed" -> Right "InstrumentClosed"
        _ -> Left "Unknown Mondo fact type."
      Contract.parseMondoPayload (Object (Keys.insert "eventKind" (String generated) fields))
    _ -> Left "Invalid Mondo fact envelope."
parsePublicFact _ = Left "Invalid Mondo fact envelope."

wireKind :: Contract.MondoPayload -> Text
wireKind = \case
  Contract.RevisionPublished {} -> "revision.published"
  Contract.InstrumentOpened {} -> "instrument.opened"
  Contract.InstrumentClosed {} -> "instrument.closed"

loadDelivery :: OutboxId -> Tx.Transaction (Maybe (Text, ByteString))
loadDelivery outboxId =
  Tx.statement outboxId $
    preparable
      "SELECT delivery_id, body FROM mondo.fact_deliveries WHERE outbox_id = $1"
      (unOutboxId >$< Encode.param (Encode.nonNullable Encode.uuid))
      (Decode.rowMaybe ((,) <$> Decode.column (Decode.nonNullable Decode.text) <*> Decode.column (Decode.nonNullable Decode.bytea)))

removeFinishedDeliveries :: Tx.Transaction ()
removeFinishedDeliveries =
  Tx.statement () $
    preparable
      "DELETE FROM mondo.fact_deliveries WHERE outbox_id IN (SELECT delivery.outbox_id FROM mondo.fact_deliveries delivery JOIN keiro.keiro_outbox outbox USING (outbox_id) WHERE outbox.status IN ('sent', 'rejected') ORDER BY delivery.created_at LIMIT 1000)"
      Encode.noParams
      Decode.noResult

textParam :: Encode.Params Text
textParam = Encode.param (Encode.nonNullable Encode.text)
