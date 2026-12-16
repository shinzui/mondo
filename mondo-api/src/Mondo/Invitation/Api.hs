{-# LANGUAGE EmptyCase #-}

module Mondo.Invitation.Api
  ( AudienceRequest (..),
    AudienceSubject (..),
    AudienceResponse (..),
    AudienceMember (..),
    AudienceResult (..),
    InvitationResponse (..),
    IssueAudience,
    IssueLinkInvitation,
    LinkInvitationRequest (..),
    LinkRequest (..),
    RequiredDeadline (..),
    LinkCredential (..),
    LinkIssueResponse (..),
    InvitationPreview (..),
    InvitationAck (..),
    OwnerInvitationApi (..),
    LinkApi (..),
    DeclineSubject,
    MondoLink (..),
    ListMyInvitations,
    MyInvitation (..),
    MyInvitationPage (..),
  )
where

import Data.Aeson (FromJSON, ToJSON (..), defaultOptions, genericToJSON, omitNothingFields)
import Data.ByteString (ByteString)
import Data.OpenApi (ToParamSchema (..), ToSchema)
import Data.Proxy (Proxy (..))
import Data.SOP (I (..), NS (..))
import Data.Text (Text)
import Data.Text.Encoding qualified as Text
import Data.Text.Encoding.Error (lenientDecode)
import Data.Time (UTCTime)
import GHC.Generics (Generic)
import Mondo.Api.Auth (Authenticated)
import Mondo.Api.Problem (Problem, ProblemJSON, ProblemResponses, Result)
import Numeric.Natural (Natural)
import Relay.Pagination (Connection)
import Relay.Pagination.Servant (RelayPage, RelayPageError)
import Relay.Pagination.Servant.OpenApi ()
import Servant.API
import Servant.API.MultiVerb (AsUnion (..), MultiVerb, RespondAs)

data AudienceSubject = AudienceSubject
  { kind :: !Text,
    subject :: !Text
  }
  deriving stock (Eq, Generic, Show)
  deriving anyclass (FromJSON, ToJSON, ToSchema)

data AudienceRequest = AudienceRequest
  { subjects :: ![AudienceSubject],
    deadline :: !(Maybe UTCTime)
  }
  deriving stock (Eq, Generic, Show)
  deriving anyclass (FromJSON, ToJSON, ToSchema)

data InvitationResponse = InvitationResponse
  { invitationId :: !Text,
    instrumentId :: !Text,
    revision :: !Natural,
    state :: !(Maybe Text),
    deadline :: !(Maybe UTCTime)
  }
  deriving stock (Eq, Generic, Show)
  deriving anyclass (FromJSON, ToSchema)

instance ToJSON InvitationResponse where
  toJSON = genericToJSON defaultOptions {omitNothingFields = True}

data AudienceMember = AudienceMember
  { subject :: !AudienceSubject,
    disposition :: !Text,
    invitation :: !(Maybe InvitationResponse),
    problem :: !(Maybe Problem)
  }
  deriving stock (Eq, Generic, Show)
  deriving anyclass (FromJSON, ToSchema)

instance ToJSON AudienceMember where
  toJSON = genericToJSON defaultOptions {omitNothingFields = True}

newtype AudienceResponse = AudienceResponse {members :: [AudienceMember]}
  deriving stock (Eq, Generic, Show)
  deriving anyclass (FromJSON, ToJSON, ToSchema)

type OrdinaryAudienceResponses = ProblemResponses 200 "Per-subject issuance results" AudienceResponse

type AudienceResponses =
  RespondAs ProblemJSON 413 "Audience exceeds the configured limit" Problem
    ': OrdinaryAudienceResponses

data AudienceResult
  = AudienceLimit !Problem
  | AudienceResult !(Result AudienceResponse)
  deriving stock (Eq, Show)

instance AsUnion AudienceResponses AudienceResult where
  toUnion (AudienceLimit problem) = Z (I problem)
  toUnion (AudienceResult result) = S (toUnion @OrdinaryAudienceResponses result)
  fromUnion (Z (I problem)) = AudienceLimit problem
  fromUnion (S result) = AudienceResult (fromUnion @OrdinaryAudienceResponses result)

type IssueAudience =
  Authenticated
    :> Capture "instrumentId" Text
    :> "invitations"
    :> Header' '[Required, Strict] "Idempotency-Key" Text
    :> Description "Issue invitations to a fixed audience. The configured limit defaults to 1,000 subjects. The response includes each accepted, existing or unissued subject."
    :> ReqBody '[JSON] AudienceRequest
    :> MultiVerb 'POST '[JSON, ProblemJSON] AudienceResponses AudienceResult

data LinkInvitationRequest = LinkInvitationRequest
  { recipientReference :: !(Maybe Text),
    deadline :: !(Maybe UTCTime),
    expiresAt :: !(Maybe UTCTime)
  }
  deriving stock (Eq, Generic, Show)
  deriving anyclass (FromJSON, ToJSON, ToSchema)

newtype LinkRequest = LinkRequest {expiresAt :: Maybe UTCTime}
  deriving stock (Eq, Generic, Show)
  deriving anyclass (FromJSON, ToJSON, ToSchema)

data LinkCredential = LinkCredential
  { number :: !Natural,
    token :: !(Maybe Text),
    expiresAt :: !UTCTime
  }
  deriving stock (Eq, Generic)
  deriving anyclass (FromJSON, ToJSON, ToSchema)

instance Show LinkCredential where
  show _ = "LinkCredential <redacted>"

data LinkIssueResponse = LinkIssueResponse
  { invitation :: !InvitationResponse,
    link :: !(Maybe LinkCredential)
  }
  deriving stock (Eq, Generic, Show)
  deriving anyclass (FromJSON, ToJSON, ToSchema)

data InvitationPreview = InvitationPreview
  { invitation :: !InvitationResponse,
    title :: !Text,
    identityPolicy :: !Text,
    attribution :: !Text,
    voluntary :: !Bool,
    retentionDays :: !Natural,
    consentText :: !Text,
    participation :: !Text
  }
  deriving stock (Eq, Generic, Show)
  deriving anyclass (FromJSON, ToJSON, ToSchema)

newtype InvitationAck = InvitationAck {invitationId :: Text}
  deriving stock (Eq, Generic, Show)
  deriving anyclass (FromJSON, ToJSON, ToSchema)

newtype MondoLink = MondoLink {credentialBytes :: ByteString}

instance FromHttpApiData MondoLink where
  parseUrlPiece = Right . MondoLink . Text.encodeUtf8
  parseHeader = Right . MondoLink

instance ToHttpApiData MondoLink where
  toUrlPiece (MondoLink value) = Text.decodeUtf8With lenientDecode value
  toHeader (MondoLink value) = value

instance ToParamSchema MondoLink where
  toParamSchema _ = toParamSchema (Proxy @Text)

type IdempotencyKey = Header' '[Required, Strict] "Idempotency-Key" Text

type IssueLinkInvitation =
  Authenticated
    :> Capture "instrumentId" Text
    :> "link-invitations"
    :> IdempotencyKey
    :> ReqBody '[JSON] LinkInvitationRequest
    :> MultiVerb 'POST '[JSON, ProblemJSON] (ProblemResponses 201 "Link invitation" LinkIssueResponse) (Result LinkIssueResponse)

type Ack method =
  MultiVerb method '[JSON, ProblemJSON] (ProblemResponses 200 "Invitation command acknowledged" InvitationAck) (Result InvitationAck)

data OwnerInvitationApi mode = OwnerInvitationApi
  { replaceLink ::
      mode
        :- "links"
          :> IdempotencyKey
          :> ReqBody '[JSON] LinkRequest
          :> MultiVerb 'POST '[JSON, ProblemJSON] (ProblemResponses 200 "Replacement link" LinkIssueResponse) (Result LinkIssueResponse),
    revokeLink :: mode :- "links" :> Capture "number" Natural :> "revoke" :> IdempotencyKey :> Ack 'POST,
    revokeInvitation :: mode :- "revoke" :> IdempotencyKey :> Ack 'POST,
    extendDeadline :: mode :- "deadline" :> IdempotencyKey :> ReqBody '[JSON] RequiredDeadline :> Ack 'PUT
  }
  deriving stock (Generic)

newtype RequiredDeadline = RequiredDeadline {deadline :: UTCTime}
  deriving stock (Eq, Generic, Show)
  deriving anyclass (FromJSON, ToJSON, ToSchema)

data LinkApi mode = LinkApi
  { getLinkInvitation ::
      mode
        :- "invitation"
          :> Header "Mondo-Link" MondoLink
          :> MultiVerb 'GET '[JSON, ProblemJSON] (ProblemResponses 200 "Link holder's invitation and consent" InvitationPreview) (Result InvitationPreview),
    declineLink :: mode :- "decline" :> Header "Mondo-Link" MondoLink :> Header "Idempotency-Key" Text :> Ack 'POST
  }
  deriving stock (Generic)

type DeclineSubject =
  Authenticated :> "invitations" :> Capture "invitationId" Text :> "decline" :> IdempotencyKey :> Ack 'POST

data MyInvitation = MyInvitation
  { invitation :: !InvitationResponse,
    title :: !Text,
    issuedAt :: !UTCTime,
    endedAt :: !(Maybe UTCTime),
    participation :: !Text
  }
  deriving stock (Eq, Generic, Show)
  deriving anyclass (FromJSON, ToJSON, ToSchema)

type MyInvitationPageResponses =
  '[ RespondAs JSON 200 "Page of your invitations" (Connection MyInvitation),
     RespondAs JSON 400 "Invalid pagination" RelayPageError,
     RespondAs ProblemJSON 503 "Dependency unavailable" Problem
   ]

data MyInvitationPage
  = MyInvitationPageOk !(Connection MyInvitation)
  | MyInvitationPageInvalid !RelayPageError
  | MyInvitationPageUnavailable !Problem
  deriving stock (Eq, Show)

instance AsUnion MyInvitationPageResponses MyInvitationPage where
  toUnion (MyInvitationPageOk page) = Z (I page)
  toUnion (MyInvitationPageInvalid problem) = S (Z (I problem))
  toUnion (MyInvitationPageUnavailable problem) = S (S (Z (I problem)))
  fromUnion (Z (I page)) = MyInvitationPageOk page
  fromUnion (S (Z (I problem))) = MyInvitationPageInvalid problem
  fromUnion (S (S (Z (I problem)))) = MyInvitationPageUnavailable problem
  fromUnion (S (S (S impossible))) = case impossible of {}

type ListMyInvitations =
  Authenticated :> "invitations" :> RelayPage 20 100 :> MultiVerb 'GET '[JSON, ProblemJSON] MyInvitationPageResponses MyInvitationPage
