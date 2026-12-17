-- | Problem documents at the HTTP edge: Servant's own rejections, the
-- framework's status-only failures and an oversized body all answer with
-- the shared problem encoding.
module Mondo.Http.Problem (problemError, problemType, errorFormatters, formatRejections, bodyLimit) where

import Data.Aeson (encode)
import Data.ByteString (ByteString)
import Data.ByteString qualified as Bytes
import Data.IORef (atomicModifyIORef', newIORef)
import Data.Text qualified as Text
import Mondo.Api.Problem (Problem (..), ProblemCode (..), problemFor)
import Network.HTTP.Types (hContentType, mkStatus, statusCode)
import Network.HTTP.Types.Header (hWWWAuthenticate)
import Network.Wai (Middleware, RequestBodyLength (ChunkedBody), getRequestBodyChunk, pathInfo, requestBodyLength, responseHeaders, responseLBS, responseStatus, setRequestBodyChunks)
import Network.Wai.Middleware.RequestSizeLimit
  ( defaultRequestSizeLimitSettings,
    requestSizeLimitMiddleware,
    setMaxLengthForRequest,
    setOnLengthExceeded,
  )
import Servant.Server (ErrorFormatters (..), ServerError (..), defaultErrorFormatters)

errorFormatters :: ErrorFormatters
errorFormatters =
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

-- | Refuse a body over the limit with @413 request_too_large@ before any
-- route reads it. A body of declared length is refused from its header. A
-- chunked body is read here, up to the limit, and handed on whole: a limit
-- that only throws while a route parses the body would surface as the
-- parser's own @400@.
bodyLimit :: Int -> Middleware
bodyLimit bytes = bufferChunked . sizeLimit
  where
    tooLarge reply = reply (responseLBS (mkStatus 413 "Content Too Large") [(hContentType, problemType)] (encode (problemFor BodyTooLarge)))
    exempt request = take 1 (pathInfo request) == ["health"]
    sizeLimit =
      requestSizeLimitMiddleware $
        setOnLengthExceeded (\_ _ _ reply -> tooLarge reply) $
          setMaxLengthForRequest (\request -> pure (if exempt request then Nothing else Just (fromIntegral bytes))) defaultRequestSizeLimitSettings
    bufferChunked app request reply
      | ChunkedBody <- requestBodyLength request,
        not (exempt request) = do
          collected <- collect 0 []
          case collected of
            Nothing -> tooLarge reply
            Just chunks -> do
              remaining <- newIORef chunks
              let next = atomicModifyIORef' remaining (\case [] -> ([], Bytes.empty); chunk : rest -> (rest, chunk))
              app (setRequestBodyChunks next request) reply
      | otherwise = app request reply
      where
        collect total kept = do
          chunk <- getRequestBodyChunk request
          let size = total + Bytes.length chunk
          if Bytes.null chunk
            then pure (Just (reverse kept))
            else if size > bytes then pure Nothing else collect size (chunk : kept)
