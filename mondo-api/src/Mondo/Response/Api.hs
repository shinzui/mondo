module Mondo.Response.Api
  ( ResponseApi (..),
    SubjectResponseApi (..),
    OpenResponseRequest (..),
    SaveResponseRequest (..),
    SubmitResponseRequest (..),
    RespondentResponse (..),
    AskedQuestion (..),
    ReviewedStep (..),
  )
where

import Data.Aeson (FromJSON, ToJSON)
import Data.OpenApi (ToSchema)
import Data.Text (Text)
import GHC.Generics (Generic)
import Mondo.Api.Problem (ProblemJSON, ProblemResponses, Result)
import Mondo.Instrument.AuthoringApi (JsonObject)
import Mondo.Invitation.Api (InvitationPreview)
import Mondo.Removal.Api (RemovalAccepted)
import Numeric.Natural (Natural)
import Servant.API
import Servant.API.MultiVerb (MultiVerb)

data AskedQuestion = AskedQuestion
  { questionId :: !Text,
    prompt :: !Text,
    domain :: !JsonObject,
    required :: !Bool,
    answer :: !(Maybe JsonObject),
    blank :: !Bool
  }
  deriving stock (Eq, Generic)
  deriving anyclass (FromJSON, ToJSON, ToSchema)

data ReviewedStep = ReviewedStep
  { questionId :: !Text,
    asked :: !Bool,
    reason :: !Text
  }
  deriving stock (Eq, Generic, Show)
  deriving anyclass (FromJSON, ToJSON, ToSchema)

data RespondentResponse = RespondentResponse
  { responseId :: !Text,
    instrumentId :: !Text,
    revision :: !Natural,
    state :: !Text,
    saveCount :: !Natural,
    questions :: ![AskedQuestion],
    path :: ![ReviewedStep],
    nextQuestion :: !(Maybe Text)
  }
  deriving stock (Eq, Generic)
  deriving anyclass (FromJSON, ToJSON, ToSchema)

data OpenResponseRequest = OpenResponseRequest
  { acknowledgedRevision :: !(Maybe Natural),
    collectionMode :: !(Maybe Text),
    runReference :: !(Maybe Text)
  }
  deriving stock (Eq, Generic)
  deriving anyclass (FromJSON, ToJSON, ToSchema)

data SaveResponseRequest = SaveResponseRequest
  { expectedSaveCount :: !Natural,
    answers :: ![JsonObject]
  }
  deriving stock (Eq, Generic)
  deriving anyclass (FromJSON, ToJSON, ToSchema)

newtype SubmitResponseRequest = SubmitResponseRequest {expectedSaveCount :: Natural}
  deriving stock (Eq, Generic, Show)
  deriving anyclass (FromJSON, ToJSON, ToSchema)

type ResponseResult method =
  MultiVerb method '[JSON, ProblemJSON] (ProblemResponses 200 "Current response" RespondentResponse) (Result RespondentResponse)

type IdempotencyKey = Header "Idempotency-Key" Text

data ResponseApi mode = ResponseApi
  { readResponse :: mode :- ResponseResult 'GET,
    openResponse :: mode :- IdempotencyKey :> ReqBody '[JSON] OpenResponseRequest :> ResponseResult 'POST,
    saveResponse :: mode :- "answers" :> IdempotencyKey :> ReqBody '[JSON] SaveResponseRequest :> ResponseResult 'PUT,
    submitResponse :: mode :- "submit" :> IdempotencyKey :> ReqBody '[JSON] SubmitResponseRequest :> ResponseResult 'POST,
    withdrawResponse :: mode :- "withdraw" :> IdempotencyKey :> MultiVerb 'POST '[JSON, ProblemJSON] (ProblemResponses 202 "Withdrawal accepted" RemovalAccepted) (Result RemovalAccepted)
  }
  deriving stock (Generic)

data SubjectResponseApi mode = SubjectResponseApi
  { invitationPreview ::
      mode
        :- MultiVerb 'GET '[JSON, ProblemJSON] (ProblemResponses 200 "Invitation and consent" InvitationPreview) (Result InvitationPreview),
    response :: mode :- "response" :> NamedRoutes ResponseApi
  }
  deriving stock (Generic)
