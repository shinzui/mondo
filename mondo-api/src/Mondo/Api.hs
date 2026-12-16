module Mondo.Api (ServiceApi (..), module Servant.Health) where

import GHC.Generics (Generic)
import Mondo.Instrument.Api (InstrumentApi)
import Servant.API (NamedRoutes, (:>))
import Servant.API.Generic ((:-))
import Servant.Health

data ServiceApi mode = ServiceApi
  { health :: mode :- "health" :> NamedRoutes HealthApi,
    instruments :: mode :- "instruments" :> NamedRoutes InstrumentApi
  }
  deriving stock (Generic)
