module Mondo.ResponseView.ReadModelHoles
  ( ResponseViewRow (..),
    ResponseViewQueryInput,
    ResponseViewQueryResult,
    responseViewQuery,
    applyResponseView,
    responseViewNeedsReplay,
  )
where

import Control.Monad (unless)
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
  AnswersSaved saved -> do
    applied <-
      Tx.statement saved $
        preparable
          ( "WITH edits AS ("
              <> " SELECT edit->>'question' AS question_id, edit->'answer' AS answer"
              <> " FROM jsonb_array_elements($2::jsonb) AS edit"
              <> "), current_response AS ("
              <> " UPDATE "
              <> responseViewQualifiedTable
              <> " SET projected_save_count=projected_save_count+1"
              <> " WHERE response_id=$1 AND state='in_progress' AND projected_save_count=$3"
              <> " RETURNING response_id,instrument_id,revision"
              <> "), cleared AS ("
              <> " DELETE FROM mondo.response_answers existing USING edits, current_response live"
              <> " WHERE existing.response_id=live.response_id AND existing.question_id=edits.question_id AND edits.answer IS NULL"
              <> "), written AS ("
              <> " INSERT INTO mondo.response_answers (response_id,instrument_id,revision,question_id,answer)"
              <> " SELECT live.response_id,live.instrument_id,live.revision,edits.question_id,edits.answer"
              <> " FROM edits CROSS JOIN current_response live WHERE edits.answer IS NOT NULL"
              <> " ON CONFLICT (response_id,question_id) DO UPDATE SET answer=EXCLUDED.answer"
              <> ") SELECT EXISTS (SELECT 1 FROM current_response) OR EXISTS ("
              <> " SELECT 1 FROM "
              <> responseViewQualifiedTable
              <> " WHERE response_id=$1 AND (state <> 'in_progress' OR projected_save_count > $3))"
          )
          ( ((.responseId) >$< responseParam)
              <> ((toJSON . (.answerPatch)) >$< Encode.param (Encode.nonNullable Encode.jsonb))
              <> ((fromIntegral . (.expectedSaveCount)) >$< Encode.param (Encode.nonNullable Encode.int8))
          )
          (Decode.singleRow (Decode.column (Decode.nonNullable Decode.bool)))
    requireApplied applied
  ResponseSubmitted submitted -> do
    applied <-
      Tx.statement submitted $
        preparable
          ( "WITH final_path AS ("
              <> " SELECT step->>'question' AS question_id, (step->>'asked')::boolean AS asked"
              <> " FROM jsonb_array_elements($3::jsonb) AS step"
              <> "), current_response AS ("
              <> " UPDATE "
              <> responseViewQualifiedTable
              <> " SET state='submitted', submitted_at=$2, submitted_path=$3"
              <> " WHERE response_id=$1 AND state='in_progress' AND projected_save_count=$4"
              <> " RETURNING response_id,instrument_id,revision"
              <> "), steps AS ("
              <> " INSERT INTO mondo.response_path_steps (response_id,instrument_id,revision,question_id,asked)"
              <> " SELECT live.response_id,live.instrument_id,live.revision,path.question_id,path.asked"
              <> " FROM final_path path CROSS JOIN current_response live"
              <> "), cleared AS ("
              <> " DELETE FROM mondo.response_answers existing USING current_response live"
              <> " WHERE existing.response_id=live.response_id AND NOT EXISTS ("
              <> " SELECT 1 FROM final_path path WHERE path.question_id=existing.question_id AND path.asked)"
              <> ") SELECT EXISTS (SELECT 1 FROM current_response) OR EXISTS ("
              <> " SELECT 1 FROM "
              <> responseViewQualifiedTable
              <> " WHERE response_id=$1 AND state='submitted')"
          )
          ( ((.responseId) >$< responseParam)
              <> ((.changedAt) >$< Encode.param (Encode.nonNullable Encode.timestamptz))
              <> ((toJSON . (.submittedPath)) >$< Encode.param (Encode.nonNullable Encode.jsonb))
              <> ((fromIntegral . (.expectedSaveCount)) >$< Encode.param (Encode.nonNullable Encode.int8))
          )
          (Decode.singleRow (Decode.column (Decode.nonNullable Decode.bool)))
    requireApplied applied
  VisitorResponseSubmitted submitted ->
    -- One event carries the whole visitor response. A redelivery finds the row
    -- already present and writes no second copy of its answers or steps.
    Tx.statement submitted $
      preparable
        ( "WITH created AS ("
            <> " INSERT INTO "
            <> responseViewQualifiedTable
            <> " (response_id,instrument_id,revision,identity_policy,respondent_kind,subject_ref,collection_mode,run_reference,state,opened_at,submitted_at,submitted_path,projected_save_count)"
            <> " VALUES ($1,$2,$3,$4,'visitor',NULL,$5,NULL,'submitted',$6,$6,$7,0)"
            <> " ON CONFLICT (response_id) DO NOTHING RETURNING response_id,instrument_id,revision"
            <> "), final_path AS ("
            <> " SELECT step->>'question' AS question_id, (step->>'asked')::boolean AS asked"
            <> " FROM jsonb_array_elements($7::jsonb) AS step"
            <> "), steps AS ("
            <> " INSERT INTO mondo.response_path_steps (response_id,instrument_id,revision,question_id,asked)"
            <> " SELECT live.response_id,live.instrument_id,live.revision,path.question_id,path.asked"
            <> " FROM final_path path CROSS JOIN created live"
            <> ") INSERT INTO mondo.response_answers (response_id,instrument_id,revision,question_id,answer)"
            <> " SELECT live.response_id,live.instrument_id,live.revision,entry->>'question',entry->'answer'"
            <> " FROM jsonb_array_elements($8::jsonb) AS entry CROSS JOIN created live"
            <> " WHERE entry->'answer' IS NOT NULL AND EXISTS ("
            <> " SELECT 1 FROM final_path path WHERE path.question_id=entry->>'question' AND path.asked)"
        )
        ( ((.responseId) >$< responseParam)
            <> ((instrumentIdText . (.instrumentId)) >$< textParam)
            <> ((fromIntegral . (.revisionNumber)) >$< Encode.param (Encode.nonNullable Encode.int8))
            <> ((identityPolicyText . (.identityPolicy)) >$< textParam)
            <> ((collectionModeText . (.collectionMode)) >$< textParam)
            <> ((.submittedAt) >$< Encode.param (Encode.nonNullable Encode.timestamptz))
            <> ((toJSON . (.submittedPath)) >$< Encode.param (Encode.nonNullable Encode.jsonb))
            <> ((toJSON . (.answerPatch)) >$< Encode.param (Encode.nonNullable Encode.jsonb))
        )
        Decode.noResult
  ResponseExpired expired ->
    Tx.statement expired.responseId $
      preparable
        ( "WITH expired AS ("
            <> " UPDATE "
            <> responseViewQualifiedTable
            <> " SET state='expired' WHERE response_id=$1 AND state='in_progress' RETURNING response_id"
            <> "), cleared AS ("
            <> " DELETE FROM mondo.response_answers existing USING expired WHERE existing.response_id=expired.response_id"
            <> ") DELETE FROM mondo.response_path_steps existing USING expired WHERE existing.response_id=expired.response_id"
        )
        responseParam
        Decode.noResult
  ResponseWithdrawn withdrawn ->
    Tx.statement withdrawn.responseId $
      preparable
        ( "WITH answers AS (DELETE FROM mondo.response_answers WHERE response_id=$1),"
            <> " steps AS (DELETE FROM mondo.response_path_steps WHERE response_id=$1)"
            <> " DELETE FROM "
            <> responseViewQualifiedTable
            <> " WHERE response_id=$1"
        )
        responseParam
        Decode.noResult

requireApplied :: Bool -> Tx.Transaction ()
requireApplied applied =
  unless applied (Tx.sql "DO $$ BEGIN RAISE EXCEPTION 'Response view is missing earlier events'; END $$")

responseViewNeedsReplay :: Tx.Transaction Bool
responseViewNeedsReplay =
  Tx.statement () $
    preparable
      ("SELECT EXISTS (SELECT 1 FROM " <> responseViewQualifiedTable <> " WHERE projected_save_count IS NULL)")
      Encode.noParams
      (Decode.singleRow (Decode.column (Decode.nonNullable Decode.bool)))

responseParam :: Encode.Params ResponseId
responseParam = responseIdText >$< textParam

textParam :: Encode.Params Text
textParam = Encode.param (Encode.nonNullable Encode.text)

optionalText :: Encode.Params (Maybe Text)
optionalText = Encode.param (Encode.nullable Encode.text)
