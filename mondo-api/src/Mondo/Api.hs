module Mondo.Api (ServiceApi (..), module Servant.Health) where

import Data.Text (Text)
import GHC.Generics (Generic)
import Mondo.Api.Auth (Authenticated)
import Mondo.Instrument.Api (InstrumentApi)
import Mondo.Invitation.Api (DeclineSubject, LinkApi, ListMyInvitations, MondoLink, OwnerInvitationApi)
import Mondo.Public.Api (HTML, HtmlPage)
import Mondo.Removal.Api (OperatorRemovalApi)
import Mondo.Response.Api (ResponseApi, SubjectResponseApi)
import Mondo.Response.DiscardApi (VisitorDiscardApi)
import Mondo.Results.Api (InstrumentResultsApi, ReadResponseResult)
import Servant.API (Capture, Get, Header, NamedRoutes, (:>))
import Servant.API.Generic ((:-))
import Servant.Health

data ServiceApi mode = ServiceApi
  { health :: mode :- "health" :> NamedRoutes HealthApi,
    instruments :: mode :- "instruments" :> NamedRoutes InstrumentApi,
    invitations :: mode :- "invitations" :> Authenticated :> Capture "invitationId" Text :> NamedRoutes OwnerInvitationApi,
    myInvitations :: mode :- "my" :> ListMyInvitations,
    myInvitationDecline :: mode :- "my" :> DeclineSubject,
    invitationForm :: mode :- "link" :> "form" :> Get '[HTML] HtmlPage,
    links :: mode :- "link" :> NamedRoutes LinkApi,
    subjectResponse :: mode :- "my" :> "invitations" :> Authenticated :> Capture "invitationId" Text :> NamedRoutes SubjectResponseApi,
    linkResponse :: mode :- "link" :> "response" :> Header "Mondo-Link" MondoLink :> NamedRoutes ResponseApi,
    results :: mode :- "instruments" :> Authenticated :> Capture "instrumentId" Text :> NamedRoutes InstrumentResultsApi,
    responseResult :: mode :- ReadResponseResult,
    operatorRemoval :: mode :- "operator" :> Authenticated :> NamedRoutes OperatorRemovalApi,
    visitorDiscards :: mode :- "instruments" :> Authenticated :> Capture "instrumentId" Text :> "visitor-responses" :> NamedRoutes VisitorDiscardApi
  }
  deriving stock (Generic)
