module Mondo.Server.App (serviceServer, mkApp, mkRuntimeApp) where

import Mondo.Api (ServiceApi (..))
import Mondo.Api.Problem (ProblemCode (..), problemFor, resultFor)
import Mondo.Api.Problem qualified as Problem
import Mondo.App.Config (AppConfig (..))
import Mondo.App.Settings (Limits (..), Settings (..), revealSecret)
import Mondo.Http.Problem (bodyLimit, errorFormatters, formatRejections, problemError)
import Mondo.Instrument.Api (InstrumentApi (..))
import Mondo.Instrument.AuthoringHandler (refusedAuthoring)
import Mondo.Instrument.Handler (instrumentHandlers)
import Mondo.Invitation.Api (AudienceResult (..), MyInvitationPage (..))
import Mondo.Invitation.Form qualified as Form
import Mondo.Invitation.Handler (InvitationRuntime (..), myInvitationsHandler)
import Mondo.Invitation.LinkHandler (declineSubjectHandler, linkHandlers, ownerInvitationHandlers, refusedLink, refusedOwnerInvitation)
import Mondo.Receipt (makeReceiptKeyring)
import Mondo.Removal.Handler (operatorRemovalHandlers, refusedDiscards, refusedRemoval, visitorDiscardHandlers)
import Mondo.Response.Handler (linkResponseHandlers, refusedResponse, refusedSubjectResponse, subjectResponseHandlers)
import Mondo.Results.Handler (instrumentResultsHandlers, refusedResults, responseResultHandler)
import Mondo.Server.Identity (TokenDirectory, authenticateBearer)
import Mondo.Server.RequestLog (observeRequests)
import Mondo.Subject (Caller)
import Network.HTTP.Types (hAuthorization, hCacheControl)
import Network.Wai (Application, Middleware, Request, mapResponseHeaders, pathInfo, requestHeaders)
import Servant (throwError)
import Servant.Health (ProbeCheck, healthServer)
import Servant.Server (Context (..), Handler)
import Servant.Server.Experimental.Auth (AuthHandler, mkAuthHandler)
import Servant.Server.Generic (AsServerT, genericServeTWithContext)

serviceServer :: ProbeCheck -> ProbeCheck -> Maybe InvitationRuntime -> ServiceApi (AsServerT Handler)
serviceServer liveCheck readyCheck context =
  case context of
    Just runtime ->
      ServiceApi
        { health,
          instruments = instrumentHandlers runtime.config runtime.keys runtime.window,
          invitations = ownerInvitationHandlers runtime,
          myInvitations = myInvitationsHandler runtime.config,
          myInvitationDecline = declineSubjectHandler runtime,
          invitationForm = pure Form.invitationForm,
          links = linkHandlers runtime,
          subjectResponse = subjectResponseHandlers runtime,
          linkResponse = linkResponseHandlers runtime,
          results = instrumentResultsHandlers runtime.config,
          responseResult = responseResultHandler runtime.config,
          operatorRemoval = operatorRemovalHandlers runtime,
          visitorDiscards = visitorDiscardHandlers runtime
        }
    Nothing ->
      ServiceApi
        { health,
          instruments = refusedInstruments,
          invitations = \_ _ -> refusedOwnerInvitation Forbidden,
          myInvitations = \_ _ -> pure (MyInvitationPageUnavailable (problemFor DependencyUnavailable)),
          myInvitationDecline = \_ _ _ -> pure (resultFor Forbidden),
          invitationForm = pure Form.invitationForm,
          links = refusedLink,
          subjectResponse = \_ _ -> refusedSubjectResponse Forbidden,
          linkResponse = \_ -> refusedResponse LinkNotFound,
          results = \_ _ -> refusedResults InstrumentNotFound,
          responseResult = \_ _ -> pure (resultFor ResponseNotFound),
          operatorRemoval = \_ -> refusedRemoval,
          visitorDiscards = \_ _ -> refusedDiscards Problem.InstrumentNotFound
        }
  where
    health = healthServer liveCheck readyCheck
    refusedInstruments =
      InstrumentApi
        { createInstrument = \_ _ _ -> pure (resultFor Forbidden),
          getInstrument = \_ _ -> pure (resultFor Forbidden),
          inviteAudience = \_ _ _ _ -> pure (AudienceResult (resultFor Forbidden)),
          inviteLinkHolder = \_ _ _ _ -> pure (resultFor Forbidden),
          authoring = \_ _ -> refusedAuthoring Forbidden
        }

mkApp :: ProbeCheck -> ProbeCheck -> IO Application
mkApp liveCheck readyCheck =
  pure (protectPrivateResponses (serviceApplication (const Nothing) (serviceServer liveCheck readyCheck Nothing)))

mkRuntimeApp :: AppConfig -> TokenDirectory -> ProbeCheck -> ProbeCheck -> IO Application
mkRuntimeApp config tokens liveCheck readyCheck =
  pure
    ( observeRequests config.tracer . protectPrivateResponses . bodyLimit settings.limits.requestBytes $
        serviceApplication authenticate (serviceServer liveCheck readyCheck (Just invitations))
    )
  where
    settings = config.settings
    keys = makeReceiptKeyring (revealSecret settings.receiptKey) (map revealSecret settings.previousReceiptKeys)
    window = fromIntegral settings.receiptHours * 3600
    invitations = InvitationRuntime config keys window
    authenticate request = lookup hAuthorization (requestHeaders request) >>= authenticateBearer tokens

serviceApplication ::
  (Request -> Maybe Caller) ->
  ServiceApi (AsServerT Handler) ->
  Application
serviceApplication authenticate server =
  formatRejections $
    genericServeTWithContext id server (authHandler :. errorFormatters :. EmptyContext)
  where
    authHandler :: AuthHandler Request Caller
    authHandler = mkAuthHandler (maybe (throwError (problemError Unauthenticated)) pure . authenticate)

protectPrivateResponses :: Middleware
protectPrivateResponses app request reply
  | pathInfo request == ["link", "form"] = app request (reply . mapResponseHeaders (formHeaders ++))
  | privateRoute (pathInfo request) = app request (reply . mapResponseHeaders (noStore :))
  | otherwise = app request reply
  where
    noStore = (hCacheControl, "no-store")
    formHeaders = noStore : Form.invitationFormHeaders
    privateRoute ("link" : _) = True
    privateRoute ("my" : "invitations" : _) = True
    privateRoute ("responses" : _) = True
    privateRoute ("operator" : _) = True
    privateRoute ("instruments" : _ : "results" : _) = True
    privateRoute ["instruments", _, name] = name `elem` ["link-invitations", "progress", "invitations", "responses"]
    privateRoute ["invitations", _, "links"] = True
    privateRoute _ = False
