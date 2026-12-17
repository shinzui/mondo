-- | The HTML routes answer with pages. A refusal that is decided before the
-- handler (the rate limit, the body limit, routing, an unreadable body) is
-- formatted as a problem document by the shared middleware; on a path that
-- ends in @/form@ this middleware replaces it with a fixed page of the same
-- status. The fixed pages name no instrument, so a refusal reads the same
-- whether or not the form exists.
module Mondo.Public.Pages
  ( fixedPage,
    formPages,
    isFormPath,
  )
where

import Data.ByteString qualified as Bytes
import Data.ByteString.Lazy qualified as Lazy
import Data.Text (Text)
import Mondo.Public.Headers (GrantKey, PagePolicy (..), grantPage)
import Mondo.Public.Html (messagePage, messagePolicy, renderPage)
import Mondo.Public.Wording qualified as Wording
import Network.HTTP.Types (hAccept, hContentType, hRetryAfter, statusCode)
import Network.Wai (Middleware, Request, pathInfo, requestHeaders, responseHeaders, responseLBS, responseStatus, vault)

isFormPath :: Request -> Bool
isFormPath request = case pathInfo request of
  ["f", _, "form"] -> True
  _ -> False

-- | The fixed page for a status.
fixedPage :: Int -> Lazy.ByteString
fixedPage status = case status of
  403 -> notAllowedPage
  404 -> notAvailablePage
  405 -> notAvailablePage
  413 -> tooLargePage
  429 -> tooManyPage
  _
    | status >= 500 -> unavailablePage
    | otherwise -> badRequestPage

notAllowedPage, notAvailablePage, tooLargePage, tooManyPage, unavailablePage, badRequestPage :: Lazy.ByteString
notAllowedPage = page Wording.notAllowedTitle [Wording.notAllowed]
notAvailablePage = page Wording.notAvailableTitle [Wording.notAvailable]
tooLargePage = page Wording.tooLargeTitle [Wording.tooLarge]
tooManyPage = page Wording.tooManyTitle [Wording.tooMany]
unavailablePage = page Wording.unavailableTitle [Wording.unavailable]
badRequestPage = page Wording.badRequestTitle [Wording.badRequest]

page :: Text -> [Text] -> Lazy.ByteString
page title sentences = renderPage (messagePage title sentences)

-- | A browser's form post is answered with a page whatever it accepts, and
-- a problem document on a form path becomes the fixed page of its status.
formPages :: GrantKey -> Middleware
formPages grants app request reply
  | isFormPath request = app asksForHtml $ \response ->
      if maybe False ("application/problem+json" `Bytes.isPrefixOf`) (lookup hContentType (responseHeaders response))
        then do
          grantPage grants (vault request) (PagePolicy messagePolicy False False)
          let status = responseStatus response
              kept = filter ((== hRetryAfter) . fst) (responseHeaders response)
          reply (responseLBS status ((hContentType, "text/html;charset=utf-8") : kept) (fixedPage (statusCode status)))
        else reply response
  | otherwise = app request reply
  where
    asksForHtml = request {requestHeaders = (hAccept, "text/html") : filter ((/= hAccept) . fst) (requestHeaders request)}
