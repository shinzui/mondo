module Mondo.Response.ReadModel (resolveResponseViewDelivery, deliverResponseView) where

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
import Mondo.Generated.ProjectionCatalog (projectionCatalogAsyncRegistrations, responseViewWriterProjectionSet)
import Mondo.Postgres.Runner (StoreEffects)
import Mondo.Response.Generated.EventStream (responseCategory)

resolveResponseViewDelivery :: Either Text (ProjectionId, AsyncProjection, Text, SubscriptionName, CategoryName, MissingCheckpointPolicy)
resolveResponseViewDelivery =
  case [ (definition.projectionId, apply)
       | definition <- toList responseViewWriterProjectionSet.projectionDefinitions,
         AsyncHandler apply _ _ _ <- toList definition.handlers
       ] of
    [(projectionId, projection)] ->
      case find (\entry -> entry.projectionId == projectionId) projectionCatalogAsyncRegistrations of
        Just registration -> Right (projectionId, projection, registration.subscriptionName, SubscriptionName registration.subscriptionName, categoryName responseCategory, registration.checkpointOnMissing)
        Nothing -> Left "The response view has no registered subscription."
    _ -> Left "The response view requires one catalogued subscription handler."

deliverResponseView :: AppConfig -> ProjectionId -> AsyncProjection -> RecordedEvent -> Eff StoreEffects CatalogAsyncApplyOutcome
deliverResponseView config projectionId projection event =
  runTransaction (applyAsyncProjectionFromCatalog config.catalog projectionId projection event)
