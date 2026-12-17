module Mondo.Integration.Producer
  ( PendingInstrumentFact,
    prepareInstrumentFact,
    enqueueInstrumentFact,
    prepareInvitationFact,
    enqueueInvitationFact,
    prepareResponseSubmitted,
    prepareVisitorResponseSubmitted,
    prepareResponseWithdrawn,
    prepareIntakeLimitReached,
    publicFact,
    parsePublicFact,
    DeliveryAttempt (..),
    claimDelivery,
    finishDelivery,
    removeFinishedDeliveries,
  )
where

import Data.Aeson (Value (..), encode, object, (.=))
import Data.Aeson.KeyMap qualified as Keys
import Data.ByteString (ByteString)
import Data.ByteString.Lazy qualified as Lazy
import Data.Functor.Contravariant ((>$<))
import Data.Int (Int32)
import Data.KindID.V7 qualified as KindId
import Data.Text (Text)
import Data.Text qualified as Text
import Data.Time (Day, UTCTime)
import Data.Time.Format.ISO8601 (iso8601Show)
import Hasql.Decoders qualified as Decode
import Hasql.DynamicStatements.Snippet qualified as Sql
import Hasql.Encoders qualified as Encode
import Hasql.Statement (preparable)
import Hasql.Transaction qualified as Tx
import Keiro.Connection (qualifyTable)
import Keiro.Integration.Event (IntegrationContentType (ApplicationJson), IntegrationEvent (..), TraceContext)
import Keiro.Outbox (PublishOutcome (..), enqueueIntegrationEventTx)
import Keiro.Outbox.Types (OutboxId (..))
import Keiro.Schema (keiroSchema)
import Keiro.Telemetry (traceContextFromCurrentSpan)
import Mondo.Generated.Nominals (DeliveryId, InvitationId, RemovalId, ResponseId, deliveryIdText, invitationIdText, parseDeliveryId, removalIdText, responseIdText)
import Mondo.Instrument.Event
import Mondo.Instrument.Identity (IdentityPolicy (Attributed), InstrumentId, instrumentIdText)
import Mondo.Instrument.Persistence (InstrumentAuthority (..), loadAuthority)
import Mondo.Invitation.Generated.Domain qualified as Invitation
import Mondo.Invitation.Persistence qualified as Invitation
import Mondo.Invitation.Types (deadlineTime)
import Mondo.Mondo.Generated.Contract qualified as Contract
import Mondo.Response.Generated.Domain qualified as Response
import Mondo.Response.Identity (RespondentKind (..), ResponseSubject (..))
import Mondo.Subject (SubjectKind (..), SubjectRef, subjectKindText, subjectRefText)
import Numeric.Natural (Natural)

data DeliveryStamp = DeliveryStamp
  { delivery :: !DeliveryId,
    outboxId :: !OutboxId,
    at :: !UTCTime,
    trace :: !(Maybe TraceContext)
  }

data DeliveryOrigin = DeliveryOrigin
  { instrument :: !InstrumentId,
    actor :: !(Maybe SubjectRef),
    invitation :: !(Maybe InvitationId),
    recipient :: !(Maybe (SubjectKind, SubjectRef)),
    response :: !(Maybe ResponseId)
  }

data FactKind = Published !Int | Opened | Closed

data PendingInstrumentFact = PendingInstrumentFact
  { stamp :: !DeliveryStamp,
    actor :: !SubjectRef,
    instrument :: !InstrumentId,
    kind :: !FactKind
  }

prepareInstrumentFact :: InstrumentCommand -> IO (Either Text (Maybe PendingInstrumentFact))
prepareInstrumentFact command = case command of
  PublishRevision published -> fmap Just <$> prepare (Published (fromIntegral published.revisionNumber)) published.publishedBy published.changedAt
  OpenInstrument opened -> fmap Just <$> prepare Opened opened.actor opened.changedAt
  CloseInstrument closed -> fmap Just <$> prepare Closed closed.actor closed.changedAt
  _ -> pure (Right Nothing)
  where
    prepare kind actor at =
      fmap (\stamp -> PendingInstrumentFact stamp actor (fst (instrumentCommandIdentity command)) kind) <$> prepareStamp at True

