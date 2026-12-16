{-# LANGUAGE EmptyCase #-}

module Mondo.Api.Problem
  ( Problem (..),
    ProblemJSON,
    ProblemCode (..),
    problemFor,
    ProblemResponses,
    Result (..),
    resultFor,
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
    retryable :: !Bool
  }
  deriving stock (Eq, Generic, Show)

problemField :: String -> String
problemField "typeUri" = "type"
problemField field = field

instance ToJSON Problem where
  toJSON = genericToJSON defaultOptions {Aeson.fieldLabelModifier = problemField}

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
  | IdentityPolicyNotSupported
  | BodyTooLarge
  | MethodNotAllowed
  | UnsupportedMediaType
  | NotAcceptable
  | ViewPending
  | DependencyUnavailable
  | InternalError
  deriving stock (Eq, Show)

problemFor :: ProblemCode -> Problem
problemFor value =
  let (code, status, title, detail, canRetry) = details value
   in Problem ("urn:mondo:problem:" <> code) title status detail code canRetry
  where
    details = \case
      InvalidRequest -> ("invalid_request", 400, "Invalid request", "Check the request body, route parameters and headers.", False)
      Unauthenticated -> ("unauthenticated", 401, "Authentication required", "Present a valid bearer API token.", False)
      Forbidden -> ("forbidden", 403, "Forbidden", "This caller cannot perform the requested operation.", False)
      RouteNotFound -> ("route_not_found", 404, "Route unavailable", "No route matches the request.", False)
      InstrumentNotFound -> ("instrument_not_found", 404, "Instrument unavailable", "No instrument is available to this caller.", False)
      RequestKeyConflict -> ("request_key_conflict", 409, "Request key conflict", "The same key has already been used for different input.", False)
      InstrumentConflict -> ("instrument_conflict", 409, "Instrument conflict", "The operation conflicts with the instrument's current state.", False)
      IdentityPolicyNotSupported -> ("identity_policy_not_supported", 422, "Identity policy unavailable", "This deployment accepts attributed instruments.", False)
      BodyTooLarge -> ("request_too_large", 413, "Request too large", "The request exceeds the configured body limit.", False)
      MethodNotAllowed -> ("method_not_allowed", 405, "Method not allowed", "The route does not accept this HTTP method.", False)
      UnsupportedMediaType -> ("unsupported_media_type", 415, "Unsupported media type", "Send JSON for this operation.", False)
      NotAcceptable -> ("not_acceptable", 406, "Not acceptable", "The requested media type is unavailable.", False)
      ViewPending -> ("view_pending", 503, "Instrument view pending", "Retry the request using the same idempotency key.", True)
      DependencyUnavailable -> ("dependency_unavailable", 503, "Dependency unavailable", "The operation is temporarily unavailable.", True)
      InternalError -> ("internal_error", 500, "Internal error", "The operation could not be completed.", False)

type ProblemResponses (status :: Nat) (description :: Symbol) a =
  '[ RespondAs JSON status description a,
     RespondAs ProblemJSON 400 "Invalid request" Problem,
     RespondAs ProblemJSON 403 "Forbidden" Problem,
     RespondAs ProblemJSON 404 "Instrument unavailable" Problem,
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
resultFor value =
  let problem = problemFor value
   in case problem.status of
        400 -> Invalid problem
        403 -> Refused problem
        404 -> Missing problem
        409 -> Conflict problem
        422 -> Unprocessable problem
        503 -> Unavailable problem
        _ -> Failed problem

instance AsUnion (ProblemResponses status description a) (Result a) where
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
