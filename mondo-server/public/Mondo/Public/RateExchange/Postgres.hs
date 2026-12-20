-- | PostgreSQL transport. Only the background exchanger handles these rows.
module Mondo.Public.RateExchange.Postgres (runRateExchangePostgres) where

import Data.ByteString (ByteString)
import Data.IORef (newIORef)
import Data.Map.Strict qualified as Map
import Effectful (Eff, IOE, liftIO, (:>))
import Effectful.Dispatch.Dynamic (interpret_)
import Mondo.App.Config (AppConfig)
import Mondo.Public.RateExchange (Publication (..), RateExchange (..), ReplicaId (..), receiveUnseen)
import Mondo.Public.RateLimit (BucketKey (..), RequestClass (..), Usage (..), addSpent, monotonicSeconds)
import Mondo.Public.RateUsage (RateUsageRow (..), tryTradeRateUsage)

runRateExchangePostgres :: (IOE :> es) => AppConfig -> ReplicaId -> Eff (RateExchange : es) a -> Eff es a
runRateExchangePostgres config (ReplicaId replica) action = do
  seen <- liftIO (newIORef Map.empty)
  interpret_
    ( \(ExchangeUsage outgoing) -> liftIO $
        receiveUnseen monotonicSeconds seen $ \ids ->
          fmap (map decodeBatch) <$> tryTradeRateUsage config replica (encodeBatch <$> outgoing) ids
    )
    action

encodeBatch :: Publication -> RateUsageRow
encodeBatch (Publication batch usage) =
  RateUsageRow
    batch
    usage.process
    [ (fromIntegral (fromEnum scope), if kind == ReadRequest then 0 else 1, digest, count)
    | ((BucketKey scope digest, kind), count) <- Map.toAscList usage.buckets
    ]

-- The table constraint verifies scope and class codes and digest lengths.
decodeBatch :: RateUsageRow -> (ByteString, Usage)
decodeBatch row =
  ( row.batchId,
    Usage
      ( Map.fromListWith
          addSpent
          [ ((BucketKey (toEnum (fromIntegral scope)) digest, if kind == 0 then ReadRequest else SubmitRequest), count)
          | (scope, kind, digest, count) <- row.entries
          ]
      )
      row.processSpent
  )