prepareStamp :: UTCTime -> Bool -> IO (Either Text DeliveryStamp)
prepareStamp at propagateTrace = do
  allocated <- KindId.genKindID @"delivery"
  trace <- if propagateTrace then traceContextFromCurrentSpan else pure Nothing
  pure $
    (\delivery -> DeliveryStamp delivery (OutboxId (KindId.getUUID allocated)) at trace)
      <$> parseDeliveryId (KindId.toText allocated)

enqueueInstrumentFact :: PendingInstrumentFact -> Tx.Transaction Bool
enqueueInstrumentFact fact = do
  authority <- loadAuthority fact.instrument
  case authority of
    Nothing -> pure False
    Just live -> do
      let actor = subjectRefText fact.actor
          occurredAt = timeText fact.stamp.at
          revision = fromIntegral live.currentRevision
          delivery = fact.stamp.delivery
          payload = case fact.kind of
            Published number -> Contract.RevisionPublished (Contract.RevisionPublishedData delivery occurredAt fact.instrument number actor)
            Opened -> Contract.InstrumentOpened (Contract.InstrumentOpenedData delivery occurredAt fact.instrument revision actor)
            Closed -> Contract.InstrumentClosed (Contract.InstrumentClosedData delivery occurredAt fact.instrument revision actor)
      persistFact fact.stamp (DeliveryOrigin fact.instrument (Just fact.actor) Nothing Nothing Nothing) payload
      pure True

data InvitationFactKind = InvitationIssued | InvitationRevoked | InvitationExpired

data PendingInvitationFact = PendingInvitationFact !DeliveryStamp !InvitationFactKind !(Tx.Transaction (Maybe InvitationFactSource))

data InvitationFactSource = InvitationFactSource
  { invitation :: !InvitationId,
    instrument :: !InstrumentId,
    revision :: !Int,
    policy :: !IdentityPolicy,
    voluntary :: !Bool,
    deadline :: !(Maybe UTCTime),
    issuer :: !(Maybe SubjectRef),
    recipient :: !(Maybe (SubjectKind, SubjectRef))
  }

prepareInvitationFact :: Invitation.InvitationCommand -> IO (Either Text (Maybe PendingInvitationFact))
prepareInvitationFact = \case
  Invitation.InviteSubject payload ->
    let source =
          InvitationFactSource
            payload.invitationId
            payload.instrumentId
            (fromIntegral payload.revisionNumber)
            payload.identityPolicy
            payload.voluntary
            (deadlineTime payload.deadline)
            (Just payload.issuer)
            (Just (payload.subjectKind, payload.subject))
     in prepare payload.changedAt True InvitationIssued (pure (Just source))
  Invitation.InviteLinkHolder payload ->
    let source =
          InvitationFactSource
            payload.invitationId
            payload.instrumentId
            (fromIntegral payload.revisionNumber)
            payload.identityPolicy
            payload.voluntary
            (deadlineTime payload.deadline)
            (Just payload.issuer)
            Nothing
     in prepare payload.changedAt True InvitationIssued (pure (Just source))
  Invitation.RevokeInvitation payload ->
    prepare payload.changedAt True InvitationRevoked (lookupSource payload.invitationId (Just payload.issuer))
  Invitation.ExpireInvitation payload ->
    prepare payload.changedAt False InvitationExpired (lookupSource payload.invitationId Nothing)
  Invitation.ExpireInvitationOnClose payload ->
    prepare payload.changedAt False InvitationExpired (lookupSource payload.invitationId Nothing)
  _ -> pure (Right Nothing)
  where
    prepare at trace kind source = fmap (\stamp -> Just (PendingInvitationFact stamp kind source)) <$> prepareStamp at trace

    lookupSource identifier issuer = fmap (fmap fromRow) (Invitation.findInvitation identifier)
      where
        fromRow row =
          InvitationFactSource
            row.invitationId
            row.instrumentId
            (fromIntegral row.revisionNumber)
            row.identityPolicy
            row.voluntary
            row.deadline
            issuer
            ((,) <$> row.subjectKind <*> row.subject)

