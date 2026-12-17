{-# LANGUAGE EmptyCase #-}

-- | The routes of the public process, which serves visitors with no
-- credential. It shares no route with the authenticated API.
module Mondo.Public.Api
  ( PublicApi (..),
    PublicFormApi (..),
    PublicFormDocument (..),
    PublicWork (..),
    PublicSubmission (..),
    PublicAnswerEntry (..),
    SubmissionBody (..),
    Received (..),
    received,
    PreflightResult (..),
    attributionStatement,
  )
where

import Data.Aeson (FromJSON (..), Options (..), ToJSON (..), Value, defaultOptions, genericToEncoding, genericToJSON)
import Data.OpenApi (ToSchema (..))
import Data.Proxy (Proxy (..))
import Data.SOP (I (..), NS (..))
import Data.Text (Text)
import Data.Time (UTCTime)
import GHC.Generics (Generic)
import Mondo.Api.Problem (Problem, ProblemJSON, ProblemResponsesWith, Result)
import Mondo.Instrument.AuthoringApi (JsonObject)
import Numeric.Natural (Natural)
import Servant.API
import Servant.API.MultiVerb (AsUnion (..), MultiVerb, RespondAs, RespondEmpty)
import Servant.Health (HealthApi)

data PublicApi mode = PublicApi
  { health :: mode :- "health" :> NamedRoutes HealthApi,
    form ::
      mode
        :- "f"
          :> Capture' '[Description "The instrument's identifier"] "instrumentId" Text
          :> Vault
          :> Header' '[Optional, Lenient, Description "The page asking, when a browser sends one"] "Origin" Text
          :> NamedRoutes PublicFormApi
  }
  deriving stock (Generic)

data PublicFormApi mode = PublicFormApi
  { readForm :: mode :- MultiVerb 'GET '[JSON] (ProblemResponsesWith 200 "The public form" "Form unavailable" PublicFormDocument) (Result PublicFormDocument),
    submitForm ::
      mode
        :- Header' '[Optional, Lenient, Description "A key for a submission without a form token, repeated on a retry. Ignored when the body carries a valid token, whose nonce is the key."] "Idempotency-Key" Text
          :> ReqBody' '[Required, Lenient] '[JSON] SubmissionBody
          :> MultiVerb 'POST '[JSON] (ProblemResponsesWith 200 "Submission received" "Form unavailable" Received) (Result Received),
    preflight :: mode :- MultiVerb 'OPTIONS '[JSON] PreflightResponses PreflightResult
  }
  deriving stock (Generic)

-- | What a visitor's page needs to show the form, and nothing about the
-- instrument beyond it: no title, owner, deadline or count.
data PublicFormDocument = PublicFormDocument
  { instrumentId :: !Text,
    revision :: !Natural,
    consentText :: !Text,
    attribution :: !Text,
    retentionDays :: !Natural,
    -- | Each question exactly as a revision's definition encodes it.
    questions :: ![JsonObject],
    -- | The signed form token to send back with the answers. Each read
    -- issues a new one, and one token admits one response.
    token :: !Text,
    -- | Seconds after issue before the token is accepted.
    minimumFillSeconds :: !Natural,
    -- | When the token stops being accepted.
    expiresAt :: !UTCTime,
    -- | The name of a field the page hides from people and sends empty.
    decoyField :: !Text,
    -- | Present when the owner requires proof of work.
    work :: !(Maybe PublicWork)
  }
  deriving stock (Eq, Generic, Show)
  deriving anyclass (FromJSON, ToSchema)

instance ToJSON PublicFormDocument where
  toJSON = genericToJSON defaultOptions {omitNothingFields = True}
  toEncoding = genericToEncoding defaultOptions {omitNothingFields = True}

-- | Find a decimal counter such that the SHA-256 digest of the token, a colon
-- and the counter begins with @bits@ zero bits; send it as @work@.
data PublicWork = PublicWork
  { algorithm :: !Text,
    bits :: !Natural
  }
  deriving stock (Eq, Generic, Show)
  deriving anyclass (FromJSON, ToJSON, ToSchema)

-- | The fixed statement every public form carries.
attributionStatement :: Text
attributionStatement =
  "Your answers are attributed to this submission and read by the owner of this form. They are not linked to an account."

data PublicSubmission = PublicSubmission
  { revision :: !Natural,
    answers :: ![PublicAnswerEntry],
    -- | The token of the form this answers. Required unless the owner allows
    -- plain posts and the request comes from an allowed origin.
    token :: !(Maybe Text),
    -- | The decoy field; a person leaves it empty.
    website :: !(Maybe Text),
    -- | The proof-of-work counter, when the form asks for one.
    work :: !(Maybe Text)
  }
  deriving stock (Eq, Generic, Show)
  deriving anyclass (ToJSON, ToSchema)

data PublicAnswerEntry = PublicAnswerEntry
  { question :: !Text,
    answer :: !JsonObject
  }
  deriving stock (Eq, Generic, Show)
  deriving anyclass (ToJSON, ToSchema)

-- | The submission body as the route receives it: any JSON value, so that
-- the handler checks size, then the form, then the origin, before it
-- checks the structure. Its schema is that of 'PublicSubmission'.
newtype SubmissionBody = SubmissionBody {value :: Value}
  deriving stock (Eq, Show)
  deriving newtype (FromJSON, ToJSON)

instance ToSchema SubmissionBody where
  declareNamedSchema _ = declareNamedSchema (Proxy @PublicSubmission)

newtype Received = Received {status :: Text}
  deriving stock (Eq, Generic, Show)
  deriving anyclass (FromJSON, ToJSON, ToSchema)

received :: Received
received = Received "received"

type PreflightResponses =
  '[ RespondEmpty 204 "Preflight answered; the allow headers are present only for an allowed origin",
     RespondAs ProblemJSON 404 "Form unavailable" Problem,
     RespondAs ProblemJSON 503 "Dependency unavailable" Problem
   ]

data PreflightResult
  = PreflightAnswered
  | PreflightMissing !Problem
  | PreflightUnavailable !Problem
  deriving stock (Eq, Show)

instance AsUnion PreflightResponses PreflightResult where
  toUnion = \case
    PreflightAnswered -> Z (I ())
    PreflightMissing problem -> S (Z (I problem))
    PreflightUnavailable problem -> S (S (Z (I problem)))
  fromUnion = \case
    Z (I ()) -> PreflightAnswered
    S (Z (I problem)) -> PreflightMissing problem
    S (S (Z (I problem))) -> PreflightUnavailable problem
    S (S (S impossible)) -> case impossible of {}
