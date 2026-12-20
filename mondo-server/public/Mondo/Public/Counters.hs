-- | Request outcomes of the public process, counted in memory and stored by
-- instrument, UTC hour and outcome every ten seconds. Every request to a
-- form has exactly one outcome. A first acceptance is counted by the guard
-- in its own transaction, so it is never buffered here. A refusal is
-- counted under the identifier the caller sent, without a lookup; the
-- stored batch keeps only identifiers whose public access is on.
--
-- The buffer holds at most a thousand instruments the handler found between
-- flushes, and apart from them at most a thousand identifiers counted
-- before any lookup, such as a rate-limit refusal, so that invented
-- identifiers cannot displace a real form's counts. A count for any other,
-- and a batch the store refuses, is dropped and added to the loss counter. The same outcomes, with no instrument, go to the
-- @mondo.public.requests@ counter.
module Mondo.Public.Counters
  ( Outcome (..),
    outcomeText,
    Counters,
    newCounters,
    newRateExchangeRecorder,
    OutcomeKey,
    newOutcomeKey,
    reportOutcome,
    reportFound,
    countRequests,
    flushCounters,
    runFlusher,
    bufferedInstruments,
  )
where

import Control.Concurrent (threadDelay)
import Control.Concurrent.STM (TVar, atomically, newTVarIO, readTVar, stateTVar, writeTVar)
import Control.Monad (forever, unless)
import Data.HashMap.Strict qualified as HashMap
import Data.IORef (IORef, modifyIORef', newIORef, readIORef)
import Data.Int (Int64)
import Data.Map.Strict (Map)
import Data.Map.Strict qualified as Map
import Data.Set (Set)
import Data.Set qualified as Set
import Data.Text (Text)
import Data.Time (UTCTime (..), getCurrentTime)
import Data.Vault.Lazy (Vault)
import Data.Vault.Lazy qualified as Vault
import Mondo.App.Config (AppConfig (..))
import Mondo.Instrument.Identity (parseInstrumentId)
import Mondo.Response.Intake (IntakeCount (..))
import Mondo.Results.Intake (saveIntakeCounts)
import Network.HTTP.Types (statusCode)
import Network.Wai (Middleware, pathInfo, requestMethod, responseStatus, vault)
import OpenTelemetry.Attributes (Attribute, Attributes, addAttributes, defaultAttributeLimits, emptyAttributes, toAttribute)
import OpenTelemetry.Metric.Core (Counter, Meter, counterAdd, defaultAdvisoryParameters, meterCreateCounterInt64)

data Outcome
  = Accepted
  | Replayed
  | InvalidAnswers
  | DroppedDecoy
  | DroppedTooFast
  | DroppedWork
  | RefusedToken
  | RefusedOrigin
  | RefusedRate
  | RefusedCap
  | InvalidRequest
  | Unavailable
  | Read
  deriving stock (Eq, Ord, Show)

outcomeText :: Outcome -> Text
outcomeText = \case
  Accepted -> "accepted"
  Replayed -> "replayed"
  InvalidAnswers -> "invalid_answers"
  DroppedDecoy -> "dropped_decoy"
  DroppedTooFast -> "dropped_too_fast"
  DroppedWork -> "dropped_work"
  RefusedToken -> "refused_token"
  RefusedOrigin -> "refused_origin"
  RefusedRate -> "refused_rate"
  RefusedCap -> "refused_cap"
  InvalidRequest -> "invalid_request"
  Unavailable -> "unavailable"
  Read -> "read"

data Counters = Counters
  { buffer :: !(TVar (Map (Text, UTCTime, Text) Int64)),
    instruments :: !(TVar (Set Text)),
    unverified :: !(TVar (Set Text)),
    requests :: !(Counter Int64),
    lost :: !(Counter Int64)
  }

-- | Instruments one interval may hold.
instrumentLimit :: Int
instrumentLimit = 1000

newCounters :: Meter -> IO Counters
newCounters meter =
  Counters
    <$> newTVarIO Map.empty
    <*> newTVarIO Set.empty
    <*> newTVarIO Set.empty
    <*> meterCreateCounterInt64 meter "mondo.public.requests" (Just "{request}") (Just "Public form requests by operation and outcome") defaultAdvisoryParameters
    <*> meterCreateCounterInt64 meter "mondo.public.intake_counts.lost" (Just "{request}") (Just "Request outcomes dropped before they were stored") defaultAdvisoryParameters

newRateExchangeRecorder :: Meter -> IO (Bool -> IO ())
newRateExchangeRecorder meter = do
  counter <- meterCreateCounterInt64 meter "mondo.public.rate_exchanges" (Just "{round}") (Just "Public rate exchange rounds by outcome") defaultAdvisoryParameters
  pure (\ok -> counterAdd counter 1 (attributes [("outcome", toAttribute (if ok then "ok" else "failed" :: Text))]))

-- | What the handler reports about one request: its outcome, and whether it
-- found the form the request named.
data Report = Report !(Maybe Outcome) !Bool

-- | The handler's cell for the report of one request.
newtype OutcomeKey = OutcomeKey (Vault.Key (IORef Report))

newOutcomeKey :: IO OutcomeKey
newOutcomeKey = OutcomeKey <$> Vault.newKey

reportOutcome :: OutcomeKey -> Vault -> Outcome -> IO ()
reportOutcome (OutcomeKey key) cells outcome = mapM_ (`modifyIORef'` \(Report _ found) -> Report (Just outcome) found) (Vault.lookup key cells)

-- | The request named a form that exists and is open to visitors.
reportFound :: OutcomeKey -> Vault -> IO ()
reportFound (OutcomeKey key) cells = mapM_ (`modifyIORef'` \(Report outcome _) -> Report outcome True) (Vault.lookup key cells)

-- | Count each form request once it is answered. The outcome is the one
-- the handler reported, or else follows from the status: the limiter's
-- @429@, the body limit's @413@, a missing form's @404@.
countRequests :: Counters -> OutcomeKey -> Middleware
countRequests counters (OutcomeKey key) app request reply
  | take 1 (pathInfo request) == ["health"] = app request reply
  | otherwise = do
      cell <- newIORef (Report Nothing False)
      app request {vault = Vault.insert key cell (vault request)} $ \response -> do
        Report reported found <- readIORef cell
        now <- getCurrentTime
        let status = statusCode (responseStatus response)
            (operation, outcome) = case requestMethod request of
              "POST" -> ("submit", maybe (fromStatus status) id reported)
              "OPTIONS" -> ("preflight", readOutcome status)
              _ -> ("read", readOutcome status)
            -- Reads and preflights are stored together; a first acceptance
            -- was stored by the guard.
            stored
              | operation /= "submit" = Just Read
              | outcome == Accepted = Nothing
              | otherwise = Just outcome
        counterAdd counters.requests 1 (attributes [("operation", toAttribute (operation :: Text)), ("outcome", toAttribute (outcomeText outcome))])
        case (stored, instrumentOf (pathInfo request)) of
          (Just kept, Just instrument) -> buffer counters found instrument now kept
          _ -> pure ()
        reply response
  where
    instrumentOf = \case
      ["f", raw] | Right _ <- parseInstrumentId raw -> Just raw
      ["f", raw, "form"] | Right _ <- parseInstrumentId raw -> Just raw
      _ -> Nothing
    readOutcome status
      | status == 429 = RefusedRate
      | status < 400 = Read
      | status == 404 || status >= 500 = Unavailable
      | otherwise = InvalidRequest
    fromStatus status
      | status == 429 = RefusedRate
      | status == 403 = RefusedOrigin
      | status == 404 || status >= 500 = Unavailable
      | otherwise = InvalidRequest

attributes :: [(Text, Attribute)] -> Attributes
attributes = addAttributes defaultAttributeLimits emptyAttributes . HashMap.fromList

buffer :: Counters -> Bool -> Text -> UTCTime -> Outcome -> IO ()
buffer counters found instrument now outcome = do
  kept <- atomically $ do
    verified <- readTVar counters.instruments
    unverified <- readTVar counters.unverified
    let admit
          | Set.member instrument verified = pure True
          | found && Set.size verified < instrumentLimit = True <$ writeTVar counters.instruments (Set.insert instrument verified)
          | found = pure False
          | Set.member instrument unverified = pure True
          | Set.size unverified < instrumentLimit = True <$ writeTVar counters.unverified (Set.insert instrument unverified)
          | otherwise = pure False
    admitted <- admit
    if admitted
      then do
        _ <- stateTVar counters.buffer (\counts -> ((), Map.insertWith (+) (instrument, hourOf now, outcomeText outcome) 1 counts))
        pure True
      else pure False
  unless kept (counterAdd counters.lost 1 emptyAttributes)

hourOf :: UTCTime -> UTCTime
hourOf now = now {utctDayTime = fromIntegral (floor (utctDayTime now / 3600) * 3600 :: Integer)}

-- | Store what the buffer holds in one statement and start a new interval.
flushCounters :: AppConfig -> Counters -> IO ()
flushCounters config counters = do
  batch <- atomically $ do
    counts <- readTVar counters.buffer
    writeTVar counters.buffer Map.empty
    writeTVar counters.instruments Set.empty
    writeTVar counters.unverified Set.empty
    pure counts
  unless (Map.null batch) $ do
    saved <- saveIntakeCounts config [IntakeCount instrument hour outcome count | ((instrument, hour, outcome), count) <- Map.toList batch]
    unless saved (counterAdd counters.lost (sum batch) emptyAttributes)

-- | Flush every ten seconds.
runFlusher :: AppConfig -> Counters -> IO a
runFlusher config counters = forever (threadDelay 10000000 >> flushCounters config counters)

-- | Instruments the current interval holds counts for.
bufferedInstruments :: Counters -> IO Int
bufferedInstruments counters = atomically $ (+) <$> (Set.size <$> readTVar counters.instruments) <*> (Set.size <$> readTVar counters.unverified)
