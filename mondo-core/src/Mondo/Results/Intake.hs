-- | The owner's report of a public instrument's intake: requests by UTC hour
-- and outcome. Accepted totals follow the instrument's disclosure policy, and
-- no breakdown is shown that would reveal a suppressed count.
module Mondo.Results.Intake
  ( IntakeReport (..),
    IntakeHour (..),
    instrumentIntake,
    discloseIntake,
    saveIntakeCounts,
  )
where

import Data.Functor.Contravariant ((>$<))
import Data.List (sortOn)
import Data.Map.Strict (Map)
import Data.Map.Strict qualified as Map
import Data.Text (Text)
import Data.Time (UTCTime)
import Hasql.Decoders qualified as Decode
import Hasql.Encoders qualified as Encode
import Hasql.Statement (preparable)
import Hasql.Transaction qualified as Tx
import Kiroku.Store.Transaction (runTransaction)
import Mondo.App.Config (AppConfig (..))
import Mondo.Instrument.Identity (InstrumentId, instrumentIdText)
import Mondo.Postgres.Runner (runStore)
import Mondo.Response.Intake (IntakeCount, mergeIntakeCounts)
import Mondo.Results.Policy (Disclosure, allowsBreakdown, disclosedCount)
import Mondo.Results.Reader (ResultsError, instrumentReader, readSnapshot)
import Mondo.Subject (Caller)
import Numeric.Natural (Natural)

data IntakeReport = IntakeReport
  { -- | Accepted visitor responses in the range, when disclosable.
    accepted :: !(Maybe Natural),
    hours :: ![IntakeHour]
  }
  deriving stock (Eq, Show)

data IntakeHour = IntakeHour
  { hour :: !UTCTime,
    -- | Accepted in this hour, when every hour's count is disclosable.
    accepted :: !(Maybe Natural),
    -- | The other outcomes. Replays are left out with the hourly accepted
    -- counts, since they would show that an hour had a response.
    outcomes :: !(Map Text Natural)
  }
  deriving stock (Eq, Show)

-- | Counts for UTC hours from @from@ (inclusive) to @to@ (exclusive).
instrumentIntake :: AppConfig -> Caller -> InstrumentId -> UTCTime -> UTCTime -> IO (Either ResultsError IntakeReport)
instrumentIntake config caller instrument from to =
  readSnapshot config ["instrument_authority"] $
    instrumentReader caller instrument $ \_ disclosure ->
      Right . discloseIntake disclosure <$> readCounts
  where
    readCounts =
      Tx.statement (instrumentIdText instrument, from, to) $
        preparable
          "SELECT hour, outcome, count FROM mondo.public_intake_counts WHERE instrument_id = $1 AND hour >= $2 AND hour < $3 ORDER BY hour, outcome"
          ( ((\(value, _, _) -> value) >$< Encode.param (Encode.nonNullable Encode.text))
              <> ((\(_, value, _) -> value) >$< Encode.param (Encode.nonNullable Encode.timestamptz))
              <> ((\(_, _, value) -> value) >$< Encode.param (Encode.nonNullable Encode.timestamptz))
          )
          ( Decode.rowList
              ( (,,)
                  <$> Decode.column (Decode.nonNullable Decode.timestamptz)
                  <*> Decode.column (Decode.nonNullable Decode.text)
                  <*> (fromIntegral <$> Decode.column (Decode.nonNullable Decode.int8))
              )
          )

-- | Apply the disclosure policy to stored counts.
discloseIntake :: Disclosure -> [(UTCTime, Text, Natural)] -> IntakeReport
discloseIntake disclosure rows =
  IntakeReport
    { accepted = disclosedCount disclosure (sum acceptedByHour),
      hours =
        [ IntakeHour
            { hour,
              accepted = if breakdown then Just (Map.findWithDefault 0 "accepted" counts) else Nothing,
              outcomes = Map.filterWithKey (\outcome _ -> outcome /= "accepted" && (breakdown || outcome /= "replayed")) counts
            }
        | (hour, counts) <- sortOn fst (Map.toList byHour)
        ]
    }
  where
    byHour = Map.fromListWith (Map.unionWith (+)) [(hour, Map.singleton outcome count) | (hour, outcome, count) <- rows]
    acceptedByHour = map (Map.findWithDefault 0 "accepted") (Map.elems byHour)
    breakdown = allowsBreakdown disclosure acceptedByHour

-- | Store a batch of counts in one statement; 'False' when it failed.
saveIntakeCounts :: AppConfig -> [IntakeCount] -> IO Bool
saveIntakeCounts config counts =
  either (const False) (const True) <$> runStore config.store (runTransaction (mergeIntakeCounts counts))
