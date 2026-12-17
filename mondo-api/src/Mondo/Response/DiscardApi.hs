-- | The owner's and the operator's discard of visitor responses on one
-- instrument, under @/instruments/{instrumentId}/visitor-responses@.
module Mondo.Response.DiscardApi
  ( VisitorDiscardApi (..),
    DiscardWindowRequest (..),
    DiscardCount (..),
    DiscardStarted (..),
    DiscardStatus (..),
    DiscardWindowResult (..),
  )
where

import Data.Aeson (FromJSON, ToJSON)
import Data.OpenApi (ToSchema)
import Data.SOP (I (..), NS (..))
import Data.Text (Text)
import Data.Time (UTCTime)
import GHC.Generics (Generic)
import Mondo.Api.Problem (ProblemJSON, ProblemResponses, ProblemResponsesWith, Result)
import Numeric.Natural (Natural)
import Servant.API
import Servant.API.MultiVerb (AsUnion (..), MultiVerb, RespondAs)

-- | A window of submission times, from a start up to but not including an
-- end, and the number of responses the caller saw in its preview.
data DiscardWindowRequest = DiscardWindowRequest
  { submittedFrom :: !UTCTime,
    submittedTo :: !UTCTime,
    expectedCount :: !Natural
  }
  deriving stock (Eq, Generic)
  deriving anyclass (FromJSON, ToJSON, ToSchema)

newtype DiscardCount = DiscardCount {count :: Natural}
  deriving stock (Eq, Generic)
  deriving anyclass (FromJSON, ToJSON, ToSchema)

data DiscardStarted = DiscardStarted
  { removalId :: !Text,
    count :: !Natural
  }
  deriving stock (Eq, Generic)
  deriving anyclass (FromJSON, ToJSON, ToSchema)

data DiscardStatus = DiscardStatus
  { removalId :: !Text,
    cause :: !Text,
    state :: !Text,
    startedAt :: !UTCTime,
    completedAt :: !(Maybe UTCTime),
    count :: !Natural
  }
  deriving stock (Eq, Generic)
  deriving anyclass (FromJSON, ToJSON, ToSchema)

type DiscardWindowResponses = RespondAs JSON 200 "The window holds no visitor response; nothing was discarded" DiscardCount ': ProblemResponses 202 "Discard accepted" DiscardStarted

-- | An empty window, or the outcome of a discard that found responses.
data DiscardWindowResult = DiscardNothing | DiscardOutcome !(Result DiscardStarted)
  deriving stock (Eq)

instance AsUnion DiscardWindowResponses DiscardWindowResult where
  toUnion DiscardNothing = Z (I (DiscardCount 0))
  toUnion (DiscardOutcome result) = S (toUnion @(ProblemResponses 202 "Discard accepted" DiscardStarted) result)
  fromUnion (Z _) = DiscardNothing
  fromUnion (S rest) = DiscardOutcome (fromUnion @(ProblemResponses 202 "Discard accepted" DiscardStarted) rest)

data VisitorDiscardApi mode = VisitorDiscardApi
  { previewDiscard ::
      mode
        :- "discards"
          :> "preview"
          :> QueryParam' '[Required, Strict, Description "Start of the window, inclusive"] "submittedFrom" UTCTime
          :> QueryParam' '[Required, Strict, Description "End of the window, exclusive; no later than now"] "submittedTo" UTCTime
          :> MultiVerb 'GET '[JSON, ProblemJSON] (ProblemResponses 200 "Visitor responses the window would discard" DiscardCount) (Result DiscardCount),
    discardWindow ::
      mode
        :- "discards"
          :> Header' '[Required, Strict] "Idempotency-Key" Text
          :> ReqBody '[JSON] DiscardWindowRequest
          :> MultiVerb 'POST '[JSON, ProblemJSON] DiscardWindowResponses DiscardWindowResult,
    discardResponse ::
      mode
        :- Capture "responseId" Text
          :> "discard"
          :> Header' '[Required, Strict] "Idempotency-Key" Text
          :> MultiVerb 'POST '[JSON, ProblemJSON] (ProblemResponsesWith 202 "Discard accepted" "Instrument or response unavailable" DiscardStarted) (Result DiscardStarted),
    discardStatus ::
      mode
        :- "discards"
          :> Capture "removalId" Text
          :> MultiVerb 'GET '[JSON, ProblemJSON] (ProblemResponsesWith 200 "Discard status" "Instrument or discard unavailable" DiscardStatus) (Result DiscardStatus)
  }
  deriving stock (Generic)
