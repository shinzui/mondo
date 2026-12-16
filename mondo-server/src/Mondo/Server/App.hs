module Mondo.Server.App (serviceServer, mkApp, mkRuntimeApp) where

import Data.Aeson (encode)
import Data.ByteString (ByteString)
import Data.Text qualified as Text
import Mondo.Api (ServiceApi (..))
import Mondo.Api.Problem (Problem (..), ProblemCode (..), problemFor, resultFor)
import Mondo.App.Config (AppConfig (..))
import Mondo.App.Settings (Limits (..), Settings (..), revealSecret)
import Mondo.Instrument.Api (InstrumentApi (..))
import Mondo.Instrument.AuthoringHandler (refusedAuthoring)
import Mondo.Instrument.Handler (instrumentHandlers)
import Mondo.Invitation.Api (AudienceResult (..), MyInvitationPage (..))
import Mondo.Invitation.Handler (InvitationRuntime (..), myInvitationsHandler)
import Mondo.Invitation.LinkHandler (declineSubjectHandler, linkHandlers, ownerInvitationHandlers, refusedLink, refusedOwnerInvitation)
import Mondo.Receipt (makeReceiptKeyring)
import Mondo.Removal.Handler (operatorRemovalHandlers, refusedRemoval)
import Mondo.Response.Handler (linkResponseHandlers, refusedResponse, refusedSubjectResponse, subjectResponseHandlers)
import Mondo.Results.Handler (instrumentResultsHandlers, refusedResults, responseResultHandler)
import Mondo.Server.Identity (TokenDirectory, authenticateBearer)
import Mondo.Server.RequestLog (observeRequests)
import Mondo.Subject (Caller)
import Network.HTTP.Types (hAuthorization, hCacheControl, hContentType, mkStatus, statusCode)
import Network.HTTP.Types.Header (hWWWAuthenticate)
import Network.Wai (Application, Middleware, Request, mapResponseHeaders, pathInfo, requestHeaders, responseHeaders, responseLBS, responseStatus)
import Network.Wai.Middleware.RequestSizeLimit
  ( defaultRequestSizeLimitSettings,
    requestSizeLimitMiddleware,
    setMaxLengthForRequest,
    setOnLengthExceeded,
  )
import Servant (throwError)
import Servant.Health (ProbeCheck, healthServer)
import Servant.Server (Context (..), ErrorFormatters (..), Handler, ServerError (..), defaultErrorFormatters)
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
          links = linkHandlers runtime,
          subjectResponse = subjectResponseHandlers runtime,
          linkResponse = linkResponseHandlers runtime,
          results = instrumentResultsHandlers runtime.config,
          responseResult = responseResultHandler runtime.config,
          operatorRemoval = operatorRemovalHandlers runtime
        }
    Nothing ->
      ServiceApi
        { health,
          instruments = refusedInstruments,
          invitations = \_ _ -> refusedOwnerInvitation Forbidden,
          myInvitations = \_ _ -> pure (MyInvitationPageUnavailable (problemFor DependencyUnavailable)),
          myInvitationDecline = \_ _ _ -> pure (resultFor Forbidden),
          links = refusedLink,
          subjectResponse = \_ _ -> refusedSubjectResponse Forbidden,
          linkResponse = \_ -> refusedResponse LinkNotFound,
          results = \_ _ -> refusedResults InstrumentNotFound,
          responseResult = \_ _ -> pure (resultFor ResponseNotFound),
          operatorRemoval = \_ -> refusedRemoval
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
  pure (serviceApplication (const Nothing) (serviceServer liveCheck readyCheck Nothing))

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
    genericServeTWithContext id server (authHandler :. formatters :. EmptyContext)
  where
    authHandler :: AuthHandler Request Caller
    authHandler = mkAuthHandler (maybe (throwError (problemError Unauthenticated)) pure . authenticate)

protectPrivateResponses :: Middleware
protectPrivateResponses app request reply
  | privateRoute (pathInfo request) = app request (reply . mapResponseHeaders ((hCacheControl, "no-store") :))
  | otherwise = app request reply
  where
    privateRoute ("link" : _) = True
    privateRoute ("my" : "invitations" : _) = True
    privateRoute ("responses" : _) = True
    privateRoute ("operator" : _) = True
    privateRoute ("instruments" : _ : "results" : _) = True
    privateRoute ["instruments", _, name] = name `elem` ["link-invitations", "progress", "invitations", "responses"]
    privateRoute ["invitations", _, "links"] = True
    privateRoute _ = False

formatters :: ErrorFormatters
formatters =
  defaultErrorFormatters
    { bodyParserErrorFormatter = \_ _ _ -> problemError InvalidRequest,
      urlParseErrorFormatter = \_ _ _ -> problemError InvalidRequest,
      headerParseErrorFormatter = \_ _ _ -> problemError InvalidRequest,
      notFoundErrorFormatter = \_ -> problemError RouteNotFound
    }

problemError :: ProblemCode -> ServerError
problemError code =
  ServerError
    { errHTTPCode = problem.status,
      errReasonPhrase = Text.unpack problem.title,
      errBody = encode problem,
      errHeaders = (hContentType, problemType) : [(hWWWAuthenticate, "Bearer") | code == Unauthenticated]
    }
  where
    problem = problemFor code

problemType :: ByteString
problemType = "application/problem+json"

formatRejections :: Middleware
formatRejections app request reply =
  app request $ \response ->
    let status = responseStatus response
        headers = responseHeaders response
        failure = case statusCode status of
          405 -> Just MethodNotAllowed
          406 -> Just NotAcceptable
          415 -> Just UnsupportedMediaType
          _ -> Nothing
     in case failure of
          Just code
            | take 1 (pathInfo request) /= ["health"] ->
                reply (responseLBS status ((hContentType, problemType) : filter ((/= hContentType) . fst) headers) (encode (problemFor code)))
          _ -> reply response

bodyLimit :: Int -> Middleware
bodyLimit bytes =
  requestSizeLimitMiddleware $
    setOnLengthExceeded (\_ _ _ reply -> reply (responseLBS (mkStatus 413 "Content Too Large") [(hContentType, problemType)] (encode (problemFor BodyTooLarge)))) $
      setMaxLengthForRequest (\request -> pure (if take 1 (pathInfo request) == ["health"] then Nothing else Just (fromIntegral bytes))) defaultRequestSizeLimitSettings
