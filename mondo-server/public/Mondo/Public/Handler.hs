-- | The handlers of the public process.
module Mondo.Public.Handler (PublicRuntime (..), publicServer) where

import Data.Time (NominalDiffTime)
import Mondo.App.Config (AppConfig)
import Mondo.Public.Api (PublicApi (..))
import Mondo.Public.Config (PublicSettings)
import Mondo.Public.Headers (GrantKey)
import Mondo.Receipt (ReceiptKeyring)
import Servant.Health (ProbeCheck, healthServer)
import Servant.Server (Handler)
import Servant.Server.Generic (AsServerT)

data PublicRuntime = PublicRuntime
  { config :: !AppConfig,
    settings :: !PublicSettings,
    keys :: !ReceiptKeyring,
    window :: !NominalDiffTime,
    grants :: !GrantKey
  }

publicServer :: ProbeCheck -> ProbeCheck -> PublicRuntime -> PublicApi (AsServerT Handler)
publicServer liveCheck readyCheck _runtime =
  PublicApi
    { health = healthServer liveCheck readyCheck
    }
