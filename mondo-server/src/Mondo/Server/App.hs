module Mondo.Server.App (serviceServer, mkApp, mkRuntimeApp) where

import Data.Aeson (encode)
import Data.ByteString (ByteString)
import Data.Text qualified as Text
import Mondo.Api (ServiceApi (..))
import Mondo.Api.Problem (Problem (..), ProblemCode (..), Result, problemFor, resultFor)
import Mondo.App.Config (AppConfig (..))
import Mondo.App.Settings (Limits (..), Settings (..), revealSecret)
import Mondo.Instrument.Api (InstrumentApi (..))
import Mondo.Instrument.AuthoringHandler (refusedAuthoring)
import Mondo.Instrument.Handler (instrumentHandlers)
import Mondo.Invitation.Api (AudienceResult (..), InvitationAck, LinkApi, MyInvitationPage (..), OwnerInvitationApi)
import Mondo.Invitation.Handler (myInvitationsHandler)
import Mondo.Invitation.LinkHandler (InvitationRuntime (..), declineSubjectHandler, linkHandlers, ownerInvitationHandlers, refusedLink, refusedOwnerInvitation)
import Mondo.Receipt (makeReceiptKeyring)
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
import Relay.Pagination (PageRequest)
import Servant (throwError)
import Servant.Health (ProbeCheck, healthServer)
import Servant.Server (Context (..), ErrorFormatters (..), Handler, ServerError (..), defaultErrorFormatters)
import Servant.Server.Experimental.Auth (AuthHandler, mkAuthHandler)
import Servant.Server.Generic (AsServerT, genericServeTWithContext)

serviceServer ::
  ProbeCheck ->
  ProbeCheck ->
  InstrumentApi (AsServerT Handler) ->
  (Caller -> Text.Text -> OwnerInvitationApi (AsServerT Handler)) ->
  (Caller -> PageRequest -> Handler MyInvitationPage) ->
  (Caller -> Text.Text -> Text.Text -> Handler (Result InvitationAck)) ->
  LinkApi (AsServerT Handler) ->
  ServiceApi (AsServerT Handler)
serviceServer liveCheck readyCheck instruments invitations myInvitations myInvitationDecline links =
  ServiceApi {health = healthServer liveCheck readyCheck, instruments, invitations, myInvitations, myInvitationDecline, links}

mkApp :: ProbeCheck -> ProbeCheck -> IO Application
mkApp liveCheck readyCheck =
  pure (serviceApplication (const Nothing) (serviceServer liveCheck readyCheck refused refusedOwner refusedList refusedDecline refusedLink))
  where
    refused =
      InstrumentApi
        { createInstrument = \_ _ _ -> pure (resultFor Forbidden),
          getInstrument = \_ _ -> pure (resultFor Forbidden),
          inviteAudience = \_ _ _ _ -> pure (AudienceResult (resultFor Forbidden)),
          inviteLinkHolder = \_ _ _ _ -> pure (resultFor Forbidden),
          authoring = \_ _ -> refusedAuthoring Forbidden
        }
    refusedOwner _ _ = refusedOwnerInvitation Forbidden
    refusedList _ _ = pure (MyInvitationPageUnavailable (problemFor DependencyUnavailable))
    refusedDecline _ _ _ = pure (resultFor Forbidden)

mkRuntimeApp :: AppConfig -> TokenDirectory -> ProbeCheck -> ProbeCheck -> IO Application
mkRuntimeApp config tokens liveCheck readyCheck =
  pure
    ( observeRequests config.tracer . protectLinkResponses . bodyLimit settings.limits.requestBytes $
        serviceApplication
          authenticate
          (serviceServer liveCheck readyCheck (instrumentHandlers config keys window) (ownerInvitationHandlers invitations) (myInvitationsHandler config) (declineSubjectHandler invitations) (linkHandlers invitations))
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

protectLinkResponses :: Middleware
protectLinkResponses app request reply
  | linkRoute (pathInfo request) = app request (reply . mapResponseHeaders ((hCacheControl, "no-store") :))
  | otherwise = app request reply
  where
    linkRoute ("link" : _) = True
    linkRoute ["instruments", _, "link-invitations"] = True
    linkRoute ["invitations", _, "links"] = True
    linkRoute _ = False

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
