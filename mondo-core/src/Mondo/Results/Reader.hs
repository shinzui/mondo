module Mondo.Results.Reader
  ( ResultsError (..),
    readSnapshot,
    responseGroups,
    progressGroups,
    instrumentReader,
    responsePosition,
    reportedRevision,
    scopedPage,
    submittedResponses,
    submittedCount,
    revisionFilter,
    revisionText,
    requiredColumn,
    optionalColumn,
    naturalColumn,
  )
where

import Control.Monad (join)
import Data.Foldable (toList)
import Data.Int (Int64)
import Data.List.NonEmpty (NonEmpty (..))
import Data.Text (Text)
import Data.Text qualified as Text
import Hasql.Decoders qualified as Decode
import Hasql.DynamicStatements.Snippet (Snippet)
import Hasql.DynamicStatements.Snippet qualified as Snippet
import Hasql.Encoders qualified as Encode
import Hasql.Pool qualified as Pool
import Hasql.Statement (preparable)
import Hasql.Transaction qualified as Tx
import Hasql.Transaction.Sessions qualified as Session
import Keiro.Connection (qualifyTable)
import Keiro.Schema (keiroSchema)
import Kiroku.Store (KirokuStore (..))
import Mondo.App.Config (AppConfig (..))
import Mondo.Authorization
import Mondo.Instrument.Identity (InstrumentId, instrumentIdText)
import Mondo.Instrument.Persistence (InstrumentAuthority (..), loadAuthority, loadRevision)
import Mondo.Results.Policy
import Mondo.Subject (Caller)
import Numeric.Natural (Natural)
import Relay.Pagination (Connection, CursorPayload (..), KeyValue (KvText), PageRequest (..), decodeCursor)
import Relay.Pagination.Hasql

data ResultsError = MissingInstrument | MissingResponse | MissingQuestion | MissingRevision | InvalidResultsCursor | ContinuationRevisionRequired | ResultsUnavailable
  deriving stock (Eq, Show)

responseGroups, progressGroups :: [Text]
responseGroups = ["instrument_authority", "response_authority", "response_views"]
progressGroups = ["instrument_authority", "invitation_authority", "response_authority"]

readSnapshot :: AppConfig -> [Text] -> Tx.Transaction (Either ResultsError a) -> IO (Either ResultsError a)
readSnapshot config groups query = do
  result <- Pool.use config.store.pool $ Session.transaction Session.RepeatableRead Session.Write $ do
    serving <-
      Tx.statement groups $
        preparable
          ( "SELECT count(*)=cardinality($1::text[]) AND coalesce(bool_and(locked.reads_allowed),false)"
              <> " FROM (SELECT reads_allowed FROM "
              <> qualifyTable keiroSchema "keiro_projection_rebuild_groups"
              <> " WHERE group_id=ANY($1) ORDER BY group_id FOR SHARE) AS locked"
          )
          (Encode.param (Encode.nonNullable (Encode.foldableArray (Encode.nonNullable Encode.text))))
          (Decode.singleRow (requiredColumn Decode.bool))
    if serving then query else pure (Left ResultsUnavailable)
  pure (either (const (Left ResultsUnavailable)) id result)

instrumentReader :: Caller -> InstrumentId -> (InstrumentAuthority -> Disclosure -> Tx.Transaction (Either ResultsError a)) -> Tx.Transaction (Either ResultsError a)
instrumentReader caller instrument query = do
  authority <- loadAuthority instrument
  case authority of
    Just row
      | authorize caller ReadResults row.owner == Permit,
        Just disclosure <- disclosurePolicy row.identityPolicy row.minimumGroupSize ->
          query row disclosure
    _ -> pure (Left MissingInstrument)

responsePosition :: Tx.Transaction (Maybe Natural)
responsePosition =
  Tx.statement () $
    preparable
      ("SELECT serving_applied_position FROM " <> qualifyTable "keiro_read" "projection_group_status_v1" <> " WHERE group_id='response_views'")
      Encode.noParams
      (fmap join (Decode.rowMaybe (optionalColumn (fromIntegral <$> Decode.int8))))

reportedRevision :: InstrumentId -> Maybe Natural -> Tx.Transaction (Either ResultsError (Maybe Natural))
reportedRevision _ Nothing = pure (Right Nothing)
reportedRevision instrument selected@(Just number)
  | number == 0 || number > fromIntegral (maxBound :: Int64) = pure (Left MissingRevision)
  | otherwise = do
      available <- loadRevision instrument number
      pure (maybe (Left MissingRevision) (const (Right selected)) available)

scopedPage :: Text -> SortSpec row -> PageRequest -> Snippet -> Decode.Row row -> Tx.Transaction (Either ResultsError (Connection row))
scopedPage scope (SortSpec columns) request select decoder =
  case checked of
    Left failure -> pure (Left failure)
    Right statement -> Right <$> Tx.statement () statement
  where
    scoped = SortSpec (KeyColumn "page_scope" Asc (const scope) textKey :| toList columns)
    base = "SELECT candidate.*, " <> Snippet.param scope <> "::text AS page_scope FROM (" <> select <> ") candidate"
    checked = do
      case request.cursor of
        Nothing -> pure ()
        Just cursor -> do
          decoded <- either (const (Left InvalidResultsCursor)) Right (decodeCursor (sortSpecFingerprint scoped) cursor)
          case decoded.keys of
            KvText provided : _ | provided == scope -> pure ()
            _ -> Left InvalidResultsCursor
      either (const (Left InvalidResultsCursor)) Right (paginate scoped request base (decoder <* requiredColumn Decode.text))

submittedResponses :: InstrumentId -> Maybe Natural -> Snippet
-- An invited response qualifies through its live reservation and a visitor
-- response through the flag on its authority row. Removal clears the first
-- and deletes the second, so either way a suppressed response drops out.
submittedResponses instrument revision =
  "SELECT projected.* FROM mondo.responses projected"
    <> " JOIN mondo.response_state live USING (response_id,instrument_id,revision)"
    <> " LEFT JOIN mondo.response_identity reservation USING (response_id,instrument_id,revision)"
    <> " WHERE projected.instrument_id="
    <> Snippet.param (instrumentIdText instrument)
    <> " AND (reservation.response_id IS NOT NULL OR live.visitor)"
    <> " AND projected.state='submitted' AND live.state='submitted'"
    <> " AND live.retention_due_at>transaction_timestamp()"
    <> " AND projected.identity_policy='attributed'"
    <> revisionFilter "projected.revision" revision

submittedCount :: Snippet -> Tx.Transaction Natural
submittedCount scope =
  Tx.statement () $
    Snippet.toStatement ("SELECT count(*) FROM (" <> scope <> ") selected") (Decode.singleRow naturalColumn)

revisionFilter :: Text -> Maybe Natural -> Snippet
revisionFilter _ Nothing = mempty
revisionFilter column (Just number) = " AND " <> Snippet.sql column <> "=" <> Snippet.param (fromIntegral number :: Int64)

revisionText :: Maybe Natural -> Text
revisionText = maybe "all" (Text.pack . show)

requiredColumn :: Decode.Value a -> Decode.Row a
requiredColumn = Decode.column . Decode.nonNullable

optionalColumn :: Decode.Value a -> Decode.Row (Maybe a)
optionalColumn = Decode.column . Decode.nullable

naturalColumn :: Decode.Row Natural
naturalColumn = fromIntegral <$> requiredColumn Decode.int8
