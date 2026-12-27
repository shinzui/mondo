{-# LANGUAGE EmptyCase #-}

module Mondo.Results.Api
  ( InstrumentResultsApi (..),
    ReadResponseResult,
    ResultsPage (..),
    ProgressResult (..),
    IntakeReport (..),
    IntakeHour (..),
    InvitationResult (..),
    InstrumentResults (..),
    QuestionResult (..),
    ResultMetrics (..),
    AnswerBucket (..),
    BucketValue (..),
    ZeroRange (..),
    OpenAnswerPage (..),
    OpenAnswer (..),
    ProgramResponsePage (..),
    OwnerResponse (..),
  )
where

import Control.Lens ((&), (?~))
import Data.Aeson (FromJSON, ToJSON (..), Value, defaultOptions, genericToJSON, omitNothingFields)
import Data.Map.Strict (Map)
import Data.OpenApi (ToSchema)
import Data.OpenApi qualified as OpenApi
import Data.SOP (I (..), NS (..))
import Data.Text (Text)
import Data.Time (UTCTime)
import GHC.Generics (Generic)
import Mondo.Api.Auth (Authenticated)
import Mondo.Api.Problem (Problem, ProblemJSON, ProblemResponses, Result)
import Mondo.Instrument.AuthoringApi (JsonObject)
import Mondo.Response.Api (ReviewedStep)
import Numeric.Natural (Natural)
import Relay.Pagination (Connection)
import Relay.Pagination.Servant (RelayPage, RelayPageError)
import Relay.Pagination.Servant.OpenApi ()
import Servant.API
import Servant.API.MultiVerb (AsUnion (..), MultiVerb, RespondAs)

-- | Requests to a public instrument by UTC hour and outcome. Accepted totals
-- follow the instrument's disclosure policy: a suppressed count is null and
-- no breakdown reveals it.
data IntakeReport = IntakeReport
  { instrumentId :: !Text,
    from :: !UTCTime,
    to :: !UTCTime,
    -- | Accepted visitor responses in the range, when disclosable.
    accepted :: !(Maybe Natural),
    hours :: ![IntakeHour]
  }
  deriving stock (Eq, Generic, Show)
  deriving anyclass (FromJSON, ToSchema)

instance ToJSON IntakeReport where
  toJSON = genericToJSON defaultOptions {omitNothingFields = True}

data IntakeHour = IntakeHour
  { hour :: !UTCTime,
    -- | Accepted in this hour, when every hour's count is disclosable.
    accepted :: !(Maybe Natural),
    -- | Requests by outcome other than accepted: replayed, invalid_answers,
    -- dropped_decoy, dropped_too_fast, dropped_work, refused_token,
    -- refused_origin, refused_rate, refused_cap, invalid_request,
    -- unavailable and read. Replays are left out while accepted is.
    outcomes :: !(Map Text Natural)
  }
  deriving stock (Eq, Generic, Show)
  deriving anyclass (FromJSON, ToSchema)

instance ToJSON IntakeHour where
  toJSON = genericToJSON defaultOptions {omitNothingFields = True}

data ProgressResult = ProgressResult
  { asked :: !(Maybe Natural),
    started :: !(Maybe Natural),
    submitted :: !(Maybe Natural),
    notSubmitted :: !(Maybe Natural),
    visitorSubmissions :: !(Maybe Natural)
  }
  deriving stock (Eq, Generic)
  deriving anyclass (FromJSON, ToSchema)

instance ToJSON ProgressResult where
  toJSON = genericToJSON defaultOptions {omitNothingFields = True}

data InvitationResult = InvitationResult
  { invitationId :: !Text,
    revision :: !Natural,
    respondentKind :: !Text,
    subject :: !(Maybe Text),
    invitationState :: !Text,
    participation :: !Text,
    issuedAt :: !UTCTime
  }
  deriving stock (Eq, Generic)
  deriving anyclass (FromJSON, ToJSON, ToSchema)

data InstrumentResults = InstrumentResults
  { instrumentId :: !Text,
    revision :: !(Maybe Natural),
    throughPosition :: !(Maybe Natural),
    withheld :: !Bool,
    responses :: !(Maybe Natural),
    questions :: !(Connection QuestionResult)
  }
  deriving stock (Eq, Generic)
  deriving anyclass (FromJSON, ToSchema)

instance ToJSON InstrumentResults where
  toJSON = genericToJSON defaultOptions {omitNothingFields = True}

data QuestionResult = QuestionResult
  { questionId :: !Text,
    prompt :: !Text,
    domain :: !JsonObject,
    withheld :: !Bool,
    metrics :: !(Maybe ResultMetrics)
  }
  deriving stock (Eq, Generic)
  deriving anyclass (FromJSON, ToSchema)

instance ToJSON QuestionResult where
  toJSON = genericToJSON defaultOptions {omitNothingFields = True}

data ResultMetrics = ResultMetrics
  { answered :: !Natural,
    blank :: !Natural,
    skipped :: !Natural,
    counts :: !(Maybe [AnswerBucket]),
    summary :: !(Maybe JsonObject),
    zeroRanges :: ![ZeroRange]
  }
  deriving stock (Eq, Generic)
  deriving anyclass (FromJSON, ToJSON, ToSchema)

newtype BucketValue = BucketValue Value
  deriving stock (Eq)
  deriving newtype (FromJSON, ToJSON)

instance ToSchema BucketValue where
  declareNamedSchema _ =
    pure $
      OpenApi.NamedSchema Nothing $
        mempty & OpenApi.oneOf ?~ map scalar [OpenApi.OpenApiBoolean, OpenApi.OpenApiString, OpenApi.OpenApiInteger]
    where
      scalar kind = OpenApi.Inline (mempty & OpenApi.type_ ?~ OpenApi.OpenApiTypeSingle kind)

data AnswerBucket = AnswerBucket {value :: !BucketValue, count :: !Natural}
  deriving stock (Eq, Generic)
  deriving anyclass (FromJSON, ToJSON, ToSchema)

data ZeroRange = ZeroRange {low :: !Int, high :: !Int}
  deriving stock (Eq, Generic)
  deriving anyclass (FromJSON, ToJSON, ToSchema)

data OpenAnswerPage = OpenAnswerPage
  { instrumentId :: !Text,
    revision :: !(Maybe Natural),
    throughPosition :: !(Maybe Natural),
    withheld :: !Bool,
    answers :: !(Connection OpenAnswer)
  }
  deriving stock (Eq, Generic)
  deriving anyclass (FromJSON, ToJSON, ToSchema)

data OpenAnswer = OpenAnswer
  { responseId :: !Text,
    revision :: !Natural,
    respondentKind :: !Text,
    subject :: !(Maybe Text),
    submittedAt :: !UTCTime,
    answer :: !JsonObject
  }
  deriving stock (Eq, Generic)
  deriving anyclass (FromJSON, ToJSON, ToSchema)

data OwnerResponse = OwnerResponse
  { responseId :: !Text,
    instrumentId :: !Text,
    revision :: !Natural,
    throughPosition :: !(Maybe Natural),
    respondentKind :: !Text,
    subject :: !(Maybe Text),
    recipientReference :: !(Maybe Text),
    collectionMode :: !Text,
    runReference :: !(Maybe Text),
    submittedAt :: !UTCTime,
    definition :: !JsonObject,
    path :: ![ReviewedStep],
    answers :: !(Map Text JsonObject)
  }
  deriving stock (Eq, Generic)
  deriving anyclass (FromJSON, ToJSON, ToSchema)

data ProgramResponsePage = ProgramResponsePage
  { instrumentId :: !Text,
    revision :: !Natural,
    throughPosition :: !(Maybe Natural),
    withheld :: !Bool,
    responses :: !(Connection OwnerResponse)
  }
  deriving stock (Eq, Generic)
  deriving anyclass (FromJSON, ToJSON, ToSchema)

type ResultsPageResponses a =
  '[ RespondAs JSON 200 "Results page" a,
     RespondAs JSON 400 "Invalid pagination" RelayPageError,
     RespondAs ProblemJSON 404 "Resource unavailable" Problem,
     RespondAs ProblemJSON 503 "Dependency unavailable" Problem
   ]

