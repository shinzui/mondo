module Mondo.ResponseView.ReadModelHoles
  ( ResponseViewRow (..),
    ResponseViewQueryInput,
    ResponseViewQueryResult,
    responseViewQuery,
    applyResponseView,
  )
where

import Data.Aeson (Result (..), fromJSON, toJSON)
import Data.Functor.Contravariant ((>$<))
import Data.Text (Text)
import Data.Text qualified as Text
import Data.Time (UTCTime)
import Hasql.Decoders qualified as Decode
import Hasql.Encoders qualified as Encode
import Hasql.Statement (preparable)
import Hasql.Transaction qualified as Tx
import Mondo.Instrument.Identity (InstrumentId, identityPolicyText, instrumentIdText, parseInstrumentId)
import Mondo.Response.Generated.Domain
import Mondo.Response.Identity
import Mondo.Response.Path (Path)
import Mondo.ResponseView.Generated.ReadModelTable (responseViewQualifiedTable)
import Mondo.Subject (subjectRefText)
import Numeric.Natural (Natural)

data ResponseViewRow = ResponseViewRow
  { responseId :: !ResponseId,
    instrumentId :: !InstrumentId,
    revision :: !Natural,
    respondentKind :: !Text,
    subject :: !(Maybe Text),
    collectionMode :: !Text,
    runReference :: !(Maybe Text),
    state :: !Text,
    openedAt :: !UTCTime,
    submittedAt :: !(Maybe UTCTime),
    submittedPath :: !(Maybe Path)
  }
  deriving stock (Eq, Show)

type ResponseViewQueryInput = ResponseId

type ResponseViewQueryResult = Maybe ResponseViewRow

responseViewQuery :: ResponseViewQueryInput -> Tx.Transaction ResponseViewQueryResult
responseViewQuery response =
  Tx.statement response $
    preparable
      ("SELECT response_id, instrument_id, revision, respondent_kind, subject_ref, collection_mode, run_reference, state, opened_at, submitted_at, submitted_path FROM " <> responseViewQualifiedTable <> " WHERE response_id=$1")
      responseParam
      ( Decode.rowMaybe $
          ResponseViewRow
            <$> column (Decode.refine parseResponseId Decode.text)
            <*> column (Decode.refine parseInstrumentId Decode.text)
            <*> (fromIntegral <$> column Decode.int8)
            <*> column Decode.text
            <*> optional Decode.text
            <*> column Decode.text
            <*> optional Decode.text
            <*> column Decode.text
            <*> column Decode.timestamptz
            <*> optional Decode.timestamptz
            <*> optional (Decode.refine parseStoredPath Decode.jsonb)
      )
  where
    column = Decode.column . Decode.nonNullable
    optional = Decode.column . Decode.nullable
    parseStoredPath json = case fromJSON json of
      Error message -> Left (Text.pack message)
      Success value -> Right value

applyResponseView :: ResponseEvent -> Tx.Transaction ()
applyResponseView = \case
  ResponseOpened opened ->
    Tx.statement opened $
      preparable
        ("INSERT INTO " <> responseViewQualifiedTable <> " (response_id,instrument_id,revision,identity_policy,respondent_kind,subject_ref,collection_mode,run_reference,state,opened_at) VALUES ($1,$2,$3,$4,$5,$6,$7,$8,'in_progress',$9) ON CONFLICT (response_id) DO NOTHING")
        ( ((.responseId) >$< responseParam)
            <> ((instrumentIdText . (.instrumentId)) >$< textParam)
            <> ((fromIntegral . (.revisionNumber)) >$< Encode.param (Encode.nonNullable Encode.int8))
            <> ((identityPolicyText . (.identityPolicy)) >$< textParam)
            <> ((respondentKindText . (.respondentKind)) >$< textParam)
            <> ((fmap subjectRefText . (.reference) . (.subject)) >$< optionalText)
            <> ((collectionModeText . (.collectionMode)) >$< textParam)
            <> (((.value) . (.runReference)) >$< optionalText)
            <> ((.openedAt) >$< Encode.param (Encode.nonNullable Encode.timestamptz))
        )
        Decode.noResult
  AnswersSaved _ -> pure ()
  ResponseSubmitted submitted ->
    Tx.statement submitted $
      preparable
        ("UPDATE " <> responseViewQualifiedTable <> " SET state='submitted', submitted_at=$2, submitted_path=$3 WHERE response_id=$1 AND state='in_progress'")
        (((.responseId) >$< responseParam) <> ((.changedAt) >$< Encode.param (Encode.nonNullable Encode.timestamptz)) <> ((toJSON . (.submittedPath)) >$< Encode.param (Encode.nonNullable Encode.jsonb)))
        Decode.noResult
  ResponseExpired expired ->
    Tx.statement expired.responseId $
      preparable ("UPDATE " <> responseViewQualifiedTable <> " SET state='expired' WHERE response_id=$1 AND state='in_progress'") responseParam Decode.noResult

responseParam :: Encode.Params ResponseId
responseParam = responseIdText >$< textParam

textParam :: Encode.Params Text
textParam = Encode.param (Encode.nonNullable Encode.text)

optionalText :: Encode.Params (Maybe Text)
optionalText = Encode.param (Encode.nullable Encode.text)
