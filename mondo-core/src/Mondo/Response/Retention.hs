module Mondo.Response.Retention (dueResponses, applyResponseRetention) where

import Data.Text (Text)
import Data.Time (UTCTime)
import Hasql.Decoders qualified as Decode
import Hasql.DynamicStatements.Snippet qualified as Sql
import Hasql.Transaction qualified as Tx
import Kiroku.Store.Transaction (runTransaction)
import Mondo.App.Config (AppConfig (..))
import Mondo.Invitation.Command (parseInvitationId)
import Mondo.Postgres.Runner (runStore)
import Mondo.Removal
import Mondo.Removal.Fence (lockRemovalTarget)
import Mondo.Response.Identity (ResponseId, parseResponseId, responseIdText)

dueResponses :: Tx.Transaction [ResponseId]
dueResponses =
  Tx.statement () $
    Sql.toStatement
      ( "SELECT live.response_id FROM mondo.response_state live"
          <> " WHERE live.retention_due_at<=statement_timestamp() AND live.state IN ('in_progress','submitted','expired')"
          <> " AND (EXISTS (SELECT 1 FROM mondo.response_identity reserved WHERE reserved.response_id=live.response_id)"
          <> " OR (live.visitor AND live.state='submitted'))"
          <> " ORDER BY live.retention_due_at,live.response_id LIMIT 100"
      )
      (Decode.rowList (column (Decode.refine parseResponseId Decode.text)))

applyResponseRetention :: AppConfig -> ResponseId -> Maybe (Text, UTCTime) -> IO (Either RemovalFailure Bool)
applyResponseRetention config response expected = do
  allocated <- mintRemovalId
  case allocated of
    Left _ -> pure (Left RemovalUnavailable)
    Right job -> do
      outcome <- runStore config.store $ runTransaction $ do
        let responseKey = Sql.param (responseIdText response)
        bound <-
          Tx.statement () $
            Sql.toStatement
              ( "SELECT invitation.invitation_id FROM mondo.invitation_identity invitation JOIN mondo.response_identity reservation USING (invitation_id)"
                  <> " WHERE reservation.response_id="
                  <> responseKey
                  <> " FOR UPDATE OF invitation"
              )
              (Decode.rowMaybe (column (Decode.refine parseInvitationId Decode.text)))
        case bound of
          Nothing -> do
            -- No reservation: only an explicit visitor row is eligible. The
            -- target's lock comes before its row's, the order a discard
            -- takes them in, so the two cannot wait on each other.
            lockRemovalTarget (responseIdText response)
            visitor <-
              Tx.statement () $
                Sql.toStatement
                  ( "SELECT state,retention_due_at FROM mondo.response_state WHERE response_id="
                      <> responseKey
                      <> " AND visitor AND state='submitted' AND retention_due_at<=clock_timestamp() FOR UPDATE"
                  )
                  (Decode.rowMaybe ((,) <$> column Decode.text <*> column Decode.timestamptz))
            case visitor of
              Just clock | maybe True (== clock) expected -> beginRemoval job (VisitorRetention response) (const (pure True))
              _ -> pure (Right Nothing)
          Just invitation -> do
            live <-
              Tx.statement () $
                Sql.toStatement
                  ( "SELECT state,retention_due_at FROM mondo.response_state WHERE response_id="
                      <> responseKey
                      <> " AND state IN ('in_progress','submitted','expired') AND retention_due_at<=clock_timestamp()"
                  )
                  (Decode.rowMaybe ((,) <$> column Decode.text <*> column Decode.timestamptz))
            case live of
              Just clock | maybe True (== clock) expected -> beginRemoval job (PolicyRetention invitation response) (const (pure True))
              _ -> pure (Right Nothing)
      pure $ case outcome of
        Left _ -> Left RemovalUnavailable
        Right result -> fmap (maybe False (const True)) result

column :: Decode.Value a -> Decode.Row a
column = Decode.column . Decode.nonNullable
