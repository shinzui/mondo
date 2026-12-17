{-# LANGUAGE EmptyCase #-}

module Mondo.Api.Problem
  ( Problem (..),
    ProblemItem (..),
    ProblemJSON,
    ProblemCode (..),
    problemFor,
    ProblemResponses,
    ProblemResponsesWith,
    Result (..),
    resultFor,
    resultWithProblems,
  )
where

import Data.Aeson
  ( FromJSON (..),
    ToJSON (..),
    defaultOptions,
    eitherDecode,
    encode,
    genericParseJSON,
    genericToJSON,
  )
import Data.Aeson qualified as Aeson
import Data.OpenApi (ToSchema (..), defaultSchemaOptions, genericDeclareNamedSchema)
import Data.OpenApi qualified as OpenApi
import Data.SOP (I (..), NS (..))
import Data.Text (Text)
import GHC.Generics (Generic)
import GHC.TypeLits (Nat, Symbol)
import Network.HTTP.Media ((//))
import Servant.API (Accept (..), JSON, MimeRender (..), MimeUnrender (..))
import Servant.API.MultiVerb (AsUnion (..), RespondAs)

data Problem = Problem
  { typeUri :: !Text,
    title :: !Text,
    status :: !Int,
    detail :: !Text,
    code :: !Text,
    retryable :: !Bool,
    errors :: !(Maybe [ProblemItem])
  }
  deriving stock (Eq, Generic, Show)

data ProblemItem = ProblemItem
  { questionId :: !(Maybe Text),
    code :: !Text
  }
  deriving stock (Eq, Generic, Show)
  deriving anyclass (ToJSON, FromJSON, ToSchema)

problemField :: String -> String
problemField "typeUri" = "type"
problemField field = field

instance ToJSON Problem where
  toJSON = genericToJSON defaultOptions {Aeson.fieldLabelModifier = problemField, Aeson.omitNothingFields = True}

instance FromJSON Problem where
  parseJSON = genericParseJSON defaultOptions {Aeson.fieldLabelModifier = problemField}

instance ToSchema Problem where
  declareNamedSchema = genericDeclareNamedSchema defaultSchemaOptions {OpenApi.fieldLabelModifier = problemField}

data ProblemJSON

instance Accept ProblemJSON where
  contentType _ = "application" // "problem+json"

instance MimeRender ProblemJSON Problem where
  mimeRender _ = encode

instance MimeUnrender ProblemJSON Problem where
  mimeUnrender _ = eitherDecode

data ProblemCode
  = InvalidRequest
  | Unauthenticated
  | Forbidden
  | RouteNotFound
  | InstrumentNotFound
  | RequestKeyConflict
  | InstrumentConflict
  | DraftChanged
  | DraftRequired
  | RevisionConflict
  | InstrumentClosed
  | InstrumentNotOpen
  | AudienceTooLarge
  | InvitationNotFound
  | InvitationEnded
  | LinkNotFound
  | LinkReplacementUnavailable
  | ResponseNotFound
  | ResultQuestionNotFound
  | ResultRevisionNotFound
  | RemovalNotFound
  | ResponseEnded
  | ResponseChanged
  | RevisionAcknowledgementRequired
  | ResponseRevisionMismatch
  | AnswerInvalid
  | ResponseIncomplete
  | RunReferenceRequired
  | PublishRequiresPerson
  | PublicAccessRequiresPerson
  | DiscardRequiresPerson
  | ResponseNotDiscardable
  | DiscardCountChanged
  | DiscardTooLarge
  | PublicAccessInvalid
  | DefinitionInvalid
  | QuestionDomainChanged
  | NoPublishedRevision
  | RetentionPeriodRequired
  | SettingsFixed
  | IdentityPolicyFixed
  | DeadlineInvalid
  | IdentityPolicyNotSupported
  | BodyTooLarge
  | MethodNotAllowed
  | UnsupportedMediaType
  | NotAcceptable
  | FormNotFound
  | FormChanged
  | OriginNotAllowed
  | RateLimited
  | FormExpired
  | FormTokenRequired
  | ViewPending
  | DependencyUnavailable
  | InternalError
  deriving stock (Eq, Show)

problemFor :: ProblemCode -> Problem
problemFor value =
  let (code, status, title, detail, canRetry) = details value
   in Problem ("urn:mondo:problem:" <> code) title status detail code canRetry Nothing
  where
    details = \case
      InvalidRequest -> ("invalid_request", 400, "Invalid request", "Check the request body, route parameters and headers.", False)
      Unauthenticated -> ("unauthenticated", 401, "Authentication required", "Present a valid bearer API token.", False)
      Forbidden -> ("forbidden", 403, "Forbidden", "This caller cannot perform the requested operation.", False)
      RouteNotFound -> ("route_not_found", 404, "Route unavailable", "No route matches the request.", False)
      InstrumentNotFound -> ("instrument_not_found", 404, "Instrument unavailable", "No instrument is available to this caller.", False)
      RequestKeyConflict -> ("request_key_conflict", 409, "Request key conflict", "The same key has already been used for different input.", False)
      InstrumentConflict -> ("instrument_conflict", 409, "Instrument conflict", "The operation conflicts with the instrument's current state.", False)
      DraftChanged -> ("draft_changed", 409, "Draft changed", "Review the current draft before publishing.", False)
      DraftRequired -> ("draft_required", 422, "Draft required", "Save a draft before publishing it.", False)
      RevisionConflict -> ("revision_conflict", 409, "Revision conflict", "Review the current revision before publishing.", False)
      InstrumentClosed -> ("instrument_closed", 409, "Instrument closed", "The instrument is closed.", False)
      InstrumentNotOpen -> ("instrument_not_open", 409, "Instrument unavailable", "The instrument must be open for this operation.", False)
      AudienceTooLarge -> ("audience_too_large", 413, "Audience too large", "Split the audience into requests within the configured limit.", False)
      InvitationNotFound -> ("invitation_not_found", 404, "Invitation unavailable", "No invitation is available to this caller.", False)
      InvitationEnded -> ("invitation_ended", 409, "Invitation ended", "The invitation is no longer outstanding.", False)
      LinkNotFound -> ("link_not_found", 404, "Link unavailable", "No invitation is available for this link.", False)
      LinkReplacementUnavailable -> ("link_replacement_unavailable", 409, "Link replacement unavailable", "This invitation does not allow replacement links.", False)
      ResponseNotFound -> ("response_not_found", 404, "Response unavailable", "No response is available to this caller.", False)
      ResultQuestionNotFound -> ("question_not_found", 404, "Question unavailable", "No open-answer result is available for this question in the selected revisions.", False)
      ResultRevisionNotFound -> ("revision_not_found", 404, "Revision unavailable", "No results are available for this revision.", False)
      RemovalNotFound -> ("removal_not_found", 404, "Removal unavailable", "No removal is available for this identifier.", False)
      ResponseEnded -> ("response_ended", 409, "Response ended", "This response is no longer in progress.", False)
      ResponseChanged -> ("response_changed", 409, "Response changed", "Read the current response before retrying the change.", False)
      RevisionAcknowledgementRequired -> ("revision_acknowledgement_required", 422, "Acknowledge the invitation revision", "Send the revision shown in the invitation preview.", False)
      ResponseRevisionMismatch -> ("response_revision_mismatch", 409, "Invitation revision mismatch", "Review the invitation preview and acknowledge its revision.", False)
      AnswerInvalid -> ("answer_invalid", 422, "Answer invalid", "Resolve the reported answer problems.", False)
      ResponseIncomplete -> ("response_incomplete", 422, "Response incomplete", "Answer every required question on the current path.", False)
      RunReferenceRequired -> ("run_reference_required", 422, "Run reference required", "Provide the agent's run reference.", False)
      PublishRequiresPerson -> ("publish_requires_person", 403, "Person required", "A person with authority must publish the draft.", False)
      PublicAccessRequiresPerson -> ("public_access_requires_person", 403, "Person required", "A person who owns the instrument must change its public access.", False)
      DiscardRequiresPerson -> ("discard_requires_person", 403, "Person required", "A person who owns the instrument must discard its responses.", False)
      ResponseNotDiscardable -> ("response_not_discardable", 409, "Response not discardable", "Only a visitor response can be discarded.", False)
      DiscardCountChanged -> ("discard_count_changed", 409, "Discard count changed", "Preview the window again and send its current count.", False)
      DiscardTooLarge -> ("discard_too_large", 422, "Discard too large", "Discard a shorter window.", False)
      PublicAccessInvalid -> ("public_access_invalid", 422, "Invalid public access", "Resolve the reported public access problems.", False)
      DefinitionInvalid -> ("definition_invalid", 422, "Invalid definition", "Resolve the reported definition problems.", False)
      QuestionDomainChanged -> ("question_domain_changed", 422, "Question domain changed", "Use a new question identifier for a changed answer domain.", False)
      NoPublishedRevision -> ("no_published_revision", 422, "Revision required", "Publish an instrument revision before opening.", False)
      RetentionPeriodRequired -> ("retention_period_required", 422, "Retention period required", "Set a positive retention period before opening.", False)
      SettingsFixed -> ("settings_fixed", 409, "Settings fixed", "The instrument settings were fixed at opening.", False)
      IdentityPolicyFixed -> ("identity_policy_fixed", 409, "Identity policy fixed", "The identity policy was fixed at opening.", False)
      DeadlineInvalid -> ("invalid_deadline", 422, "Invalid deadline", "A supplied deadline must be in the future.", False)
      IdentityPolicyNotSupported -> ("identity_policy_not_supported", 422, "Identity policy unavailable", "This deployment accepts attributed instruments.", False)
      BodyTooLarge -> ("request_too_large", 413, "Request too large", "The request exceeds the configured body limit.", False)
      MethodNotAllowed -> ("method_not_allowed", 405, "Method not allowed", "The route does not accept this HTTP method.", False)
      UnsupportedMediaType -> ("unsupported_media_type", 415, "Unsupported media type", "Send JSON for this operation.", False)
      NotAcceptable -> ("not_acceptable", 406, "Not acceptable", "The requested media type is unavailable.", False)
      FormNotFound -> ("form_not_found", 404, "Form unavailable", "No public form is available at this address.", False)
      FormChanged -> ("form_changed", 409, "Form changed", "Read the form again and answer its current revision.", True)
      OriginNotAllowed -> ("origin_not_allowed", 403, "Origin not allowed", "This form does not accept submissions from this page.", False)
      FormExpired -> ("form_expired", 409, "Form expired", "Read the form again and resubmit with its new token.", True)
      FormTokenRequired -> ("form_token_required", 400, "Form token required", "Read the form and send its token with the answers.", False)
      RateLimited -> ("rate_limited", 429, "Too many requests", "Wait the number of seconds in Retry-After before trying again.", True)
      ViewPending -> ("view_pending", 503, "Instrument view pending", "Retry the request using the same idempotency key.", True)
      DependencyUnavailable -> ("dependency_unavailable", 503, "Dependency unavailable", "The operation is temporarily unavailable.", True)
      InternalError -> ("internal_error", 500, "Internal error", "The operation could not be completed.", False)

type ProblemResponses (status :: Nat) (description :: Symbol) a =
  ProblemResponsesWith status description "Instrument unavailable" a

-- | The problem responses with the 404 described for what is missing.
type ProblemResponsesWith (status :: Nat) (description :: Symbol) (missing :: Symbol) a =
  '[ RespondAs JSON status description a,
     RespondAs ProblemJSON 400 "Invalid request" Problem,
     RespondAs ProblemJSON 403 "Forbidden" Problem,
     RespondAs ProblemJSON 404 missing Problem,
     RespondAs ProblemJSON 409 "Conflicting request" Problem,
     RespondAs ProblemJSON 422 "Unsupported domain value" Problem,
     RespondAs ProblemJSON 500 "Internal error" Problem,
     RespondAs ProblemJSON 503 "View or dependency unavailable" Problem
   ]

data Result a
  = Success !a
  | Invalid !Problem
  | Refused !Problem
  | Missing !Problem
  | Conflict !Problem
  | Unprocessable !Problem
  | Failed !Problem
  | Unavailable !Problem
  deriving stock (Eq, Functor, Show)

resultFor :: ProblemCode -> Result a
resultFor value = resultWithProblems value Nothing

resultWithProblems :: ProblemCode -> Maybe [ProblemItem] -> Result a
resultWithProblems value errors =
  let problem = (problemFor value) {errors}
   in case problem.status of
        400 -> Invalid problem
        403 -> Refused problem
        404 -> Missing problem
        409 -> Conflict problem
        422 -> Unprocessable problem
        503 -> Unavailable problem
        _ -> Failed problem

instance AsUnion (ProblemResponsesWith status description missing a) (Result a) where
  toUnion = \case
    Success value -> Z (I value)
    Invalid problem -> S (Z (I problem))
    Refused problem -> S (S (Z (I problem)))
    Missing problem -> S (S (S (Z (I problem))))
    Conflict problem -> S (S (S (S (Z (I problem)))))
    Unprocessable problem -> S (S (S (S (S (Z (I problem))))))
    Failed problem -> S (S (S (S (S (S (Z (I problem)))))))
    Unavailable problem -> S (S (S (S (S (S (S (Z (I problem))))))))
  fromUnion = \case
    Z (I value) -> Success value
    S (Z (I problem)) -> Invalid problem
    S (S (Z (I problem))) -> Refused problem
    S (S (S (Z (I problem)))) -> Missing problem
    S (S (S (S (Z (I problem))))) -> Conflict problem
    S (S (S (S (S (Z (I problem)))))) -> Unprocessable problem
    S (S (S (S (S (S (Z (I problem))))))) -> Failed problem
    S (S (S (S (S (S (S (Z (I problem)))))))) -> Unavailable problem
    S (S (S (S (S (S (S (S impossible))))))) -> case impossible of {}
