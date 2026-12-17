-- | What the public process remembers about submissions it dropped, so that
-- a drop answers every later request exactly as an acceptance would. A
-- dropped submission's key is kept with a fingerprint of its normalized
-- answers: the same answers again are answered as received, other answers
-- under the same key as a key conflict. The memory also keeps recent
-- acceptance and replay latencies, which a drop waits out so that its reply
-- takes as long as theirs.
--
-- Everything is held in memory only and never logged or stored. The map is
-- bounded; once it is full, a new drop is answered but not remembered. An
-- entry lives for the time its key can still be presented: a token's
-- maximum age, or the receipt window for a key the page chose.
module Mondo.Public.DropMemory
  ( DropMemory,
    newDropMemory,
    Recalled (..),
    recall,
    remember,
    Latency (..),
    recordLatency,
    waitLike,
    answerFingerprint,
  )
where

import Control.Concurrent (threadDelay)
import Control.Concurrent.STM (TVar, atomically, modifyTVar', newTVarIO, readTVar, readTVarIO, writeTVar)
import Crypto.Hash (Digest, SHA256, hash)
import Data.Map.Strict (Map)
import Data.Map.Strict qualified as Map
import Data.Sequence (Seq)
import Data.Sequence qualified as Seq
import Data.Text (Text)
import Data.Text qualified as Text
import Data.Text.Encoding qualified as Text
import Data.Word (Word64)
import GHC.Clock (getMonotonicTimeNSec)
import Mondo.Public.Automation (DropReason)
import Mondo.Receipt (VisitorKey)

data Entry = Entry !(Digest SHA256) !DropReason !Double

-- | Which kind of reply a drop must take as long as.
data Latency = FirstAcceptance | Replay
  deriving stock (Eq, Ord, Show)

data DropMemory = DropMemory
  { clock :: !(IO Double),
    capacity :: !Int,
    entries :: !(TVar (Map VisitorKey Entry)),
    latencies :: !(TVar (Map Latency (Seq Double))),
    lastSweep :: !(TVar Double)
  }

-- | What the memory knows about a key.
data Recalled
  = -- | The key was dropped with these answers, for this reason.
    SameAnswers !DropReason
  | -- | The key was dropped with other answers.
    OtherAnswers
  deriving stock (Eq, Show)

-- | A memory of at most the given number of keys, reading time in seconds
-- from the given clock.
newDropMemory :: Int -> IO Double -> IO DropMemory
newDropMemory capacity clock = do
  now <- clock
  DropMemory clock capacity <$> newTVarIO Map.empty <*> newTVarIO Map.empty <*> newTVarIO now

-- | The fingerprint of a submission's normalized answers.
answerFingerprint :: [Text] -> Digest SHA256
answerFingerprint = hash . Text.encodeUtf8 . Text.intercalate "\n"

recall :: DropMemory -> VisitorKey -> Digest SHA256 -> IO (Maybe Recalled)
recall memory key fingerprint = do
  now <- memory.clock
  known <- Map.lookup key <$> readTVarIO memory.entries
  pure $ case known of
    Just (Entry kept reason expiry)
      | expiry > now -> Just (if kept == fingerprint then SameAnswers reason else OtherAnswers)
    _ -> Nothing

-- | Remember a dropped key for the given number of seconds.
remember :: DropMemory -> VisitorKey -> Digest SHA256 -> DropReason -> Double -> IO ()
remember memory key fingerprint reason lifetime = do
  now <- memory.clock
  atomically $ do
    previous <- readTVar memory.lastSweep
    current <-
      if now - previous >= 30
        then do
          writeTVar memory.lastSweep now
          Map.filter (\(Entry _ _ expiry) -> expiry > now) <$> readTVar memory.entries
        else readTVar memory.entries
    writeTVar memory.entries $
      if Map.member key current || Map.size current < memory.capacity
        then Map.insert key (Entry fingerprint reason (now + lifetime)) current
        else current

-- | Keep how long one reply of this kind took, the most recent 64 of each.
recordLatency :: DropMemory -> Latency -> Double -> IO ()
recordLatency memory kind seconds =
  atomically $ modifyTVar' memory.latencies (Map.alter (Just . keep . maybe Seq.empty id) kind)
  where
    keep recent = Seq.take 64 (seconds Seq.<| recent)

-- | Wait until a reply that started at the given time has taken as long as
-- one recent reply of this kind, chosen at random. Before any is known, a
-- default range stands in.
waitLike :: DropMemory -> Latency -> Double -> IO ()
waitLike memory kind started = do
  recent <- Map.findWithDefault Seq.empty kind <$> readTVarIO memory.latencies
  pick <- (fromIntegral :: Word64 -> Integer) <$> getMonotonicTimeNSec
  let target
        | Seq.null recent = 0.004 + fromIntegral (pick `mod` (8000 :: Integer)) / 1e6
        | otherwise = Seq.index recent (fromIntegral (pick `mod` fromIntegral (Seq.length recent)))
  now <- memory.clock
  let remaining = target - (now - started)
  if remaining > 0 then threadDelay (ceiling (remaining * 1e6)) else pure ()
