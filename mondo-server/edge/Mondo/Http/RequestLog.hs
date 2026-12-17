-- | One log line and one server span per request, naming the route from a
-- table each process supplies. A process that faces the public ignores any
-- trace context the caller sends.
module Mondo.Http.RequestLog (TraceContext (..), observeRequests, methodName) where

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
import Network.Wai (Middleware, Request, requestHeaders, requestMethod, responseStatus)
import OpenTelemetry.Context.ThreadLocal (attachContext, detachContext, getContext)
import OpenTelemetry.Propagator (extract, getGlobalTextMapPropagator, textMapFromList)
import OpenTelemetry.Trace.Core qualified as Trace
import OpenTelemetry.Trace.Id (Base (Base16), spanIdBaseEncodedText, traceIdBaseEncodedText)
import System.IO (stdout)

-- | Whether a request's @traceparent@ and @tracestate@ join its span to the
-- caller's trace.
data TraceContext = ContinueCallerTrace | IgnoreCallerTrace
  deriving stock (Eq, Show)

-- | The classifier names a request's route template, or 'Nothing' for a
-- request that is not logged, such as a probe.
observeRequests :: TraceContext -> (Request -> Maybe Text) -> Trace.Tracer -> Middleware
observeRequests propagation classify tracer app request reply =
  case classify request of
    Nothing -> app request reply
    Just route ->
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
    method = methodName request
    propagatedContext = do
      parent <- getContext
      case propagation of
        IgnoreCallerTrace -> attachContext parent
        ContinueCallerTrace -> do
          propagator <- getGlobalTextMapPropagator
          let carrier = textMapFromList [(label, Text.decodeUtf8With lenientDecode value) | (label, header) <- [("traceparent", "traceparent"), ("tracestate", "tracestate")], Just value <- [lookup header (requestHeaders request)]]
          extract propagator carrier parent >>= attachContext

-- | The method as logged; anything unusual is @OTHER@, so a caller cannot
-- write arbitrary text into the log.
methodName :: Request -> Text
methodName request = case requestMethod request of
  "GET" -> "GET"
  "POST" -> "POST"
  "PUT" -> "PUT"
  "PATCH" -> "PATCH"
  "DELETE" -> "DELETE"
  "HEAD" -> "HEAD"
  "OPTIONS" -> "OPTIONS"
  _ -> "OTHER"
