-- | Request-rate limits held in the public process's memory. A refusal costs
-- no database work and depends only on the peer, the headers and the method,
-- so it is the same whether or not the instrument exists, and it is given
-- while the database is unreachable.
--
-- Each client has a token bucket per class: reads (@GET@, @OPTIONS@ and any
-- other method) and submissions (@POST@). A submission also takes a token
-- from one bucket for the whole process. The map of client buckets has a
-- maximum size; once it is full, a client without a bucket shares one
-- overflow bucket for its class. Every 30 seconds the next request removes
-- the buckets that have refilled completely, which no later request can tell
-- apart from a missing bucket.
module Mondo.Public.RateLimit
  ( RateSettings (..),
    RequestClass (..),
    Limiter,
    newLimiter,
    takeRequest,
    trackedBuckets,
    rateLimit,
    monotonicSeconds,
  )
where

import Control.Concurrent.STM (TVar, atomically, newTVarIO, readTVar, readTVarIO, writeTVar)
import Data.Aeson (encode)
import Data.ByteString.Char8 qualified as Char8
import Data.Map.Strict (Map)
import Data.Map.Strict qualified as Map
import GHC.Clock (getMonotonicTimeNSec)
import Mondo.Api.Problem (ProblemCode (RateLimited), problemFor)
import Mondo.Http.Problem (problemType)
import Mondo.Public.ClientKey (ClientKey, TrustedProxies, clientKey)
import Network.HTTP.Types (hContentType, hRetryAfter, mkStatus)
import Network.Wai (Middleware, pathInfo, remoteHost, requestHeaders, requestMethod, responseLBS)

data RateSettings = RateSettings
  { clientSubmissionsPerMinute :: !Int,
    clientReadsPerMinute :: !Int,
    globalSubmissionsPerSecond :: !Int,
    trackedClients :: !Int
  }
  deriving stock (Eq, Show)

data RequestClass = ReadRequest | SubmitRequest
  deriving stock (Eq, Ord, Show)

-- | A bucket's level and the time it was last brought up to date.
data Bucket = Bucket !Double !Double

data Limiter = Limiter
  { settings :: !RateSettings,
    clock :: !(IO Double),
    clients :: !(TVar (Map (ClientKey, RequestClass) Bucket)),
    overflow :: !(TVar (Map RequestClass Bucket)),
    global :: !(TVar Bucket),
    lastSweep :: !(TVar Double)
  }

-- | A limiter reading time, in seconds, from the given clock.
newLimiter :: RateSettings -> IO Double -> IO Limiter
newLimiter settings clock = do
  now <- clock
  Limiter settings clock
    <$> newTVarIO Map.empty
    <*> newTVarIO Map.empty
    <*> newTVarIO (Bucket (globalCapacity settings) now)
    <*> newTVarIO now

monotonicSeconds :: IO Double
monotonicSeconds = (/ 1e9) . fromIntegral <$> getMonotonicTimeNSec

-- | Take one request's tokens, or answer the whole seconds until a retry can
-- succeed. A submission is admitted only when both its client and the
-- process have a token; otherwise neither is taken.
takeRequest :: Limiter -> ClientKey -> RequestClass -> IO (Either Int ())
takeRequest limiter key requestClass = do
  now <- limiter.clock
  atomically $ do
    sweep now
    tracked <- readTVar limiter.clients
    shared <- readTVar limiter.overflow
    let (capacity, rate) = clientBucket limiter.settings requestClass
        existing = Map.lookup (key, requestClass) tracked
        useOverflow = maybe (Map.size tracked >= limiter.settings.trackedClients) (const False) existing
        current
          | useOverflow = Map.findWithDefault (Bucket capacity now) requestClass shared
          | otherwise = maybe (Bucket capacity now) id existing
        clientLevel = refill capacity rate now current
    processLevel <-
      if requestClass == SubmitRequest
        then do
          Bucket level stamp <- readTVar limiter.global
          pure (Just (refill (globalCapacity limiter.settings) (globalRate limiter.settings) now (Bucket level stamp)))
        else pure Nothing
    let clientWait = wait rate clientLevel
        processWait = maybe 0 (wait (globalRate limiter.settings)) processLevel
        admitted = clientLevel >= 1 && maybe True (>= 1) processLevel
        spend level = if admitted then level - 1 else level
        stored = Bucket (spend clientLevel) now
    if useOverflow
      then writeTVar limiter.overflow (Map.insert requestClass stored shared)
      else writeTVar limiter.clients (Map.insert (key, requestClass) stored tracked)
    mapM_ (\level -> writeTVar limiter.global (Bucket (spend level) now)) processLevel
    pure (if admitted then Right () else Left (max 1 (max clientWait processWait)))
  where
    sweep now = do
      previous <- readTVar limiter.lastSweep
      if now - previous >= 30
        then do
          writeTVar limiter.lastSweep now
          tracked <- readTVar limiter.clients
          writeTVar limiter.clients (Map.filterWithKey (\(_, kind) bucket -> not (full kind now bucket)) tracked)
        else pure ()
    full kind now bucket =
      let (capacity, rate) = clientBucket limiter.settings kind
       in refill capacity rate now bucket >= capacity

-- | How many client buckets the limiter holds, overflow excluded.
trackedBuckets :: Limiter -> IO Int
trackedBuckets limiter = Map.size <$> readTVarIO limiter.clients

-- | Refuse a request over its rate with @429 rate_limited@ and
-- @Retry-After@. Probes are never limited.
rateLimit :: TrustedProxies -> Limiter -> Middleware
rateLimit proxies limiter app request reply
  | take 1 (pathInfo request) == ["health"] = app request reply
  | otherwise = do
      let requestClass = if requestMethod request == "POST" then SubmitRequest else ReadRequest
      outcome <- takeRequest limiter (clientKey proxies (remoteHost request) (requestHeaders request)) requestClass
      case outcome of
        Right () -> app request reply
        Left seconds ->
          reply $
            responseLBS
              (mkStatus 429 "Too Many Requests")
              [(hContentType, problemType), (hRetryAfter, Char8.pack (show seconds))]
              (encode (problemFor RateLimited))

clientBucket :: RateSettings -> RequestClass -> (Double, Double)
clientBucket settings = \case
  SubmitRequest -> perMinute settings.clientSubmissionsPerMinute
  ReadRequest -> perMinute settings.clientReadsPerMinute
  where
    perMinute count = (fromIntegral count, fromIntegral count / 60)

globalCapacity :: RateSettings -> Double
globalCapacity settings = fromIntegral settings.globalSubmissionsPerSecond

globalRate :: RateSettings -> Double
globalRate = globalCapacity

refill :: Double -> Double -> Double -> Bucket -> Double
refill capacity rate now (Bucket level stamp) = min capacity (level + max 0 (now - stamp) * rate)

-- | Whole seconds until the level reaches one token.
wait :: Double -> Double -> Int
wait rate level
  | level >= 1 = 0
  | otherwise = ceiling ((1 - level) / rate)
