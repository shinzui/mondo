module Mondo.Instrument.Worker (instrumentProcessor) where

import Control.Concurrent (threadDelay)
import Data.Text qualified as Text
import Effectful (Eff, IOE, liftIO, (:>))
import Keiro.Codec (Codec (..))
import Keiro.Projection (CatalogAsyncApplyOutcome (..))
import Keiro.Telemetry (recordSubscriptionOutcome, withSubscriptionProcessSpan)
import Kiroku.Store.Subscription.Types (SubscriptionTarget (..))
import Kiroku.Store.Types (RecordedEvent (..))
import Mondo.App.Config (AppConfig (..))
import Mondo.Instrument.Event (instrumentEventCodec)
import Mondo.Instrument.Projection
import Mondo.Postgres.Runner (runStore)
import Shibuya.Adapter.Kiroku (KirokuAdapterConfig (..), defaultKirokuAdapterConfig, kirokuAdapter, kirokuProcessor)
import Shibuya.App (QueueProcessor)
import Shibuya.Core.Ack (AckDecision (..), HaltReason (..))
import Shibuya.Core.Ingested (Message (..))
import Shibuya.Core.Types (Envelope (..))
import Shibuya.Telemetry.Correlation (TraceCorrelation (..))

instrumentProcessor :: (IOE :> es) => AppConfig -> Eff es (QueueProcessor es)
instrumentProcessor config = do
  subscription <- either (liftIO . fail . Text.unpack) pure resolveInstrumentSubscription
  let adapterConfig =
        (defaultKirokuAdapterConfig subscription.subscriptionName (Category subscription.category))
          { missingCheckpointPolicy = subscription.missingCheckpoint
          }
  adapter <- kirokuAdapter config.store adapterConfig
  pure (kirokuProcessor adapter (liftIO . deliver config subscription))

deliver :: AppConfig -> InstrumentSubscription -> Message es RecordedEvent -> IO AckDecision
deliver config subscription ingested =
  withSubscriptionProcessSpan (Just config.tracer) LinkOnly subscription.name ingested.envelope $ \deliverySpan -> do
    let event = ingested.envelope.payload
    decision <- case instrumentEventCodec.decode event.eventType event.payload of
      Left _ -> pure (AckHalt (HaltFatal "Invalid stored Instrument event."))
      Right _ -> project event
    recordSubscriptionOutcome deliverySpan decision
    pure decision
  where
    project event = do
      result <- runStore config.store (projectInstrumentEvent config subscription event)
      case result of
        Right CatalogAsyncApplied -> pure AckOk
        Right CatalogAsyncDuplicate -> pure AckOk
        Right CatalogAsyncFenced {} -> threadDelay 250000 >> project event
        Left _ -> threadDelay 1000000 >> project event
        _ -> pure (AckHalt (HaltFatal "Instrument projection is unavailable."))
