-- | The public WAI application. Its middleware runs, outermost first: the
-- request log, the response headers, the outcome counter, the fixed pages of
-- the HTML routes, rejection formatting, the body limit, the rate limiter,
-- then the routes.
module Mondo.Public.App (mkPublicApp, mkPublicAppWith, publicRoute) where

import Data.Text (Text)
import Mondo.App.Config (AppConfig (..))
import Mondo.App.Settings (Settings (..), revealSecret)
import Mondo.Http.Problem (bodyLimit, errorFormatters, formatRejections)
import Mondo.Http.RequestLog (TraceContext (..), observeRequests)
import Mondo.Public.Config (PublicSettings (..))
import Mondo.Public.Counters (Counters, countRequests, newOutcomeKey)
import Mondo.Public.DropMemory (newDropMemory)
import Mondo.Public.Handler (PublicRuntime (..), publicServer)
import Mondo.Public.Headers (newGrantKey, publicHeaders)
import Mondo.Public.Pages (formPages)
import Mondo.Public.RateLimit (Limiter, monotonicSeconds, newLimiter, rateLimit)
import Mondo.Receipt (makeReceiptKeyring)
import Network.Wai (Application, Request, pathInfo)
import Servant.Health (ProbeCheck)
import Servant.Server (Context (..))
import Servant.Server.Generic (genericServeTWithContext)

mkPublicApp :: Counters -> AppConfig -> PublicSettings -> ProbeCheck -> ProbeCheck -> IO Application
mkPublicApp counters config settings liveCheck readyCheck = do
  limiter <- newLimiter settings.rate monotonicSeconds
  mkPublicAppWith limiter counters config settings liveCheck readyCheck

-- | The application with a given limiter, so a test can control its clock.
mkPublicAppWith :: Limiter -> Counters -> AppConfig -> PublicSettings -> ProbeCheck -> ProbeCheck -> IO Application
mkPublicAppWith limiter counters config settings liveCheck readyCheck = do
  grants <- newGrantKey
  outcomes <- newOutcomeKey
  drops <- newDropMemory 100000 monotonicSeconds
  let shared = config.settings
      runtime =
        PublicRuntime
          { config,
            settings,
            keys = makeReceiptKeyring (revealSecret shared.receiptKey) (map revealSecret shared.previousReceiptKeys),
            window = fromIntegral shared.receiptHours * 3600,
            grants,
            outcomes,
            drops
          }
  pure
    ( observeRequests IgnoreCallerTrace publicRoute config.tracer
        . publicHeaders grants
        . countRequests counters outcomes
        . formPages settings.locale grants
        . formatRejections
        . bodyLimit settings.requestBytes
        . rateLimit settings.trustedProxies limiter
        $ genericServeTWithContext id (publicServer liveCheck readyCheck runtime) (errorFormatters :. EmptyContext)
    )

-- | The request log's route table: every request outside it is logged as
-- unmatched, so no caller-chosen path reaches the log.
publicRoute :: Request -> Maybe Text
publicRoute request = case pathInfo request of
  "health" : _ -> Nothing
  ["f", _] -> Just "/f/{instrumentId}"
  ["f", _, "form"] -> Just "/f/{instrumentId}/form"
  _ -> Just "<unmatched>"
