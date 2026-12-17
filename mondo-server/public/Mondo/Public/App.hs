-- | The public WAI application. Its middleware runs, outermost first: the
-- request log, the response headers, rejection formatting, the body limit,
-- then the routes.
module Mondo.Public.App (mkPublicApp, publicRoute) where

import Data.Text (Text)
import Mondo.App.Config (AppConfig (..))
import Mondo.App.Settings (Settings (..), revealSecret)
import Mondo.Http.Problem (bodyLimit, errorFormatters, formatRejections)
import Mondo.Http.RequestLog (TraceContext (..), observeRequests)
import Mondo.Public.Config (PublicSettings (..))
import Mondo.Public.Handler (PublicRuntime (..), publicServer)
import Mondo.Public.Headers (newGrantKey, publicHeaders)
import Mondo.Receipt (makeReceiptKeyring)
import Network.Wai (Application, Request, pathInfo)
import Servant.Health (ProbeCheck)
import Servant.Server (Context (..))
import Servant.Server.Generic (genericServeTWithContext)

mkPublicApp :: AppConfig -> PublicSettings -> ProbeCheck -> ProbeCheck -> IO Application
mkPublicApp config settings liveCheck readyCheck = do
  grants <- newGrantKey
  let shared = config.settings
      runtime =
        PublicRuntime
          { config,
            settings,
            keys = makeReceiptKeyring (revealSecret shared.receiptKey) (map revealSecret shared.previousReceiptKeys),
            window = fromIntegral shared.receiptHours * 3600,
            grants
          }
  pure
    ( observeRequests IgnoreCallerTrace publicRoute config.tracer
        . publicHeaders grants
        . formatRejections
        . bodyLimit settings.requestBytes
        $ genericServeTWithContext id (publicServer liveCheck readyCheck runtime) (errorFormatters :. EmptyContext)
    )

-- | The request log's route table: every request outside it is logged as
-- unmatched, so no caller-chosen path reaches the log.
publicRoute :: Request -> Maybe Text
publicRoute request = case pathInfo request of
  "health" : _ -> Nothing
  ["f", _] -> Just "/f/{instrumentId}"
  _ -> Just "<unmatched>"
