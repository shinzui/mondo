{-# LANGUAGE EmptyCase #-}

module Mondo.Instrument.AuthoringApi
  ( AuthoringApi (..),
    DraftRequest (..),
    DraftQuestion (..),
    PublishRequest (..),
    SettingsRequest (..),
    PolicyRequest (..),
    DeadlineRequest (..),
    DraftResponse (..),
    RevisionResponse (..),
    RevisionPage (..),
    AuthorityResponse (..),
    PublicAccessRequest (..),
    PublicAccessResponse (..),
    JsonObject (..),
  )
where

import Control.Lens ((&), (?~))
import Data.Aeson (FromJSON, ToJSON, Value)
import Data.OpenApi (NamedSchema (..), OpenApiType (..), OpenApiTypeValue (..), ToSchema (..), type_)
import Data.SOP (I (..), NS (..))
import Data.Text (Text)
import Data.Time (UTCTime)
import GHC.Generics (Generic)
import Mondo.Api.Problem (Problem, ProblemItem, ProblemJSON, ProblemResponses, Result)
import Numeric.Natural (Natural)
import Relay.Pagination (Connection)
import Relay.Pagination.Servant (RelayPage, RelayPageError)
import Relay.Pagination.Servant.OpenApi ()
import Servant.API
import Servant.API.MultiVerb (AsUnion (..), MultiVerb, RespondAs)

newtype JsonObject = JsonObject {value :: Value}
  deriving stock (Eq, Show)
  deriving newtype (FromJSON, ToJSON)

instance ToSchema JsonObject where
  declareNamedSchema _ = pure (NamedSchema Nothing (mempty & type_ ?~ OpenApiTypeSingle OpenApiObject))

data DraftRequest = DraftRequest
  { questions :: ![DraftQuestion],
    consentText :: !Text
  }
  deriving stock (Eq, Generic, Show)
  deriving anyclass (FromJSON, ToJSON, ToSchema)

data DraftQuestion = DraftQuestion
  { id :: !(Maybe Text),
    prompt :: !Text,
    domain :: !JsonObject,
    required :: !Bool,
    rule :: !(Maybe JsonObject),
    section :: !(Maybe JsonObject)
  }
  deriving stock (Eq, Generic, Show)
  deriving anyclass (FromJSON, ToJSON, ToSchema)

data PublishRequest = PublishRequest
  { draftSequence :: !Natural,
    expectedCurrentRevision :: !Natural
  }
  deriving stock (Eq, Generic, Show)
  deriving anyclass (FromJSON, ToJSON, ToSchema)

data SettingsRequest = SettingsRequest
  { voluntary :: !Bool,
    minimumGroupSize :: !(Maybe Natural),
    retentionDays :: !(Maybe Natural)
  }
  deriving stock (Eq, Generic, Show)
  deriving anyclass (FromJSON, ToJSON, ToSchema)

newtype PolicyRequest = PolicyRequest {identityPolicy :: Text}
  deriving stock (Eq, Generic, Show)
  deriving anyclass (FromJSON, ToJSON, ToSchema)

newtype DeadlineRequest = DeadlineRequest {deadline :: Maybe UTCTime}
  deriving stock (Eq, Generic, Show)
  deriving anyclass (FromJSON, ToJSON, ToSchema)

data DraftResponse = DraftResponse
  { sequenceNumber :: !Natural,
    definition :: !JsonObject,
    problems :: ![ProblemItem],
    drafter :: !Text
  }
  deriving stock (Eq, Generic, Show)
  deriving anyclass (FromJSON, ToJSON, ToSchema)

data RevisionResponse = RevisionResponse
  { revision :: !Natural,
    definition :: !JsonObject,
    draftSequence :: !Natural,
    publishedBy :: !Text,
    publishedAt :: !UTCTime
  }
  deriving stock (Eq, Generic, Show)
  deriving anyclass (FromJSON, ToJSON, ToSchema)

type RevisionPageResponses =
  '[ RespondAs JSON 200 "Page of revisions" (Connection RevisionResponse),
     RespondAs JSON 400 "Invalid pagination" RelayPageError,
     RespondAs ProblemJSON 404 "Instrument unavailable" Problem,
     RespondAs ProblemJSON 503 "Dependency unavailable" Problem
   ]

data RevisionPage
  = RevisionPageOk !(Connection RevisionResponse)
  | RevisionPageBadRequest !RelayPageError
  | RevisionPageMissing !Problem
  | RevisionPageUnavailable !Problem
  deriving stock (Eq, Show)

