{-# LANGUAGE PackageImports #-}

-- | Request-rate limits held in the public process's memory. A refusal costs
-- no database work and depends only on the peer, the headers and the method,
-- so it is the same whether or not the instrument exists, and it is given
-- while the database is unreachable.
--
-- Each client has a token bucket per class: reads (@GET@, @OPTIONS@ and any
-- other method) and submissions (@POST@). An IPv6 client also takes a token
-- from its /48's bucket, which holds four clients' allowance, so that one
-- end site cannot take a fresh allowance for each of its /64s. A submission
-- also takes a token from one bucket for the whole process. The map of client buckets has a
-- maximum size; once it is full, a client without a bucket shares one
-- overflow bucket for its class. Every 30 seconds the next request removes
-- the buckets that have refilled completely, which no later request can tell
-- apart from a missing bucket.
module Mondo.Public.RateLimit
  ( RateSettings (..),
    RequestClass (..),
    Scope (..),
    BucketKey (..),
    Usage (..),
    Limiter,
    newLimiter,
    newSharingLimiter,
    drainUsage,
    applyUsage,
    usageLifetime,
    addSpent,
    takeRequest,
    trackedBuckets,
    rateLimit,
    monotonicSeconds,
  )
where

import Control.Concurrent.STM (STM, TVar, atomically, modifyTVar', newTVarIO, readTVar, readTVarIO, writeTVar)
import Control.Exception (evaluate)
import Control.Monad (forM_, when)
import Crypto.Hash (SHA256)
import Crypto.MAC.HMAC (HMAC, hmac, hmacGetDigest)
import Data.Aeson (encode)
import Data.ByteString (ByteString)
import Data.ByteString qualified as Bytes
import Data.ByteString.Builder qualified as Builder
import Data.ByteString.Char8 qualified as Char8
import Data.ByteString.Lazy qualified as Lazy
import Data.Int (Int64)
import Data.List (mapAccumL, sortOn)
import Data.Map.Strict (Map)
import Data.Map.Strict qualified as Map
import Data.Maybe (fromMaybe)
import Data.Time (UTCTime)
import Data.Time.Clock.POSIX (utcTimeToPOSIXSeconds)
import GHC.Clock (getMonotonicTimeNSec)
import Mondo.Api.Problem (ProblemCode (RateLimited), problemFor)
import Mondo.Http.Problem (problemType)
import Mondo.Public.ClientKey (ClientKey (..), TrustedProxies, clientKey, networkOf)
import Network.HTTP.Types (hContentType, hRetryAfter, mkStatus)
import Network.Wai (Middleware, pathInfo, remoteHost, requestHeaders, requestMethod, responseLBS)
import "ram" Data.ByteArray qualified as Ram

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

-- | Storage scopes. The order is also the exchange wire encoding.
data Scope = ClientScope | NetworkScope | ClientOverflow | NetworkOverflow
  deriving stock (Eq, Ord, Show, Enum, Bounded)

data BucketKey = BucketKey !Scope !ByteString
  deriving stock (Eq, Ord, Show)

data Usage = Usage
  { buckets :: !(Map (BucketKey, RequestClass) Int64),
    process :: !Int64
  }
  deriving stock (Eq, Show)

data NamedKey = LocalKey !ClientKey | SharedKey !BucketKey
  deriving stock (Eq, Ord)

-- | The oldest spend and the count since that spend.
data Pending = Pending !Double !Int64

data Buffer = Buffer
  { named :: !(Map (BucketKey, RequestClass) Pending),
    shared :: !(Map (BucketKey, RequestClass) Pending),
    pendingGlobal :: !(Maybe Pending)
  }

data Sharing = Sharing !(IO UTCTime) !ByteString !(TVar Buffer)

data Limiter = Limiter
  { settings :: !RateSettings,
    clock :: !(IO Double),
    clients :: !(TVar (Map (NamedKey, RequestClass) Bucket)),
    overflow :: !(TVar (Map (RequestClass, Bool) Bucket)),
    global :: !(TVar Bucket),
    lastSweep :: !(TVar Double),
    sharing :: !(Maybe Sharing)
  }

-- | A limiter reading time, in seconds, from the given clock.
newLimiter :: RateSettings -> IO Double -> IO Limiter
newLimiter settings clock = makeLimiter settings clock Nothing

newSharingLimiter :: RateSettings -> IO Double -> IO UTCTime -> ByteString -> IO Limiter
newSharingLimiter settings clock utc secret = do
  pending <- newTVarIO (Buffer Map.empty Map.empty Nothing)
  makeLimiter settings clock (Just (Sharing utc secret pending))

makeLimiter :: RateSettings -> IO Double -> Maybe Sharing -> IO Limiter
makeLimiter settings clock sharing = do
  now <- clock
  Limiter settings clock
    <$> newTVarIO Map.empty
    <*> newTVarIO Map.empty
    <*> newTVarIO (Bucket (globalCapacity settings) now)
    <*> newTVarIO now
    <*> pure sharing

monotonicSeconds :: IO Double
monotonicSeconds = (/ 1e9) . fromIntegral <$> getMonotonicTimeNSec

-- | A slot selected for an admission or peer debit.
data Slot = Named !NamedKey | Overflow !Bool

slotFor :: Int -> NamedKey -> RequestClass -> Map (NamedKey, RequestClass) Bucket -> Slot
slotFor available key kind tracked
  | available > 0 || Map.member (key, kind) tracked = Named key
  | otherwise = Overflow (keyNetwork key)

slotNetwork :: Slot -> Bool
slotNetwork (Named key) = keyNetwork key
slotNetwork (Overflow network) = network

keyNetwork :: NamedKey -> Bool
keyNetwork (LocalKey (NetworkV6 _)) = True
keyNetwork (SharedKey (BucketKey NetworkScope _)) = True
keyNetwork _ = False

slotBucket :: Double -> Double -> Slot -> RequestClass -> Map (NamedKey, RequestClass) Bucket -> Map (RequestClass, Bool) Bucket -> Bucket
slotBucket capacity now slot kind tracked shared = fromMaybe (Bucket capacity now) existing
  where
    existing = case slot of
      Named key -> Map.lookup (key, kind) tracked
      Overflow network -> Map.lookup (kind, network) shared

writeSlot :: Limiter -> RequestClass -> Slot -> Bucket -> STM ()
writeSlot limiter kind slot bucket = case slot of
  Named key -> modifyTVar' limiter.clients (Map.insert (key, kind) bucket)
  Overflow network -> modifyTVar' limiter.overflow (Map.insert (kind, network) bucket)

-- | Take one request's tokens, or answer the whole seconds until a retry can
-- succeed. All applicable buckets must have a token before any is spent.
takeRequest :: Limiter -> ClientKey -> RequestClass -> IO (Either Int ())
takeRequest limiter key kind = do
  let keys = key : maybe [] pure (networkOf key)
  namedKeys <- case limiter.sharing of
    Nothing -> pure (map LocalKey keys)
    Just (Sharing utc secret _) -> do
      stamp <- utc
      let hour = floor (utcTimeToPOSIXSeconds stamp / 3600) :: Integer
          hourlyKey = mac secret ("mondo-rate-exchange-v1:" <> Char8.pack (show hour))
      traverse (evaluate . SharedKey . shareKey hourlyKey) keys
  now <- limiter.clock
  atomically $ do
    sweep limiter now
    tracked <- readTVar limiter.clients
    shared <- readTVar limiter.overflow
    let choose available named =
          let slot = slotFor available named kind tracked
              remaining = case slot of
                Named _ | Map.notMember (named, kind) tracked -> available - 1
                _ -> available
              (capacity, rate) = bucketOf limiter.settings (slotNetwork slot) kind
              current = bringUpToDate capacity rate now (slotBucket capacity now slot kind tracked shared)
           in (remaining, (slot, rate, current))
        (_, scopes) = mapAccumL choose (limiter.settings.trackedClients - Map.size tracked) namedKeys
    processBucket <-
      if kind == SubmitRequest
        then Just . bringUpToDate (globalCapacity limiter.settings) (globalRate limiter.settings) now <$> readTVar limiter.global
        else pure Nothing
    let waits = [wait rate level | (_, rate, Bucket level _) <- scopes] <> maybe [] (\(Bucket level _) -> [wait (globalRate limiter.settings) level]) processBucket
        admitted = all (== 0) waits
        spend (Bucket level stamp) = Bucket (if admitted then level - 1 else level) stamp
    forM_ scopes $ \(slot, _, bucket) -> writeSlot limiter kind slot (spend bucket)
    forM_ processBucket (writeTVar limiter.global . spend)
    when admitted $ forM_ limiter.sharing $ \(Sharing _ _ pending) ->
      modifyTVar' pending (recordUsage limiter.settings.trackedClients now kind [slot | (slot, _, _) <- scopes])
    pure (if admitted then Right () else Left (max 1 (maximum waits)))

mac :: ByteString -> ByteString -> ByteString
mac key body = Ram.convert (hmacGetDigest (hmac key body :: HMAC SHA256))

shareKey :: ByteString -> ClientKey -> BucketKey
shareKey hourlyKey key = BucketKey scope (Bytes.take 16 (mac hourlyKey input))
  where
    scope = case key of
      NetworkV6 _ -> NetworkScope
      _ -> ClientScope
    input =
      Lazy.toStrict
        ( Builder.toLazyByteString
            ( case key of
                ClientV4 value -> Builder.word8 0 <> Builder.word32BE value
                ClientV6 value -> Builder.word8 1 <> Builder.word64BE value
                NetworkV6 value -> Builder.word8 2 <> Builder.word64BE value
                ClientUnknown -> Builder.word8 3
                ClientLocal -> Builder.word8 4
            )
        )

sweep :: Limiter -> Double -> STM ()
sweep limiter now = do
  previous <- readTVar limiter.lastSweep
  when (now - previous >= 30) $ do
    writeTVar limiter.lastSweep now
    modifyTVar' limiter.clients (Map.filterWithKey (\key bucket -> not (full key bucket)))
  where
    full (key, kind) bucket =
      let (capacity, rate) = bucketOf limiter.settings (keyNetwork key) kind
       in refill capacity rate now bucket >= capacity

usageLifetime :: Double
usageLifetime = 60

fresh :: Double -> Pending -> Bool
fresh now (Pending oldest _) = now - oldest < usageLifetime

addSpent :: Int64 -> Int64 -> Int64
addSpent left right = left + min right (maxBound - left)

recordUsage :: Int -> Double -> RequestClass -> [Slot] -> Buffer -> Buffer
recordUsage limit now kind slots buffer =
  (foldl' record buffer slots)
    { pendingGlobal = if kind == SubmitRequest then Just (increment buffer.pendingGlobal) else buffer.pendingGlobal
    }
  where
    increment (Just pending@(Pending oldest count))
      | fresh now pending = Pending (min oldest now) (addSpent count 1)
    increment _ = Pending now 1
    record current (Named (SharedKey key))
      | Map.size current.named < limit || Map.member (key, kind) current.named =
          current {named = Map.alter (Just . increment) (key, kind) current.named}
    record current (Overflow network) =
      let key = BucketKey (if network then NetworkOverflow else ClientOverflow) Bytes.empty
       in current {shared = Map.alter (Just . increment) (key, kind) current.shared}
    record current _ = current

-- | Remove fresh spends oldest first, with a stable tie break by key.
-- Process-wide spending has its own slot and always drains independently.
drainUsage :: Limiter -> Int -> IO (Maybe (Double, Usage))
drainUsage limiter limit = case limiter.sharing of
  Nothing -> pure Nothing
  Just (Sharing _ _ pending) -> do
    now <- limiter.clock
    atomically $ do
      buffer <- readTVar pending
      let named = Map.filter (fresh now) buffer.named
          shared = Map.filter (fresh now) buffer.shared
          chosen = take limit (sortOn (\(_, Pending oldest _) -> oldest) (Map.toAscList (Map.union named shared)))
          global = filter (fresh now) (maybe [] pure buffer.pendingGlobal)
          debits = Map.fromList [(key, count) | (key, Pending _ count) <- chosen]
          removeChosen = foldl' (flip Map.delete)
      writeTVar pending (Buffer (removeChosen named (map fst chosen)) (removeChosen shared (map fst chosen)) Nothing)
      pure $ case map snd chosen <> global of
        [] -> Nothing
        spends -> Just (minimum [oldest | Pending oldest _ <- spends], Usage debits (sum [count | Pending _ count <- global]))

-- | Refill on the receiving clock and charge one peer's publication.
applyUsage :: Limiter -> Int -> Usage -> IO ()
applyUsage limiter interval usage = forM_ limiter.sharing $ \_ -> do
  now <- limiter.clock
  atomically $ do
    sweep limiter now
    forM_ (Map.toAscList usage.buckets) $ \((key@(BucketKey scope _), kind), count) -> do
      tracked <- readTVar limiter.clients
      shared <- readTVar limiter.overflow
      let slot = case scope of
            ClientOverflow -> Overflow False
            NetworkOverflow -> Overflow True
            _ -> slotFor (limiter.settings.trackedClients - Map.size tracked) (SharedKey key) kind tracked
          (capacity, rate) = bucketOf limiter.settings (slotNetwork slot) kind
      writeSlot limiter kind slot (debit now capacity rate count (slotBucket capacity now slot kind tracked shared))
    when (usage.process > 0) $
      modifyTVar' limiter.global (debit now (globalCapacity limiter.settings) (globalRate limiter.settings) usage.process)
  where
    debit now capacity rate count bucket =
      let Bucket level stamp = bringUpToDate capacity rate now bucket
          ceilingCount = ceiling (capacity + 2 * fromIntegral interval * rate) :: Integer
          spent = fromIntegral (min ceilingCount (toInteger count))
       in Bucket (max (-8 * capacity) (level - spent)) stamp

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

-- | A network's bucket holds this many clients' allowance.
networkShare :: Double
networkShare = 4

bucketOf :: RateSettings -> Bool -> RequestClass -> (Double, Double)
bucketOf settings network kind =
  let (capacity, rate) = clientBucket settings kind
      share = if network then networkShare else 1
   in (capacity * share, rate * share)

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

bringUpToDate :: Double -> Double -> Double -> Bucket -> Bucket
bringUpToDate capacity rate now bucket@(Bucket _ stamp) =
  Bucket (refill capacity rate now bucket) (max now stamp)

-- | Whole seconds until the level reaches one token.
wait :: Double -> Double -> Int
wait rate level
  | level >= 1 = 0
  | otherwise = ceiling ((1 - level) / rate)
