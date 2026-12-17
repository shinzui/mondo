-- | The routes of the public process, which serves visitors with no
-- credential. It shares no route with the authenticated API.
module Mondo.Public.Api (PublicApi (..)) where

import GHC.Generics (Generic)
import Servant.API (NamedRoutes, (:>))
import Servant.API.Generic ((:-))
import Servant.Health (HealthApi)

data PublicApi mode = PublicApi
  { health :: mode :- "health" :> NamedRoutes HealthApi
  }
  deriving stock (Generic)
