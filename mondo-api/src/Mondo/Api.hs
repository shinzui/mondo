module Mondo.Api (ServiceApi (..), module Servant.Health) where

import Data.Text (Text)
import GHC.Generics (Generic)
import Mondo.Api.Auth (Authenticated)
import Mondo.Instrument.Api (InstrumentApi)
import Mondo.Invitation.Api (DeclineSubject, LinkApi, ListMyInvitations, OwnerInvitationApi)
import Servant.API (Capture, NamedRoutes, (:>))
import Servant.API.Generic ((:-))
import Servant.Health

data ServiceApi mode = ServiceApi
  { health :: mode :- "health" :> NamedRoutes HealthApi,
    instruments :: mode :- "instruments" :> NamedRoutes InstrumentApi,
    invitations :: mode :- "invitations" :> Authenticated :> Capture "invitationId" Text :> NamedRoutes OwnerInvitationApi,
    myInvitations :: mode :- "my" :> ListMyInvitations,
    myInvitationDecline :: mode :- "my" :> DeclineSubject,
    links :: mode :- "link" :> NamedRoutes LinkApi
  }
  deriving stock (Generic)
