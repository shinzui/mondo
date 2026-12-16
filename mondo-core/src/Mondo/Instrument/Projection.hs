module Mondo.Instrument.Projection
  ( InstrumentSubscription (..),
    resolveInstrumentSubscription,
    projectInstrumentEvent,
  )
where

import Data.Foldable (toList)
import Data.List (find)
import Data.Text (Text)
import Effectful (Eff)
import Keiro.Projection (AsyncProjection, CatalogAsyncApplyOutcome, applyAsyncProjectionFromCatalog)
import Keiro.Projection.Catalog
  ( AsyncProjectionRegistration (..),
    ProjectionDefinition (..),
    ProjectionHandler (..),
    ProjectionId,
    ProjectionSet (..),
  )
import Keiro.Stream (categoryName)
import Kiroku.Store.Subscription.Types (MissingCheckpointPolicy, SubscriptionName (..))
import Kiroku.Store.Transaction (runTransaction)
import Kiroku.Store.Types (CategoryName, RecordedEvent)
import Mondo.App.Config (AppConfig (..))
import Mondo.Generated.ProjectionCatalog (instrumentWriterProjectionSet, projectionCatalogAsyncRegistrations)
import Mondo.Instrument.Event (instrumentCategory)
import Mondo.Postgres.Runner (StoreEffects)

data InstrumentSubscription = InstrumentSubscription
  { projectionId :: !ProjectionId,
    projection :: !AsyncProjection,
    name :: !Text,
    subscriptionName :: !SubscriptionName,
    category :: !CategoryName,
    missingCheckpoint :: !MissingCheckpointPolicy
  }

resolveInstrumentSubscription :: Either Text InstrumentSubscription
resolveInstrumentSubscription =
  case [ (definition.projectionId, apply)
       | definition <- toList instrumentWriterProjectionSet.projectionDefinitions,
         AsyncHandler apply _ _ _ <- toList definition.handlers
       ] of
    [(projectionId, projection)] ->
      case find (\entry -> entry.projectionId == projectionId) projectionCatalogAsyncRegistrations of
        Just registration ->
          Right $
            InstrumentSubscription
              { projectionId,
                projection,
                name = registration.subscriptionName,
                subscriptionName = SubscriptionName registration.subscriptionName,
                category = categoryName instrumentCategory,
                missingCheckpoint = registration.checkpointOnMissing
              }
        Nothing -> Left "The instrument writer has no registered subscription."
    _ -> Left "The instrument writer requires one catalogued subscription handler."

projectInstrumentEvent ::
  AppConfig ->
  InstrumentSubscription ->
  RecordedEvent ->
  Eff StoreEffects CatalogAsyncApplyOutcome
projectInstrumentEvent config subscription event =
  runTransaction $
    applyAsyncProjectionFromCatalog config.catalog subscription.projectionId subscription.projection event
