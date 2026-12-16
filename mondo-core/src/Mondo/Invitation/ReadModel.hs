module Mondo.Invitation.ReadModel
  ( InvitationViewRow (..),
    queryMyInvitations,
    deliverInvitationView,
    resolveInvitationViewDelivery,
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
import Keiro.ReadModel (ReadModelError, runQuery)
import Keiro.Stream (categoryName)
import Kiroku.Store.Subscription.Types (MissingCheckpointPolicy, SubscriptionName (..))
import Kiroku.Store.Transaction (runTransaction)
import Kiroku.Store.Types (CategoryName, RecordedEvent)
import Mondo.App.Config (AppConfig (..))
import Mondo.Generated.ProjectionCatalog (invitationViewWriterProjectionSet, projectionCatalogAsyncRegistrations)
import Mondo.Invitation.Generated.EventStream (invitationCategory)
import Mondo.InvitationView.Generated.ReadModel (invitationViewReadModel)
import Mondo.InvitationView.ReadModelHoles (InvitationViewQueryResult, InvitationViewRow (..))
import Mondo.Postgres.Runner (StoreEffects)
import Mondo.Subject (Caller (..))
import Relay.Pagination (PageRequest)

queryMyInvitations :: AppConfig -> Caller -> PageRequest -> Eff StoreEffects (Either ReadModelError InvitationViewQueryResult)
queryMyInvitations config caller page =
  runQuery (Just config.metrics) invitationViewReadModel (caller.kind, caller.subject, page)

resolveInvitationViewDelivery :: Either Text (ProjectionId, AsyncProjection, Text, SubscriptionName, CategoryName, MissingCheckpointPolicy)
resolveInvitationViewDelivery =
  case [ (definition.projectionId, apply)
       | definition <- toList invitationViewWriterProjectionSet.projectionDefinitions,
         AsyncHandler apply _ _ _ <- toList definition.handlers
       ] of
    [(projectionId, projection)] ->
      case find (\entry -> entry.projectionId == projectionId) projectionCatalogAsyncRegistrations of
        Just registration -> Right (projectionId, projection, registration.subscriptionName, SubscriptionName registration.subscriptionName, categoryName invitationCategory, registration.checkpointOnMissing)
        Nothing -> Left "The invitation view has no registered subscription."
    _ -> Left "The invitation view requires one catalogued subscription handler."

deliverInvitationView :: AppConfig -> ProjectionId -> AsyncProjection -> RecordedEvent -> Eff StoreEffects CatalogAsyncApplyOutcome
deliverInvitationView config projectionId projection event =
  runTransaction (applyAsyncProjectionFromCatalog config.catalog projectionId projection event)
