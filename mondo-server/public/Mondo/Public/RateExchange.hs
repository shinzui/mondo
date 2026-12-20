{-# LANGUAGE TypeFamilies #-}

-- | Periodic exchange of local admissions. Requests never call this effect.
module Mondo.Public.RateExchange
  ( ReplicaId (..),
    newReplicaId,
    Publication (..),
    ExchangeUnavailable (..),
    ExchangeBackend (..),
    ExchangeSettings (..),
    RateExchange (..),
    exchangeUsage,
    runRateExchangeLocal,
    ExchangeHub,
    MemoryFailure (..),
    newExchangeHub,
    failNextRound,
    runRateExchangeMemory,
    receiveUnseen,
    receiveBudget,
    Exchanger,
    newExchanger,
    exchangeOnce,
    runExchanger,
  )
where

import Control.Concurrent (threadDelay)
import Control.Concurrent.STM (TVar, atomically, newTVarIO, readTVar, writeTVar)
import Control.Monad (forever)
import Crypto.Random (getRandomBytes)
import Data.ByteString (ByteString)
import Data.IORef (IORef, newIORef, readIORef, writeIORef)
import Data.List (sortOn)
import Data.Map.Strict (Map)
import Data.Map.Strict qualified as Map
import Effectful (Dispatch (Dynamic), DispatchOf, Eff, Effect, IOE, liftIO, (:>))
import Effectful.Dispatch.Dynamic (interpret_, send)
import Effectful.Exception (mask_)
import Mondo.Public.RateLimit (Limiter, Usage, applyUsage, drainUsage, usageLifetime)

newtype ReplicaId = ReplicaId ByteString
  deriving stock (Eq)

newReplicaId :: IO ReplicaId
newReplicaId = ReplicaId <$> getRandomBytes 16

data Publication = Publication !ByteString !Usage

data ExchangeUnavailable = ExchangeUnavailable

data ExchangeBackend = ExchangeNone | ExchangePostgres
  deriving stock (Eq, Show)

data ExchangeSettings = ExchangeSettings
  { backend :: !ExchangeBackend,
    seconds :: !Int,
    entries :: !Int
  }
  deriving stock (Eq, Show)

data RateExchange :: Effect where
  ExchangeUsage :: Maybe Publication -> RateExchange m (Either ExchangeUnavailable [Usage])

type instance DispatchOf RateExchange = Dynamic

exchangeUsage :: (RateExchange :> es) => Maybe Publication -> Eff es (Either ExchangeUnavailable [Usage])
exchangeUsage = send . ExchangeUsage

runRateExchangeLocal :: Eff (RateExchange : es) a -> Eff es a
runRateExchangeLocal = interpret_ (\(ExchangeUsage _) -> pure (Right []))

-- | Interpreters and their caller run one sequential round at a time.
-- The caller masks delivery through application of the returned batches.
receiveUnseen ::
  IO Double ->
  IORef (Map ByteString Double) ->
  ([ByteString] -> IO (Maybe [(ByteString, Usage)])) ->
  IO (Either ExchangeUnavailable [Usage])
receiveUnseen clock seen trade = do
  now <- clock
  live <- Map.filter (\stamp -> now - stamp < usageLifetime) <$> readIORef seen
  reply <- trade (Map.keys live)
  case reply of
    Nothing -> pure (Left ExchangeUnavailable)
    Just batches -> do
      delivered <- clock
      writeIORef seen (foldl' (\ids (batch, _) -> Map.insert batch delivered ids) live batches)
      pure (Right (map snd batches))

receiveBudget :: [ByteString] -> Int
receiveBudget seen = max 0 (min 16 (2048 - length seen))

data MemoryFailure = FailedWrite | LostReply

data Stored = Stored !ReplicaId !Double !Usage

data ExchangeHub = ExchangeHub !(IO Double) !(TVar (Map ByteString Stored)) !(TVar (Maybe MemoryFailure))

newExchangeHub :: IO Double -> IO ExchangeHub
newExchangeHub clock = ExchangeHub clock <$> newTVarIO Map.empty <*> newTVarIO Nothing

failNextRound :: ExchangeHub -> MemoryFailure -> IO ()
failNextRound (ExchangeHub _ _ nextFailure) failure = atomically (writeTVar nextFailure (Just failure))

runRateExchangeMemory :: (IOE :> es) => ExchangeHub -> ReplicaId -> Eff (RateExchange : es) a -> Eff es a
runRateExchangeMemory (ExchangeHub clock publications nextFailure) replica action = do
  seen <- liftIO (newIORef Map.empty)
  interpret_ (\(ExchangeUsage outgoing) -> liftIO (receiveUnseen clock seen (trade outgoing))) action
  where
    trade outgoing seen = do
      now <- clock
      atomically $ do
        failure <- readTVar nextFailure
        writeTVar nextFailure Nothing
        case failure of
          Just FailedWrite -> pure Nothing
          _ -> do
            retained <- Map.filter (\(Stored _ stamp _) -> now - stamp < 2 * usageLifetime) <$> readTVar publications
            let published = case outgoing of
                  Nothing -> retained
                  Just (Publication batch usage) -> Map.insertWith (\_ old -> old) batch (Stored replica now usage) retained
                peers =
                  [ (stamp, batch, usage)
                  | (batch, Stored sender stamp usage) <- Map.toAscList published,
                    sender /= replica,
                    now - stamp < usageLifetime,
                    batch `notElem` seen
                  ]
            writeTVar publications published
            pure $ case failure of
              Just LostReply -> Nothing
              _ -> Just [(batch, usage) | (_, batch, usage) <- take (receiveBudget seen) (sortOn (\(stamp, _, _) -> stamp) peers)]

data Exchanger = Exchanger
  { limiter :: !Limiter,
    settings :: !ExchangeSettings,
    clock :: !(IO Double),
    pending :: !(IORef (Maybe (Double, Publication))),
    record :: !(Bool -> IO ())
  }

newExchanger :: Limiter -> ExchangeSettings -> IO Double -> (Bool -> IO ()) -> IO Exchanger
newExchanger limiter settings clock record = do
  pending <- newIORef Nothing
  pure (Exchanger limiter settings clock pending record)

exchangeOnce :: (RateExchange :> es, IOE :> es) => Exchanger -> Eff es Bool
exchangeOnce exchanger = mask_ $ do
  outgoing <- liftIO $ do
    now <- exchanger.clock
    pending <- readIORef exchanger.pending
    case pending of
      Just (oldest, publication) | now - oldest < usageLifetime -> pure (Just publication)
      _ -> do
        drained <- drainUsage exchanger.limiter exchanger.settings.entries
        publication <-
          traverse
            ( \(oldest, usage) -> do
                batch <- getRandomBytes 16
                pure (oldest, Publication batch usage)
            )
            drained
        writeIORef exchanger.pending publication
        pure (snd <$> publication)
  result <- exchangeUsage outgoing
  liftIO $ do
    case result of
      Left ExchangeUnavailable -> exchanger.record False >> pure False
      Right batches -> do
        mapM_ (applyUsage exchanger.limiter exchanger.settings.seconds) batches
        writeIORef exchanger.pending Nothing
        exchanger.record True
        pure True

runExchanger :: (RateExchange :> es, IOE :> es) => Exchanger -> Eff es a
runExchanger exchanger = forever $ do
  liftIO (threadDelay (1000000 * exchanger.settings.seconds))
  exchangeOnce exchanger
