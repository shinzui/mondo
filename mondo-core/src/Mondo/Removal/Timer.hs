module Mondo.Removal.Timer
  ( retentionTimerPurpose,
    removalTimerPurpose,
    scheduleResponseRetention,
    scheduleRemovalResume,
    findRetentionTimer,
    findRemovalTimer,
  )
where

import Control.Monad (forM_, void)
import Data.Aeson (object)
import Data.Text (Text)
import Data.Text qualified as Text
import Data.Time (UTCTime)
import Hasql.Decoders qualified as Decode
import Hasql.DynamicStatements.Snippet qualified as Sql
import Hasql.Transaction qualified as Tx
import Keiro.Timer (TimerId (..), TimerRequest (..), cancelTimerTx, scheduleTimerOnceTx)
import Mondo.Generated.Nominals

retentionTimerPurpose, removalTimerPurpose :: Text
retentionTimerPurpose = "response-retention"
removalTimerPurpose = "removal-resume"

scheduleResponseRetention :: ResponseId -> Tx.Transaction ()
scheduleResponseRetention response = do
  due <-
    Tx.statement () $
      Sql.toStatement
        ("SELECT state,retention_due_at FROM mondo.response_state WHERE response_id=" <> Sql.param (responseIdText response) <> " AND retention_due_at IS NOT NULL")
        (Decode.rowMaybe ((,) <$> column Decode.text <*> column Decode.timestamptz))
  case due of
    Just (stage, deadline) -> do
      superseded <-
        Tx.statement () $
          Sql.toStatement
            ("DELETE FROM mondo.timer_targets WHERE response_id=" <> Sql.param (responseIdText response) <> " RETURNING timer_id")
            (Decode.rowList (TimerId <$> column Decode.uuid))
      forM_ superseded (void . cancelTimerTx)
      TimerId uuid <- scheduleOpaqueTimer retentionTimerPurpose deadline
      Tx.statement () $
        Sql.toStatement
          ( "INSERT INTO mondo.timer_targets (timer_id,response_id,response_stage,expected_deadline) VALUES ("
              <> Sql.param uuid
              <> ","
              <> Sql.param (responseIdText response)
              <> ","
              <> Sql.param stage
              <> ","
              <> Sql.param deadline
              <> ")"
          )
          Decode.noResult
    Nothing -> timerFailure

scheduleRemovalResume :: RemovalId -> Tx.Transaction ()
scheduleRemovalResume job = do
  now <- Tx.statement () $ Sql.toStatement "SELECT statement_timestamp()" (Decode.singleRow (column Decode.timestamptz))
  TimerId uuid <- scheduleOpaqueTimer removalTimerPurpose now
  Tx.statement () $
    Sql.toStatement
      ( "INSERT INTO mondo.timer_targets (timer_id,removal_id,expected_deadline) VALUES ("
          <> Sql.param uuid
          <> ","
          <> Sql.param (removalIdText job)
          <> ","
          <> Sql.param now
          <> ")"
      )
      Decode.noResult

scheduleOpaqueTimer :: Text -> UTCTime -> Tx.Transaction TimerId
scheduleOpaqueTimer purpose deadline = do
  uuid <- Tx.statement () $ Sql.toStatement "SELECT gen_random_uuid()" (Decode.singleRow (column Decode.uuid))
  let identifier = TimerId uuid
  scheduled <-
    scheduleTimerOnceTx
      TimerRequest
        { timerId = identifier,
          processManagerName = purpose,
          correlationId = "timer_" <> Text.pack (show uuid),
          fireAt = deadline,
          payload = object [],
          traceContext = Nothing
        }
  if scheduled then pure identifier else timerFailure >> pure identifier

findRetentionTimer :: TimerId -> Tx.Transaction (Maybe (ResponseId, Text, UTCTime))
findRetentionTimer (TimerId uuid) =
  Tx.statement () $
    Sql.toStatement
      ("SELECT response_id,response_stage,expected_deadline FROM mondo.timer_targets WHERE timer_id=" <> Sql.param uuid <> " AND response_id IS NOT NULL")
      (Decode.rowMaybe ((,,) <$> column (Decode.refine parseResponseId Decode.text) <*> column Decode.text <*> column Decode.timestamptz))

findRemovalTimer :: TimerId -> Tx.Transaction (Maybe RemovalId)
findRemovalTimer (TimerId uuid) =
  Tx.statement () $
    Sql.toStatement
      ("SELECT removal_id FROM mondo.timer_targets WHERE timer_id=" <> Sql.param uuid <> " AND removal_id IS NOT NULL")
      (Decode.rowMaybe (column (Decode.refine parseRemovalId Decode.text)))

timerFailure :: Tx.Transaction ()
timerFailure = Tx.sql "DO $$ BEGIN RAISE EXCEPTION 'Mondo could not schedule an opaque removal timer'; END $$"

column :: Decode.Value a -> Decode.Row a
column = Decode.column . Decode.nonNullable
