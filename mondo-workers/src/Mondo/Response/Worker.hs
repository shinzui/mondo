module Mondo.Response.Worker (responseExpiryProcessor, responseViewProcessor) where

import Control.Concurrent (threadDelay)
import Effectful (Eff, IOE, liftIO, (:>))
import Keiro.Codec (Codec (..))
import Keiro.Projection (CatalogAsyncApplyOutcome (..))
import Keiro.Stream (categoryName)
import Keiro.Telemetry (recordSubscriptionOutcome, withSubscriptionProcessSpan)
import Kiroku.Store.Subscription.Types (SubscriptionName (..), SubscriptionTarget (..))
import Kiroku.Store.Types (RecordedEvent (..))
import Mondo.App.Config (AppConfig (..))
import Mondo.Invitation.Command
import Mondo.Postgres.Runner (runStore)
import Mondo.Response.Expiration (expireResponseForInvitation)
import Mondo.Response.ReadModel (deliverResponseView, resolveResponseViewDelivery)
import Shibuya.Adapter.Kiroku (KirokuAdapterConfig (..), defaultKirokuAdapterConfig, kirokuAdapter, kirokuProcessor)
import Shibuya.App (QueueProcessor)
import Shibuya.Core.Ack (AckDecision (..), HaltReason (..))
import Shibuya.Core.Ingested (Message (..))
import Shibuya.Core.Types (Envelope (..))
import Shibuya.Telemetry.Correlation (TraceCorrelation (..))

responseExpiryProcessor :: (IOE :> es) => AppConfig -> Eff es (QueueProcessor es)
responseExpiryProcessor config = do
  let name = "mondo-expire-responses"
      subscription = defaultKirokuAdapterConfig (SubscriptionName name) (Category (categoryName invitationCategory))
  adapter <- kirokuAdapter config.store subscription
  pure $ kirokuProcessor adapter $ \ingested -> liftIO $
    withSubscriptionProcessSpan (Just config.tracer) LinkOnly name ingested.envelope $ \spanContext -> do
      let event = ingested.envelope.payload
      verdict <- case invitationEventCodec.decode event.eventType event.payload of
        Right decoded -> maybe (pure AckOk) expire (endingInvitation decoded)
        Left _ -> pure (AckHalt (HaltFatal "Invalid stored Invitation event."))
      recordSubscriptionOutcome spanContext verdict
      pure verdict
  where
    expire invitation =
      expireResponseForInvitation config invitation >>= \case
        Right _ -> pure AckOk
        Left () -> threadDelay 1000000 >> expire invitation

endingInvitation :: InvitationEvent -> Maybe InvitationId
endingInvitation = \case
  InvitationRevoked event -> Just event.invitationId
  InvitationDeclined event -> Just event.invitationId
  InvitationExpired event -> Just event.invitationId
  InvitationExpiredOnClose event -> Just event.invitationId
  _ -> Nothing

responseViewProcessor :: (IOE :> es) => AppConfig -> Eff es (QueueProcessor es)
responseViewProcessor config = do
  (identity, projection, name, subscription, category, checkpoint) <-
    either (liftIO . fail . show) pure resolveResponseViewDelivery
  let settings = (defaultKirokuAdapterConfig subscription (Category category)) {missingCheckpointPolicy = checkpoint}
      apply event =
        runStore config.store (deliverResponseView config identity projection event) >>= \case
          Right CatalogAsyncApplied -> pure AckOk
          Right CatalogAsyncDuplicate -> pure AckOk
          Right CatalogAsyncFenced {} -> threadDelay 250000 >> apply event
          Left _ -> threadDelay 1000000 >> apply event
          _ -> pure (AckHalt (HaltFatal "Response view is unavailable."))
  adapter <- kirokuAdapter config.store settings
  pure $ kirokuProcessor adapter $ \ingested -> liftIO $
    withSubscriptionProcessSpan (Just config.tracer) LinkOnly name ingested.envelope $ \spanContext -> do
      verdict <- apply ingested.envelope.payload
      recordSubscriptionOutcome spanContext verdict
      pure verdict
