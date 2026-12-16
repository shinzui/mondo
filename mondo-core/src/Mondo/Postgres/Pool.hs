module Mondo.Postgres.Pool (databaseReachable) where

import Hasql.Decoders qualified as Decode
import Hasql.Encoders qualified as Encode
import Hasql.Pool qualified as Pool
import Hasql.Session qualified as Session
import Hasql.Statement (preparable)
import Kiroku.Store (KirokuStore (..))

databaseReachable :: KirokuStore -> IO Bool
databaseReachable store = do
  answer <- Pool.use store.pool (Session.statement () ping)
  pure $ case answer of
    Right 1 -> True
    _ -> False
  where
    ping =
      preparable
        "SELECT 1"
        Encode.noParams
        (Decode.singleRow (Decode.column (Decode.nonNullable Decode.int4)))