enqueueInvitationFact :: PendingInvitationFact -> Tx.Transaction ()
enqueueInvitationFact (PendingInvitationFact stamp kind load) =
  load >>= \case
    Nothing -> pure ()
    Just source -> do
      let delivery = stamp.delivery
          occurredAt = timeText stamp.at
          participant = case source.policy of
            Attributed -> subjectRefText . snd <$> source.recipient
            _ -> Nothing
          deadline = timeText <$> source.deadline
          origin = DeliveryOrigin source.instrument source.issuer (Just source.invitation) source.recipient Nothing
          instrument = source.instrument
          revision = source.revision
          invitation = source.invitation
      case kind of
        InvitationIssued ->
          let publicDeadline = if source.voluntary then Nothing else deadline
           in persistFact stamp origin (Contract.InvitationIssued (Contract.InvitationIssuedData delivery occurredAt instrument revision invitation publicDeadline participant))
        InvitationRevoked
          -- A conditional revocation fact would defeat the uniform owner
          -- acknowledgement for a voluntary invitation.
          | source.voluntary -> pure ()
          | otherwise ->
              persistFact stamp origin (Contract.InvitationRevoked (Contract.InvitationRevokedData delivery occurredAt instrument revision invitation deadline participant))
        InvitationExpired ->
          let info = if source.voluntary then (Nothing, Nothing, Nothing) else (Just invitation, deadline, participant)
              (identifier, deadlineField, subjectField) = info
           in persistFact stamp origin (Contract.InvitationExpired (Contract.InvitationExpiredData delivery occurredAt instrument revision identifier deadlineField subjectField))

prepareResponseSubmitted :: Response.ResponseOpenedData -> Response.SubmitResponseData -> IO (Either Text (Tx.Transaction ()))
prepareResponseSubmitted opening submitted = do
  prepared <- prepareStamp submitted.changedAt True
  let subject = opening.subject.reference
      recipient = case opening.respondentKind of
        PersonRespondent -> (Person,) <$> subject
        AgentRespondent -> (Agent,) <$> subject
        LinkRespondent -> Nothing
      publicSubject = case opening.identityPolicy of
        Attributed -> subjectRefText <$> subject
        _ -> Nothing
      origin = DeliveryOrigin opening.instrumentId Nothing Nothing recipient (Just opening.responseId)
      payload stamp =
        Contract.ResponseSubmitted
          ( Contract.ResponseSubmittedData
              stamp.delivery
              (timeText stamp.at)
              opening.instrumentId
              (fromIntegral opening.revisionNumber)
              opening.responseId
              publicSubject
          )
  pure $ fmap (\stamp -> persistFact stamp origin (payload stamp)) prepared

-- | The fact for a visitor's submission names the instrument and no person.
-- The response is recorded on the delivery so removal can block and purge it.
prepareVisitorResponseSubmitted :: Response.SubmitVisitorResponseData -> IO (Either Text (Tx.Transaction ()))
prepareVisitorResponseSubmitted submitted = do
  prepared <- prepareStamp submitted.submittedAt True
  let origin = DeliveryOrigin submitted.instrumentId Nothing Nothing Nothing (Just submitted.responseId)
      payload stamp =
        Contract.ResponseSubmitted
          ( Contract.ResponseSubmittedData
              stamp.delivery
              (timeText stamp.at)
              submitted.instrumentId
              (fromIntegral submitted.revisionNumber)
              submitted.responseId
              Nothing
          )
  pure $ fmap (\stamp -> persistFact stamp origin (payload stamp)) prepared

-- | The fact that a public instrument's daily cap was just filled. It names
-- the instrument, the UTC date and the cap, and no respondent or response.
prepareIntakeLimitReached :: InstrumentId -> UTCTime -> IO (Either Text (Day -> Natural -> Tx.Transaction ()))
prepareIntakeLimitReached instrument at = do
  prepared <- prepareStamp at True
  let origin = DeliveryOrigin instrument Nothing Nothing Nothing Nothing
      write stamp day cap =
        persistFact stamp origin $
          Contract.IntakeLimitReached
            (Contract.IntakeLimitReachedData stamp.delivery (timeText stamp.at) instrument (Text.pack (show day)) (fromIntegral cap))
  pure (fmap write prepared)

