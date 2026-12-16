module Mondo.Instrument.Api (InstrumentApi (..), CreateInstrumentRequest (..), InstrumentResponse (..)) where

import Data.Aeson (FromJSON, ToJSON)
import Data.OpenApi (ToSchema)
import Data.Text (Text)
import GHC.Generics (Generic)
import Mondo.Api.Auth (Authenticated)
import Mondo.Api.Problem (ProblemJSON, ProblemResponses, Result)
import Mondo.Instrument.AuthoringApi (AuthoringApi)
import Mondo.Invitation.Api (IssueAudience, IssueLinkInvitation)
import Servant.API
import Servant.API.MultiVerb (MultiVerb)

data CreateInstrumentRequest = CreateInstrumentRequest
  { title :: !Text,
    identityPolicy :: !Text
  }
  deriving stock (Eq, Generic, Show)
  deriving anyclass (FromJSON, ToJSON, ToSchema)

data InstrumentResponse = InstrumentResponse
  { instrumentId :: !Text,
    title :: !Text,
    identityPolicy :: !Text,
    state :: !Text
  }
  deriving stock (Eq, Generic, Show)
  deriving anyclass (FromJSON, ToJSON, ToSchema)

data InstrumentApi mode = InstrumentApi
  { createInstrument ::
      mode
        :- Authenticated
          :> Header' '[Required, Strict] "Idempotency-Key" Text
          :> ReqBody '[JSON] CreateInstrumentRequest
          :> MultiVerb 'POST '[JSON, ProblemJSON] (ProblemResponses 201 "Created draft" InstrumentResponse) (Result InstrumentResponse),
    getInstrument ::
      mode
        :- Authenticated
          :> Capture "instrumentId" Text
          :> MultiVerb 'GET '[JSON, ProblemJSON] (ProblemResponses 200 "Current instrument" InstrumentResponse) (Result InstrumentResponse),
    inviteAudience :: mode :- IssueAudience,
    inviteLinkHolder :: mode :- IssueLinkInvitation,
    authoring :: mode :- Authenticated :> Capture "instrumentId" Text :> NamedRoutes AuthoringApi
  }
  deriving stock (Generic)
