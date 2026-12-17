-- | The daily cap on a public instrument's visitor responses, counted in the
-- append transaction. Admissions are serialized per instrument by a
-- transaction advisory lock, so the day's total read after the lock is the
-- total every earlier admission committed. The day is the UTC day of the
-- database clock read after the lock.
module Mondo.Response.Intake
  ( Admission (..),
    lockIntake,
    admitWithinCap,
    recordAdmission,
    secondsUntilNextUtcDay,
  )
where

import Data.Functor.Contravariant ((>$<))
import Data.Int (Int64)
import Data.Time (Day, NominalDiffTime, UTCTime (..), addDays, diffUTCTime)
import Hasql.Decoders qualified as Decode
import Hasql.Encoders qualified as Encode
import Hasql.Statement (preparable)
import Hasql.Transaction qualified as Tx
import Mondo.Generated.Nominals (InstrumentId, instrumentIdText)
import Numeric.Natural (Natural)

data Admission
  = -- | Room remains: the hour and UTC day to count it in, and whether this
    -- admission reaches the cap.
    Admitted !UTCTime !Day !Bool
  | -- | The cap is reached; a retry can succeed after this many seconds.
    AtCap !Int
  deriving stock (Eq, Show)

-- | Serialize admissions for one instrument until the transaction ends.
-- Every caller takes the instrument's state row first, then this lock.
lockIntake :: InstrumentId -> Tx.Transaction ()
lockIntake instrument =
  Tx.statement (instrumentIdText instrument) $
    preparable
      "SELECT pg_advisory_xact_lock(hashtextextended('mondo.public-intake:' || $1, 0))"
      (Encode.param (Encode.nonNullable Encode.text))
      Decode.noResult

-- | Whether one more response fits under the cap today. Call it after
-- 'lockIntake'. A lowered cap admits nothing while the day's total meets or
-- exceeds it.
admitWithinCap :: InstrumentId -> Natural -> Tx.Transaction Admission
admitWithinCap instrument cap = do
  now <-
    Tx.statement () $
      preparable "SELECT clock_timestamp()" Encode.noParams (Decode.singleRow (Decode.column (Decode.nonNullable Decode.timestamptz)))
  let today = utctDay now
  total <-
    Tx.statement (instrumentIdText instrument, UTCTime today 0, UTCTime (addDays 1 today) 0) $
      preparable
        "SELECT coalesce(sum(count), 0)::bigint FROM mondo.public_intake_counts WHERE instrument_id = $1 AND outcome = 'accepted' AND hour >= $2 AND hour < $3"
        ( ((\(value, _, _) -> value) >$< Encode.param (Encode.nonNullable Encode.text))
            <> ((\(_, value, _) -> value) >$< Encode.param (Encode.nonNullable Encode.timestamptz))
            <> ((\(_, _, value) -> value) >$< Encode.param (Encode.nonNullable Encode.timestamptz))
        )
        (Decode.singleRow (Decode.column (Decode.nonNullable Decode.int8)))
  pure $
    if fromIntegral total >= cap
      then AtCap (secondsUntilNextUtcDay now)
      else Admitted (hourOf now) today (fromIntegral (total + 1 :: Int64) == cap)

-- | Count one acceptance in its hour.
recordAdmission :: InstrumentId -> UTCTime -> Tx.Transaction ()
recordAdmission instrument hour =
  Tx.statement (instrumentIdText instrument, hour) $
    preparable
      "INSERT INTO mondo.public_intake_counts (instrument_id, hour, outcome, count) VALUES ($1, $2, 'accepted', 1) ON CONFLICT (instrument_id, hour, outcome) DO UPDATE SET count = mondo.public_intake_counts.count + 1"
      ( (fst >$< Encode.param (Encode.nonNullable Encode.text))
          <> (snd >$< Encode.param (Encode.nonNullable Encode.timestamptz))
      )
      Decode.noResult

hourOf :: UTCTime -> UTCTime
hourOf now = now {utctDayTime = fromIntegral (floor (utctDayTime now / 3600) * 3600 :: Integer)}

-- | Whole seconds until the next UTC midnight, at least one.
secondsUntilNextUtcDay :: UTCTime -> Int
secondsUntilNextUtcDay now =
  max 1 (ceiling (diffUTCTime (UTCTime (addDays 1 (utctDay now)) 0) now :: NominalDiffTime))