prepareResponseWithdrawn :: InvitationId -> Response.ResponseOpenedData -> Response.WithdrawResponseData -> IO (Either Text (RemovalId -> Tx.Transaction ()))
prepareResponseWithdrawn invitation opening withdrawn = do
  prepared <- prepareStamp withdrawn.changedAt True
  let origin = DeliveryOrigin opening.instrumentId Nothing (Just invitation) Nothing (Just opening.responseId)
      write stamp job = do
        persistFact stamp origin $
          Contract.ResponseWithdrawn
            (Contract.ResponseWithdrawnData stamp.delivery (timeText stamp.at) opening.instrumentId (fromIntegral opening.revisionNumber) opening.responseId)
        let identifier = Sql.param (removalIdText job)
        Tx.statement () $
          Sql.toStatement
            ("INSERT INTO mondo.removal_notices (removal_id,deliver_until) VALUES (" <> identifier <> ",statement_timestamp()+interval '1 minute')")
            Decode.noResult
        Tx.statement () $
          Sql.toStatement
            ("UPDATE mondo.fact_deliveries SET removal_notice=" <> identifier <> " WHERE outbox_id=" <> Sql.param (unOutboxId stamp.outboxId))
            Decode.noResult
  pure (fmap write prepared)

persistFact :: DeliveryStamp -> DeliveryOrigin -> Contract.MondoPayload -> Tx.Transaction ()
persistFact stamp origin payload = do
  let body = Lazy.toStrict (encode (publicFact payload))
      delivery = deliveryIdText stamp.delivery
  Tx.statement (stamp, origin, body) $
    preparable
      "INSERT INTO mondo.fact_deliveries (outbox_id, delivery_id, instrument_id, actor_subject, body, created_at, invitation_id, recipient_kind, recipient_subject, response_id) VALUES ($1,$2,$3,$4,$5,$6,$7,$8,$9,$10)"
      ( ((\(value, _, _) -> unOutboxId value.outboxId) >$< Encode.param (Encode.nonNullable Encode.uuid))
          <> ((\(value, _, _) -> deliveryIdText value.delivery) >$< textParam)
          <> ((\(_, value, _) -> instrumentIdText value.instrument) >$< textParam)
          <> ((\(_, value, _) -> subjectRefText <$> value.actor) >$< optionalTextParam)
          <> ((\(_, _, value) -> value) >$< Encode.param (Encode.nonNullable Encode.bytea))
          <> ((\(value, _, _) -> value.at) >$< Encode.param (Encode.nonNullable Encode.timestamptz))
          <> ((\(_, value, _) -> invitationIdText <$> value.invitation) >$< optionalTextParam)
          <> ((\(_, value, _) -> subjectKindText . fst <$> value.recipient) >$< optionalTextParam)
          <> ((\(_, value, _) -> subjectRefText . snd <$> value.recipient) >$< optionalTextParam)
          <> ((\(_, value, _) -> responseIdText <$> value.response) >$< optionalTextParam)
      )
      Decode.noResult
  enqueueIntegrationEventTx stamp.outboxId $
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
        occurredAt = stamp.at,
        causationId = Nothing,
        correlationId = Nothing,
        traceContext = stamp.trace,
        attributes = Nothing
      }

timeText :: UTCTime -> Text
timeText = Text.pack . iso8601Show

optionalTextParam :: Encode.Params (Maybe Text)
optionalTextParam = Encode.param (Encode.nullable Encode.text)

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
        "invitation.issued" -> Right "InvitationIssued"
        "invitation.revoked" -> Right "InvitationRevoked"
        "invitation.expired" -> Right "InvitationExpired"
        "response.submitted" -> Right "ResponseSubmitted"
        "response.withdrawn" -> Right "ResponseWithdrawn"
        "instrument.intake_limit_reached" -> Right "IntakeLimitReached"
        _ -> Left "Unknown Mondo fact type."
      Contract.parseMondoPayload (Object (Keys.insert "eventKind" (String generated) fields))
    _ -> Left "Invalid Mondo fact envelope."
parsePublicFact _ = Left "Invalid Mondo fact envelope."

