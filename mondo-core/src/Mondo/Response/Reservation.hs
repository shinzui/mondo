module Mondo.Response.Reservation
  ( Reservation (..),
    ResponseRecord (..),
    ResponseState (..),
    parseResponseState,
    lookupReservation,
    retentionPassed,
    reserveResponse,
    applyResponseState,
  )
where

import Control.Monad (unless)
import Data.Functor.Contravariant ((>$<))
import Data.Int (Int64)
import Data.Text (Text)
import Data.Time (UTCTime)
import Hasql.Decoders qualified as Decode
import Hasql.Encoders qualified as Encode
import Hasql.Statement (preparable)
import Hasql.Transaction qualified as Tx
import Mondo.Generated.Nominals (InvitationId, invitationIdText)
import Mondo.Instrument.Identity (InstrumentId, instrumentIdText, parseInstrumentId)
import Mondo.Response.Generated.Domain (AnswersSavedData (..), ResponseEvent (..), ResponseExpiredData (..), ResponseOpenedData (..), ResponseSubmittedData (..), ResponseWithdrawnData (..), VisitorResponseSubmittedData (..))
import Mondo.Response.Identity
import Numeric.Natural (Natural)

data ResponseState = InProgress | Submitted | Expired | Withdrawn
  deriving stock (Eq, Show)

data ResponseRecord = ResponseRecord
  { responseId :: !ResponseId,
    instrumentId :: !InstrumentId,
    revision :: !Natural,
    state :: !ResponseState,
    saveCount :: !Natural,
    openedAt :: !UTCTime,
    submittedAt :: !(Maybe UTCTime),
    retentionDueAt :: !(Maybe UTCTime)
  }
  deriving stock (Eq, Show)

data Reservation = Unreserved | Reserved !ResponseRecord | Spent | ReservationUnavailable
  deriving stock (Eq, Show)

lookupReservation :: InvitationId -> Tx.Transaction Reservation
lookupReservation invitation = do
  found <-
    Tx.statement invitation $
      preparable
        "SELECT reserved.response_id, reserved.instrument_id, reserved.revision, live.state, live.save_count, live.opened_at, live.submitted_at, live.retention_due_at FROM mondo.response_identity reserved LEFT JOIN mondo.response_state live USING (response_id, instrument_id, revision) WHERE reserved.invitation_id=$1"
        (invitationIdText >$< textParam)
        ( Decode.rowMaybe $
            (,,,,,,,)
              <$> Decode.column (Decode.nullable (Decode.refine parseResponseId Decode.text))
              <*> Decode.column (Decode.nullable (Decode.refine parseInstrumentId Decode.text))
              <*> Decode.column (Decode.nullable (fromIntegral <$> Decode.int8))
              <*> Decode.column (Decode.nullable (Decode.refine parseResponseState Decode.text))
              <*> Decode.column (Decode.nullable (fromIntegral <$> Decode.int8))
              <*> Decode.column (Decode.nullable Decode.timestamptz)
              <*> Decode.column (Decode.nullable Decode.timestamptz)
              <*> Decode.column (Decode.nullable Decode.timestamptz)
        )
  pure $ case found of
    Nothing -> Unreserved
    Just (Nothing, Nothing, Nothing, Nothing, Nothing, Nothing, Nothing, Nothing) -> Spent
    Just (Just response, Just instrument, Just revision, Just state, Just saves, Just opened, submitted, due) ->
      Reserved (ResponseRecord response instrument revision state saves opened submitted due)
    Just _ -> ReservationUnavailable

parseResponseState :: Text -> Either Text ResponseState
parseResponseState = \case
  "in_progress" -> Right InProgress
  "submitted" -> Right Submitted
  "expired" -> Right Expired
  "withdrawn" -> Right Withdrawn
  _ -> Left "Invalid response state."

retentionPassed :: UTCTime -> ResponseRecord -> Bool
retentionPassed now response = maybe True (<= now) response.retentionDueAt

reserveResponse :: InvitationId -> ResponseId -> InstrumentId -> Natural -> Tx.Transaction ()
reserveResponse invitation response instrument revision =
  Tx.statement (invitation, response, instrument, revision) $
    preparable
      "INSERT INTO mondo.response_identity (invitation_id,response_id,instrument_id,revision) VALUES ($1,$2,$3,$4)"
      ( ((\(value, _, _, _) -> invitationIdText value) >$< textParam)
          <> ((\(_, value, _, _) -> responseIdText value) >$< textParam)
          <> ((\(_, _, value, _) -> instrumentIdText value) >$< textParam)
          <> ((\(_, _, _, value) -> fromIntegral value) >$< Encode.param (Encode.nonNullable Encode.int8))
      )
      Decode.noResult

