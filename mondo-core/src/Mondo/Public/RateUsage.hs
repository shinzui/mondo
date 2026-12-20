-- | Storage for short-lived public rate usage, independent of admission.
module Mondo.Public.RateUsage
  ( RateUsageRow (..),
    tradeRateUsage,
    tryTradeRateUsage,
    pruneRateUsage,
  )
where

import Control.Monad (forM_)
import Data.ByteString (ByteString)
import Data.Functor.Contravariant ((>$<))
import Data.Int (Int16, Int32, Int64)
import Data.List (unzip4, zip4)
import Hasql.Decoders qualified as Decode
import Hasql.Encoders qualified as Encode
import Hasql.Statement (preparable)
import Hasql.Transaction qualified as Tx
import Kiroku.Store.Transaction (runTransaction)
import Mondo.App.Config (AppConfig (..))
import Mondo.Postgres.Runner (runStore)

data RateUsageRow = RateUsageRow
  { batchId :: !ByteString,
    processSpent :: !Int64,
    entries :: ![(Int16, Int16, ByteString, Int64)]
  }
  deriving stock (Eq)

tradeRateUsage :: ByteString -> Maybe RateUsageRow -> [ByteString] -> Tx.Transaction [RateUsageRow]
tradeRateUsage replica outgoing seen = do
  _ <- pruneRateUsage
  forM_ outgoing (publish replica)
  -- Revisit the whole live window. Commit order can differ from publication time.
  Tx.statement (replica, seen, fromIntegral (max 0 (min 16 (2048 - length seen))) :: Int32) $
    preparable
      ( "SELECT batch_id, process_spent, scopes, classes, digests, spent"
          <> " FROM mondo.public_rate_usage"
          <> " WHERE published_at > statement_timestamp() - interval '60 seconds'"
          <> " AND replica <> $1 AND batch_id <> ALL($2)"
          <> " ORDER BY published_at, batch_id LIMIT $3"
      )
      ( ((\(sender, _, _) -> sender) >$< parameter Encode.bytea)
          <> ((\(_, ids, _) -> ids) >$< array Encode.bytea)
          <> ((\(_, _, limit) -> limit) >$< parameter Encode.int4)
      )
      ( Decode.rowList $
          RateUsageRow
            <$> column Decode.bytea
            <*> column Decode.int8
            <*> (zip4 <$> arrayColumn Decode.int2 <*> arrayColumn Decode.int2 <*> arrayColumn Decode.bytea <*> arrayColumn Decode.int8)
      )
  where
    column = Decode.column . Decode.nonNullable
    arrayColumn = column . Decode.listArray . Decode.nonNullable

tryTradeRateUsage :: AppConfig -> ByteString -> Maybe RateUsageRow -> [ByteString] -> IO (Maybe [RateUsageRow])
tryTradeRateUsage config replica outgoing seen =
  either (const Nothing) Just <$> runStore config.store (runTransaction (tradeRateUsage replica outgoing seen))

publish :: ByteString -> RateUsageRow -> Tx.Transaction ()
publish replica row =
  let (scopes, classes, digests, spent) = unzip4 row.entries
   in Tx.statement (row.batchId, replica, row.processSpent, scopes, classes, digests, spent) $
        preparable
          ( "INSERT INTO mondo.public_rate_usage (batch_id, replica, process_spent, scopes, classes, digests, spent)"
              <> " VALUES ($1, $2, $3, $4, $5, $6, $7) ON CONFLICT (batch_id) DO NOTHING"
          )
          ( ((\(batch, _, _, _, _, _, _) -> batch) >$< parameter Encode.bytea)
              <> ((\(_, sender, _, _, _, _, _) -> sender) >$< parameter Encode.bytea)
              <> ((\(_, _, process, _, _, _, _) -> process) >$< parameter Encode.int8)
              <> ((\(_, _, _, values, _, _, _) -> values) >$< array Encode.int2)
              <> ((\(_, _, _, _, values, _, _) -> values) >$< array Encode.int2)
              <> ((\(_, _, _, _, _, values, _) -> values) >$< array Encode.bytea)
              <> ((\(_, _, _, _, _, _, values) -> values) >$< array Encode.int8)
          )
          Decode.noResult

pruneRateUsage :: Tx.Transaction Int64
pruneRateUsage =
  Tx.statement () $
    preparable
      ( "WITH old AS (SELECT batch_id FROM mondo.public_rate_usage"
          <> " WHERE published_at <= statement_timestamp() - interval '2 minutes'"
          <> " ORDER BY published_at, batch_id LIMIT 1000)"
          <> " DELETE FROM mondo.public_rate_usage usage USING old WHERE usage.batch_id = old.batch_id"
      )
      Encode.noParams
      Decode.rowsAffected

parameter :: Encode.Value a -> Encode.Params a
parameter = Encode.param . Encode.nonNullable

array :: Encode.Value a -> Encode.Params [a]
array = parameter . Encode.foldableArray . Encode.nonNullable
