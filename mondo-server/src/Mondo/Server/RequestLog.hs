module Mondo.Server.RequestLog (observeRequests) where

import Control.Exception (bracket)
import Control.Monad (when)
import Data.Aeson (encode, object, (.=))
import Data.ByteString qualified as Bytes
import Data.ByteString.Lazy qualified as Lazy
import Data.Text (Text)
import Data.Text.Encoding qualified as Text
import Data.Text.Encoding.Error (lenientDecode)
import GHC.Clock (getMonotonicTimeNSec)
import Network.HTTP.Types (statusCode)
import Network.Wai (Middleware, Request, pathInfo, requestHeaders, requestMethod, responseStatus)
import OpenTelemetry.Context.ThreadLocal (attachContext, detachContext, getContext)
import OpenTelemetry.Propagator (extract, getGlobalTextMapPropagator, textMapFromList)
import OpenTelemetry.Trace.Core qualified as Trace
import OpenTelemetry.Trace.Id (Base (Base16), spanIdBaseEncodedText, traceIdBaseEncodedText)
import System.IO (stdout)

observeRequests :: Trace.Tracer -> Middleware
observeRequests tracer app request reply =
  case routeFor request of
    Nothing -> app request reply
    Just (method, route) ->
      bracket propagatedContext detachContext $ \_ ->
        Trace.inSpan'' tracer (method <> " " <> route) Trace.defaultSpanArguments {Trace.kind = Trace.Server} $ \requestSpan -> do
          started <- getMonotonicTimeNSec
          Trace.addAttribute requestSpan "http.request.method" method
          Trace.addAttribute requestSpan "http.route" route
          app request $ \response -> do
            sent <- reply response
            ended <- getMonotonicTimeNSec
            context <- Trace.getSpanContext requestSpan
            let status = statusCode (responseStatus response)
            Trace.addAttribute requestSpan "http.response.status_code" status
            when (status >= 500) (Trace.setStatus requestSpan (Trace.Error "HTTP response failed"))
            Bytes.hPut stdout $
              (<> "\n") . Lazy.toStrict . encode $
                object
                  [ "event" .= ("http_request" :: Text),
                    "method" .= method,
                    "route" .= route,
                    "status" .= status,
                    "duration_us" .= ((ended - started) `div` 1000),
                    "trace_id" .= traceIdBaseEncodedText Base16 (Trace.traceId context),
                    "span_id" .= spanIdBaseEncodedText Base16 (Trace.spanId context)
                  ]
            pure sent
  where
    propagatedContext = do
      parent <- getContext
      propagator <- getGlobalTextMapPropagator
      let carrier = textMapFromList [(label, Text.decodeUtf8With lenientDecode value) | (label, header) <- [("traceparent", "traceparent"), ("tracestate", "tracestate")], Just value <- [lookup header (requestHeaders request)]]
      extract propagator carrier parent >>= attachContext

routeFor :: Request -> Maybe (Text, Text)
routeFor request = case pathInfo request of
  "health" : _ -> Nothing
  ["instruments"] -> Just (method, "/instruments")
  ["instruments", _] -> Just (method, "/instruments/{instrumentId}")
  ["instruments", _, "draft"] -> Just (method, "/instruments/{instrumentId}/draft")
  ["instruments", _, "revisions"] -> Just (method, "/instruments/{instrumentId}/revisions")
  ["instruments", _, "revisions", _] -> Just (method, "/instruments/{instrumentId}/revisions/{number}")
  ["instruments", _, "settings"] -> Just (method, "/instruments/{instrumentId}/settings")
  ["instruments", _, "identity-policy"] -> Just (method, "/instruments/{instrumentId}/identity-policy")
  ["instruments", _, "open"] -> Just (method, "/instruments/{instrumentId}/open")
  ["instruments", _, "deadline"] -> Just (method, "/instruments/{instrumentId}/deadline")
  ["instruments", _, "close"] -> Just (method, "/instruments/{instrumentId}/close")
  ["instruments", _, "public-access"] -> Just (method, "/instruments/{instrumentId}/public-access")
  ["instruments", _, "invitations"] -> Just (method, "/instruments/{instrumentId}/invitations")
  ["instruments", _, "link-invitations"] -> Just (method, "/instruments/{instrumentId}/link-invitations")
  ["instruments", _, "progress"] -> Just (method, "/instruments/{instrumentId}/progress")
  ["instruments", _, "results"] -> Just (method, "/instruments/{instrumentId}/results")
  ["instruments", _, "results", "questions", _, "answers"] -> Just (method, "/instruments/{instrumentId}/results/questions/{questionId}/answers")
  ["instruments", _, "responses"] -> Just (method, "/instruments/{instrumentId}/responses")
  ["responses", _] -> Just (method, "/responses/{responseId}")
  ["operator", "erasures"] -> Just (method, "/operator/erasures")
  ["operator", "removals", _] -> Just (method, "/operator/removals/{removalId}")
  ["invitations", _, "links"] -> Just (method, "/invitations/{invitationId}/links")
  ["invitations", _, "links", _, "revoke"] -> Just (method, "/invitations/{invitationId}/links/{number}/revoke")
  ["invitations", _, "revoke"] -> Just (method, "/invitations/{invitationId}/revoke")
  ["invitations", _, "deadline"] -> Just (method, "/invitations/{invitationId}/deadline")
  ["my", "invitations", _, "decline"] -> Just (method, "/my/invitations/{invitationId}/decline")
  ["link", "invitation"] -> Just (method, "/link/invitation")
  ["link", "decline"] -> Just (method, "/link/decline")
  ["my", "invitations"] -> Just (method, "/my/invitations")
  ["my", "invitations", _] -> Just (method, "/my/invitations/{invitationId}")
  ["my", "invitations", _, "response"] -> Just (method, "/my/invitations/{invitationId}/response")
  ["my", "invitations", _, "response", "answers"] -> Just (method, "/my/invitations/{invitationId}/response/answers")
  ["my", "invitations", _, "response", "submit"] -> Just (method, "/my/invitations/{invitationId}/response/submit")
  ["my", "invitations", _, "response", "withdraw"] -> Just (method, "/my/invitations/{invitationId}/response/withdraw")
  ["link", "response"] -> Just (method, "/link/response")
  ["link", "response", "answers"] -> Just (method, "/link/response/answers")
  ["link", "response", "submit"] -> Just (method, "/link/response/submit")
  ["link", "response", "withdraw"] -> Just (method, "/link/response/withdraw")
  _ -> Just (method, "<unmatched>")
  where
    method = case requestMethod request of
      "GET" -> "GET"
      "POST" -> "POST"
      "PUT" -> "PUT"
      "PATCH" -> "PATCH"
      "DELETE" -> "DELETE"
      "HEAD" -> "HEAD"
      "OPTIONS" -> "OPTIONS"
      _ -> "OTHER"