instance AsUnion RevisionPageResponses RevisionPage where
  toUnion = \case
    RevisionPageOk page -> Z (I page)
    RevisionPageBadRequest failure -> S (Z (I failure))
    RevisionPageMissing failure -> S (S (Z (I failure)))
    RevisionPageUnavailable failure -> S (S (S (Z (I failure))))
  fromUnion = \case
    Z (I page) -> RevisionPageOk page
    S (Z (I failure)) -> RevisionPageBadRequest failure
    S (S (Z (I failure))) -> RevisionPageMissing failure
    S (S (S (Z (I failure)))) -> RevisionPageUnavailable failure
    S (S (S (S impossible))) -> case impossible of {}

data AuthorityResponse = AuthorityResponse
  { state :: !Text,
    currentRevision :: !Natural,
    identityPolicy :: !Text,
    voluntary :: !Bool,
    minimumGroupSize :: !Natural,
    retentionDays :: !(Maybe Natural),
    deadline :: !(Maybe UTCTime)
  }
  deriving stock (Eq, Generic, Show)
  deriving anyclass (FromJSON, ToJSON, ToSchema)

-- | Every field is optional. An absent field takes its default: access off,
-- no origins, plain posts and proof of work off, the configured daily cap and
-- no success page and English wording.
data PublicAccessRequest = PublicAccessRequest
  { enabled :: !(Maybe Bool),
    allowedOrigins :: !(Maybe [Text]),
    plainPost :: !(Maybe Bool),
    proofOfWork :: !(Maybe Bool),
    dailyCap :: !(Maybe Integer),
    successUrl :: !(Maybe Text),
    locale :: !(Maybe Text)
  }
  deriving stock (Eq, Generic, Show)
  deriving anyclass (FromJSON, ToJSON, ToSchema)

data PublicAccessResponse = PublicAccessResponse
  { enabled :: !Bool,
    allowedOrigins :: ![Text],
    plainPost :: !Bool,
    proofOfWork :: !Bool,
    dailyCap :: !Natural,
    successUrl :: !(Maybe Text),
    locale :: !Text
  }
  deriving stock (Eq, Generic, Show)
  deriving anyclass (FromJSON, ToJSON, ToSchema)

type Change method body response =
  Header' '[Required, Strict] "Idempotency-Key" Text
    :> ReqBody '[JSON] body
    :> MultiVerb method '[JSON, ProblemJSON] (ProblemResponses 200 "Current representation" response) (Result response)

type QueryResponse response = MultiVerb 'GET '[JSON, ProblemJSON] (ProblemResponses 200 "Current representation" response) (Result response)

data AuthoringApi mode = AuthoringApi
  { replaceDraft :: mode :- "draft" :> Change 'PUT DraftRequest DraftResponse,
    getDraft :: mode :- "draft" :> QueryResponse DraftResponse,
    publishRevision ::
      mode
        :- "revisions"
          :> Header' '[Required, Strict] "Idempotency-Key" Text
          :> ReqBody '[JSON] PublishRequest
          :> MultiVerb 'POST '[JSON, ProblemJSON] (ProblemResponses 201 "Published revision" RevisionResponse) (Result RevisionResponse),
    getRevision :: mode :- "revisions" :> Capture "number" Natural :> QueryResponse RevisionResponse,
    listRevisions ::
      mode
        :- "revisions"
          :> RelayPage 20 100
          :> MultiVerb 'GET '[JSON, ProblemJSON] RevisionPageResponses RevisionPage,
    changeSettings :: mode :- "settings" :> Change 'PUT SettingsRequest AuthorityResponse,
    changePolicy :: mode :- "identity-policy" :> Change 'PUT PolicyRequest AuthorityResponse,
    openInstrument :: mode :- "open" :> Change 'POST DeadlineRequest AuthorityResponse,
    changeDeadline :: mode :- "deadline" :> Change 'PUT DeadlineRequest AuthorityResponse,
    closeInstrument ::
      mode
        :- "close"
          :> Header' '[Required, Strict] "Idempotency-Key" Text
          :> MultiVerb 'POST '[JSON, ProblemJSON] (ProblemResponses 200 "Closed instrument" AuthorityResponse) (Result AuthorityResponse),
    setPublicAccess :: mode :- "public-access" :> Change 'PUT PublicAccessRequest PublicAccessResponse,
    getPublicAccess :: mode :- "public-access" :> QueryResponse PublicAccessResponse
  }
  deriving stock (Generic)