applyResponseState :: ResponseEvent -> Tx.Transaction ()
applyResponseState (ResponseOpened event) =
  case (parseResponseId (responseIdText event.responseId), parseInstrumentId (instrumentIdText event.instrumentId)) of
    (Right _, Right _) ->
      Tx.statement event $
        preparable
          "INSERT INTO mondo.response_state (response_id,instrument_id,revision,state,opened_at,retention_due_at) VALUES ($1,$2,$3,'in_progress',$4,$4+(SELECT retention_days FROM mondo.instrument_state WHERE instrument_id=$2)*interval '24 hours')"
          ( ((responseIdText . (.responseId)) >$< textParam)
              <> ((instrumentIdText . (.instrumentId)) >$< textParam)
              <> ((fromIntegral . (.revisionNumber)) >$< Encode.param (Encode.nonNullable Encode.int8))
              <> ((.openedAt) >$< Encode.param (Encode.nonNullable Encode.timestamptz))
          )
          Decode.noResult
    _ -> Tx.sql "DO $$ BEGIN RAISE EXCEPTION 'Invalid stored Response identifiers'; END $$"
applyResponseState (VisitorResponseSubmitted event) = do
  -- A visitor response starts submitted. It has no reservation, so the flag
  -- is the only record that it was never an invited response.
  rows <-
    Tx.statement event $
      preparable
        "INSERT INTO mondo.response_state (response_id,instrument_id,revision,state,save_count,opened_at,submitted_at,retention_due_at,visitor) SELECT $1,$2,$3,'submitted',0,$4,$4,$4+instrument.retention_days*interval '24 hours',true FROM mondo.instrument_state instrument WHERE instrument.instrument_id=$2 AND instrument.retention_days > 0"
        ( ((responseIdText . (.responseId)) >$< textParam)
            <> ((instrumentIdText . (.instrumentId)) >$< textParam)
            <> ((fromIntegral . (.revisionNumber)) >$< Encode.param (Encode.nonNullable Encode.int8))
            <> ((.submittedAt) >$< Encode.param (Encode.nonNullable Encode.timestamptz))
        )
        Decode.rowsAffected
  requireSingleUpdate rows
applyResponseState (AnswersSaved event) = do
  rows <-
    Tx.statement event $
      preparable
        "UPDATE mondo.response_state SET save_count=save_count+1 WHERE response_id=$1 AND state='in_progress' AND save_count=$2"
        (((responseIdText . (.responseId)) >$< textParam) <> ((fromIntegral . (.expectedSaveCount)) >$< Encode.param (Encode.nonNullable Encode.int8)))
        Decode.rowsAffected
  requireSingleUpdate rows
applyResponseState (ResponseSubmitted event) = do
  rows <-
    Tx.statement event $
      preparable
        "UPDATE mondo.response_state live SET state='submitted',submitted_at=$3,retention_due_at=$3+instrument.retention_days*interval '24 hours' FROM mondo.instrument_state instrument WHERE live.response_id=$1 AND live.state='in_progress' AND live.save_count=$2 AND instrument.instrument_id=live.instrument_id"
        ( ((responseIdText . (.responseId)) >$< textParam)
            <> ((fromIntegral . (.expectedSaveCount)) >$< Encode.param (Encode.nonNullable Encode.int8))
            <> ((.changedAt) >$< Encode.param (Encode.nonNullable Encode.timestamptz))
        )
        Decode.rowsAffected
  requireSingleUpdate rows
applyResponseState (ResponseExpired event) = do
  rows <-
    Tx.statement event $
      preparable
        "UPDATE mondo.response_state live SET state='expired',retention_due_at=$2+instrument.retention_days*interval '24 hours' FROM mondo.instrument_state instrument WHERE live.response_id=$1 AND live.state='in_progress' AND instrument.instrument_id=live.instrument_id"
        (((responseIdText . (.responseId)) >$< textParam) <> ((.changedAt) >$< Encode.param (Encode.nonNullable Encode.timestamptz)))
        Decode.rowsAffected
  requireSingleUpdate rows
applyResponseState (ResponseWithdrawn event) = do
  rows <-
    Tx.statement event.responseId $
      preparable
        "UPDATE mondo.response_state SET state='withdrawn' WHERE response_id=$1 AND state IN ('in_progress','submitted')"
        (responseIdText >$< textParam)
        Decode.rowsAffected
  requireSingleUpdate rows

textParam :: Encode.Params Text
textParam = Encode.param (Encode.nonNullable Encode.text)

requireSingleUpdate :: Int64 -> Tx.Transaction ()
requireSingleUpdate rows =
  unless (rows == 1) (Tx.sql "DO $$ BEGIN RAISE EXCEPTION 'Response authority did not apply an event'; END $$")
