-- | The HTML routes answer with pages. A refusal that is decided before the
-- handler (the rate limit, the body limit, routing, an unreadable body) is
-- formatted as a problem document by the shared middleware; on a path that
-- ends in @/form@ this middleware replaces it with a fixed page of the same
-- status. The fixed pages name no instrument, so a refusal reads the same
-- whether or not the form exists.
module Mondo.Public.Pages
  ( fixedPage,
    confirmationPage,
    tokenRequiredPage,
    conflictPage,
    stalePage,
    unknownFieldPage,
    formPages,
    isFormPath,
  )
where

import Data.ByteString qualified as Bytes
import Data.ByteString.Lazy qualified as Lazy
import Data.Text (Text)
import Mondo.Instrument.Locale (Locale (..))
import Mondo.Public.Headers (GrantKey, PagePolicy (..), grantPage)
import Mondo.Public.Html (messagePage, messagePolicy, renderPage)
import Mondo.Public.Wording (Wording (..), problemSentence, wordingFor)
import Network.HTTP.Types (hAccept, hContentType, hRetryAfter, statusCode)
import Network.Wai (Middleware, Request, pathInfo, requestHeaders, responseHeaders, responseLBS, responseStatus, vault)

isFormPath :: Request -> Bool
isFormPath request = case pathInfo request of
  ["f", _, "form"] -> True
  _ -> False

-- | Cache the fixed pages by process locale. They need no instrument data.
fixedPage :: Locale -> Int -> Lazy.ByteString
fixedPage English = fixedPages English
fixedPage Japanese = fixedPages Japanese

fixedPages :: Locale -> Int -> Lazy.ByteString
fixedPages locale =
  let wording = wordingFor locale
      render title sentence = page locale title [sentence]
      notAllowed = render wording.notAllowedTitle wording.notAllowed
      notAvailable = render wording.notAvailableTitle wording.notAvailable
      tooLarge = render wording.tooLargeTitle wording.tooLarge
      tooMany = render wording.tooManyTitle wording.tooMany
      unavailable = render wording.unavailableTitle wording.unavailable
      badRequest = render wording.badRequestTitle wording.badRequest
   in \case
        403 -> notAllowed
        404 -> notAvailable
        405 -> notAvailable
        413 -> tooLarge
        429 -> tooMany
        status | status >= 500 -> unavailable
        _ -> badRequest

-- | The answer to an accepted or a discarded submission, the same for both.
confirmationPage :: Locale -> Lazy.ByteString
confirmationPage locale =
  let wording = wordingFor locale
   in page locale wording.confirmationTitle [wording.confirmation]

tokenRequiredPage :: Locale -> Lazy.ByteString
tokenRequiredPage locale =
  let wording = wordingFor locale
   in page locale wording.badRequestTitle [wording.tokenRequired]

conflictPage :: Locale -> Lazy.ByteString
conflictPage locale =
  let wording = wordingFor locale
   in page locale wording.conflictTitle [wording.conflict]

-- | A static page whose revision is no longer the form's.
stalePage :: Locale -> Lazy.ByteString
stalePage locale =
  let wording = wordingFor locale
   in page locale wording.staleTitle [wording.stale]

-- | A static page that sent a field the form does not have.
unknownFieldPage :: Locale -> Lazy.ByteString
unknownFieldPage locale =
  let wording = wordingFor locale
   in page locale wording.problemsTitle [wording.problemsIntro, problemSentence wording "unknown_field", wording.goBack]

page :: Locale -> Text -> [Text] -> Lazy.ByteString
page locale title sentences = renderPage (messagePage locale title sentences)

-- | A browser's form post is answered with a page whatever it accepts, and
-- a problem document on a form path becomes the fixed page of its status.
formPages :: Locale -> GrantKey -> Middleware
formPages locale grants app request reply
  | isFormPath request = app asksForHtml $ \response ->
      if maybe False ("application/problem+json" `Bytes.isPrefixOf`) (lookup hContentType (responseHeaders response))
        then do
          grantPage grants (vault request) (PagePolicy messagePolicy False False)
          let status = responseStatus response
              kept = filter ((== hRetryAfter) . fst) (responseHeaders response)
          reply (responseLBS status ((hContentType, "text/html;charset=utf-8") : kept) (fixedPage locale (statusCode status)))
        else reply response
  | otherwise = app request reply
  where
    asksForHtml = request {requestHeaders = (hAccept, "text/html") : filter ((/= hAccept) . fst) (requestHeaders request)}