wireKind :: Contract.MondoPayload -> Text
wireKind = \case
  Contract.RevisionPublished {} -> "revision.published"
  Contract.InstrumentOpened {} -> "instrument.opened"
  Contract.InstrumentClosed {} -> "instrument.closed"
  Contract.InvitationIssued {} -> "invitation.issued"
  Contract.InvitationRevoked {} -> "invitation.revoked"
  Contract.InvitationExpired {} -> "invitation.expired"
  Contract.ResponseSubmitted {} -> "response.submitted"
  Contract.ResponseWithdrawn {} -> "response.withdrawn"
  Contract.IntakeLimitReached {} -> "instrument.intake_limit_reached"

data DeliveryAttempt = DeliveryAttempt
  { identifier :: !Text,
    body :: !ByteString,
    through :: !UTCTime,
    millis :: !Int
  }

claimDelivery :: OutboxId -> Int -> Tx.Transaction (Maybe DeliveryAttempt)
claimDelivery outboxId timeout =
  Tx.statement () $
    Sql.toStatement
      ( "WITH available AS ("
          <> " SELECT delivery.outbox_id,least("
          <> Sql.param (fromIntegral timeout :: Int32)
          <> "::int, floor(extract(epoch FROM (notice.deliver_until-statement_timestamp()))*1000)::int) AS budget"
          <> " FROM mondo.fact_deliveries delivery LEFT JOIN mondo.removal_notices notice ON notice.removal_id=delivery.removal_notice"
          <> " WHERE delivery.outbox_id="
          <> Sql.param (unOutboxId outboxId)
          <> " AND NOT delivery.blocked_for_removal AND (delivery.sending_until IS NULL OR delivery.sending_until<=statement_timestamp())"
          <> " AND (delivery.removal_notice IS NULL OR (notice.disposition='pending' AND notice.deliver_until>statement_timestamp()))"
          <> " FOR UPDATE OF delivery"
          <> ") UPDATE mondo.fact_deliveries delivery"
          <> " SET sending_until=statement_timestamp()+make_interval(secs=>(available.budget+250)/1000.0)"
          <> " FROM available WHERE delivery.outbox_id=available.outbox_id AND available.budget>0"
          <> " RETURNING delivery.delivery_id,delivery.body,delivery.sending_until,available.budget"
      )
      ( Decode.rowMaybe $
          DeliveryAttempt
            <$> Decode.column (Decode.nonNullable Decode.text)
            <*> Decode.column (Decode.nonNullable Decode.bytea)
            <*> Decode.column (Decode.nonNullable Decode.timestamptz)
            <*> (fromIntegral <$> Decode.column (Decode.nonNullable Decode.int4))
      )

finishDelivery :: OutboxId -> DeliveryAttempt -> PublishOutcome -> Tx.Transaction ()
finishDelivery outboxId attempt outcome =
  Tx.statement () $
    Sql.toStatement
      ( "WITH finished AS (UPDATE mondo.fact_deliveries SET sending_until=NULL WHERE outbox_id="
          <> Sql.param (unOutboxId outboxId)
          <> " AND sending_until="
          <> Sql.param attempt.through
          <> " RETURNING removal_notice)"
          <> " UPDATE mondo.removal_notices SET disposition="
          <> Sql.param disposition
          <> " WHERE removal_id IN (SELECT removal_notice FROM finished) AND disposition='pending'"
      )
      Decode.noResult
  where
    disposition :: Text
    disposition = case outcome of
      PublishSucceeded -> "delivered"
      PublishRejected _ -> "rejected"
      PublishFailed _ -> "pending"

removeFinishedDeliveries :: Tx.Transaction ()
removeFinishedDeliveries =
  Tx.statement () $
    preparable
      ( "DELETE FROM mondo.fact_deliveries WHERE outbox_id IN (SELECT delivery.outbox_id FROM mondo.fact_deliveries delivery JOIN "
          <> qualifyTable keiroSchema "keiro_outbox"
          <> " outbox USING (outbox_id) WHERE outbox.status IN ('sent', 'rejected') AND delivery.removal_notice IS NULL"
          <> " AND (delivery.sending_until IS NULL OR delivery.sending_until<=statement_timestamp()) ORDER BY delivery.created_at LIMIT 1000)"
      )
      Encode.noParams
      Decode.noResult

textParam :: Encode.Params Text
textParam = Encode.param (Encode.nonNullable Encode.text)