data ResultsPage a
  = ResultsPageOk !a
  | ResultsPageBadRequest !RelayPageError
  | ResultsPageMissing !Problem
  | ResultsPageUnavailable !Problem
  deriving stock (Eq)

instance AsUnion (ResultsPageResponses a) (ResultsPage a) where
  toUnion = \case
    ResultsPageOk page -> Z (I page)
    ResultsPageBadRequest failure -> S (Z (I failure))
    ResultsPageMissing failure -> S (S (Z (I failure)))
    ResultsPageUnavailable failure -> S (S (S (Z (I failure))))
  fromUnion = \case
    Z (I page) -> ResultsPageOk page
    S (Z (I failure)) -> ResultsPageBadRequest failure
    S (S (Z (I failure))) -> ResultsPageMissing failure
    S (S (S (Z (I failure)))) -> ResultsPageUnavailable failure
    S (S (S (S impossible))) -> case impossible of {}

type GetResult a = MultiVerb 'GET '[JSON, ProblemJSON] (ProblemResponses 200 "Current result" a) (Result a)

type GetPage a = RelayPage 50 200 :> MultiVerb 'GET '[JSON, ProblemJSON] (ResultsPageResponses a) (ResultsPage a)

type ReadResponseResult = "responses" :> Authenticated :> Capture "responseId" Text :> GetResult OwnerResponse

data InstrumentResultsApi mode = InstrumentResultsApi
  { instrumentProgress :: mode :- "progress" :> GetResult ProgressResult,
    instrumentIntake ::
      mode
        :- "intake"
          :> QueryParam' '[Required, Strict, Description "First UTC hour of the range, inclusive"] "from" UTCTime
          :> QueryParam' '[Required, Strict, Description "End of the range, exclusive; at most 31 days after from"] "to" UTCTime
          :> GetResult IntakeReport,
    instrumentInvitations :: mode :- "invitations" :> GetPage (Connection InvitationResult),
    instrumentResults :: mode :- "results" :> QueryParam "revision" Natural :> GetPage InstrumentResults,
    openAnswers :: mode :- "results" :> "questions" :> Capture "questionId" Text :> "answers" :> QueryParam "revision" Natural :> GetPage OpenAnswerPage,
    instrumentResponses :: mode :- "responses" :> QueryParam "revision" Natural :> GetPage ProgramResponsePage
  }
  deriving stock (Generic)
