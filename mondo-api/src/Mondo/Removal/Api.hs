module Mondo.Removal.Api
  ( OperatorRemovalApi (..),
    ErasureRequest (..),
    ErasureResult (..),
    RemovalAccepted (..),
    RemovalStatus (..),
  )
where

import Data.Aeson (FromJSON, ToJSON)
import Data.OpenApi (ToSchema)
import Data.SOP (I (..), NS (..))
import Data.Text (Text)
import Data.Time (UTCTime)
import GHC.Generics (Generic)
import Mondo.Api.Problem (ProblemJSON, ProblemResponses, Result)
import Numeric.Natural (Natural)
import Servant.API
import Servant.API.MultiVerb (AsUnion (..), MultiVerb, RespondAs)

-- | Exactly one target: a subject's kind and reference, a link holder's
-- invitation, or one visitor response.
data ErasureRequest = ErasureRequest
  { kind :: !(Maybe Text),
    subject :: !(Maybe Text),
    invitationId :: !(Maybe Text),
    responseId :: !(Maybe Text)
  }
  deriving stock (Eq, Generic)
  deriving anyclass (FromJSON, ToJSON, ToSchema)

newtype RemovalAccepted = RemovalAccepted {removalId :: Text}
  deriving stock (Eq, Generic)
  deriving anyclass (FromJSON, ToJSON, ToSchema)

data NoErasure = NoErasure {removed :: Natural}
  deriving stock (Eq, Generic)
  deriving anyclass (FromJSON, ToJSON, ToSchema)

data RemovalStatus = RemovalStatus
  { removalId :: !Text,
    cause :: !Text,
    state :: !Text,
    startedAt :: !UTCTime,
    completedAt :: !(Maybe UTCTime),
    streamCount :: !Natural
  }
  deriving stock (Eq, Generic)
  deriving anyclass (FromJSON, ToJSON, ToSchema)

type ErasureResponses = RespondAs JSON 200 "No target data remains" NoErasure ': ProblemResponses 202 "Erasure accepted" RemovalAccepted

data ErasureResult = ErasureNoTarget | ErasureOutcome !(Result RemovalAccepted)
  deriving stock (Eq)

instance AsUnion ErasureResponses ErasureResult where
  toUnion ErasureNoTarget = Z (I (NoErasure 0))
  toUnion (ErasureOutcome result) = S (toUnion @(ProblemResponses 202 "Erasure accepted" RemovalAccepted) result)
  fromUnion (Z _) = ErasureNoTarget
  fromUnion (S rest) = ErasureOutcome (fromUnion @(ProblemResponses 202 "Erasure accepted" RemovalAccepted) rest)

data OperatorRemovalApi mode = OperatorRemovalApi
  { erase ::
      mode
        :- "erasures"
          :> Header' '[Required, Strict] "Idempotency-Key" Text
          :> ReqBody '[JSON] ErasureRequest
          :> MultiVerb 'POST '[JSON, ProblemJSON] ErasureResponses ErasureResult,
    removalStatus ::
      mode
        :- "removals"
          :> Capture "removalId" Text
          :> MultiVerb 'GET '[JSON, ProblemJSON] (ProblemResponses 200 "Removal status" RemovalStatus) (Result RemovalStatus)
  }
  deriving stock (Generic)
