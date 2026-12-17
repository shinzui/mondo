-- | Problem documents at the HTTP edge: Servant's own rejections, the
-- framework's status-only failures and an oversized body all answer with
-- the shared problem encoding.
module Mondo.Http.Problem (problemError, problemType, errorFormatters, formatRejections, bodyLimit) where

import Data.Aeson (encode)
import Data.ByteString (ByteString)
import Data.Text qualified as Text
import Mondo.Api.Problem (Problem (..), ProblemCode (..), problemFor)
import Network.HTTP.Types (hContentType, mkStatus, statusCode)
import Network.HTTP.Types.Header (hWWWAuthenticate)
import Network.Wai (Middleware, pathInfo, responseHeaders, responseLBS, responseStatus)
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

bodyLimit :: Int -> Middleware
bodyLimit bytes =
  requestSizeLimitMiddleware $
    setOnLengthExceeded (\_ _ _ reply -> reply (responseLBS (mkStatus 413 "Content Too Large") [(hContentType, problemType)] (encode (problemFor BodyTooLarge)))) $
      setMaxLengthForRequest (\request -> pure (if take 1 (pathInfo request) == ["health"] then Nothing else Just (fromIntegral bytes))) defaultRequestSizeLimitSettings
