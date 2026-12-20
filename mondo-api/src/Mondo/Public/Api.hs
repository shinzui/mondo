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
    HTML,
    HtmlPage (..),
    FormPageResult (..),
    FormEncoded,
    FormFields (..),
    SubmitPageResult (..),
  )
where

import Control.Lens ((&), (.~), (?~))
import Data.Aeson (FromJSON (..), Options (..), ToJSON (..), Value, defaultOptions, genericToEncoding, genericToJSON)
import Data.ByteString (ByteString)
import Data.ByteString.Lazy qualified as Lazy
import Data.HashMap.Strict.InsOrd.Compat qualified as InsOrd
import Data.OpenApi (NamedSchema (..), OpenApiType (..), OpenApiTypeValue (..), Referenced (..), ToSchema (..), additionalProperties, description, properties, type_)
import Data.OpenApi qualified as OpenApi
import Data.Proxy (Proxy (..))
import Data.SOP (I (..), NS (..))
import Data.Text (Text)
import Data.Time (UTCTime)
import GHC.Generics (Generic)
import Mondo.Api.Problem (Problem, ProblemJSON, ProblemResponsesWith, Result)
import Mondo.Instrument.AuthoringApi (JsonObject)
import Mondo.Instrument.Locale (Locale (..))
import Network.HTTP.Media ((//), (/:))
import Numeric.Natural (Natural)
import Servant.API
import Servant.API.MultiVerb (AsUnion (..), MultiVerb, Respond, RespondAs, RespondEmpty, WithHeaders)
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
    preflight :: mode :- MultiVerb 'OPTIONS '[JSON] PreflightResponses PreflightResult,
    readPage :: mode :- "form" :> MultiVerb 'GET '[HTML] FormPageResponses FormPageResult,
    submitPage ::
      mode
        :- "form"
          :> ReqBody' '[Required, Lenient] '[FormEncoded] FormFields
          :> MultiVerb 'POST '[HTML] SubmitPageResponses SubmitPageResult
  }
  deriving stock (Generic)

-- | What a visitor's page needs to show the form, and nothing about the
-- instrument beyond it: no title, owner, deadline or count.
data PublicFormDocument = PublicFormDocument
  { instrumentId :: !Text,
    revision :: !Natural,
    consentText :: !Text,
    attribution :: !Text,
    locale :: !Text,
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
attributionStatement :: Locale -> Text
attributionStatement English =
  "Your answers are attributed to this submission and read by the owner of this form. They are not linked to an account."
attributionStatement Japanese =
  "回答はこの送信の記録に紐づけられ、フォームの所有者が閲覧します。アカウントには紐づけられません。"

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

-- HTML ----------------------------------------------------------------------------

-- | @text/html@. A page is rendered by the public process; the route types
-- hold only its bytes, so this package needs no HTML library.
data HTML

instance Accept HTML where
  contentType _ = "text" // "html" /: ("charset", "utf-8")

newtype HtmlPage = HtmlPage {bytes :: Lazy.ByteString}
  deriving stock (Eq, Show)

instance MimeRender HTML HtmlPage where
  mimeRender _ page = page.bytes

instance MimeUnrender HTML HtmlPage where
  mimeUnrender _ = Right . HtmlPage

instance ToSchema HtmlPage where
  declareNamedSchema _ =
    pure . NamedSchema (Just "HtmlPage") $
      mempty
        & type_ ?~ OpenApiTypeSingle OpenApiString
        & description ?~ "An HTML document. Every page names the same title and no instrument's."

type FormPageResponses =
  '[ Respond 200 "The form, with the consent text, the attribution and the retention period before the first question" HtmlPage,
     Respond 404 "The fixed page for a form that is not available" HtmlPage,
     Respond 503 "The fixed page for a dependency that is unavailable" HtmlPage
   ]

data FormPageResult
  = FormPageShown !HtmlPage
  | FormPageMissing !HtmlPage
  | FormPageUnavailable !HtmlPage
  deriving stock (Eq, Show)

instance AsUnion FormPageResponses FormPageResult where
  toUnion = \case
    FormPageShown page -> Z (I page)
    FormPageMissing page -> S (Z (I page))
    FormPageUnavailable page -> S (S (Z (I page)))
  fromUnion = \case
    Z (I page) -> FormPageShown page
    S (Z (I page)) -> FormPageMissing page
    S (S (Z (I page))) -> FormPageUnavailable page
    S (S (S impossible)) -> case impossible of {}

-- | @application/x-www-form-urlencoded@, as a browser sends an HTML form.
data FormEncoded

instance Accept FormEncoded where
  contentType _ = "application" // "x-www-form-urlencoded"

-- | The body of a form post, kept as received: the handler counts and
-- decodes its fields after the limits and before any lookup.
newtype FormFields = FormFields {encoded :: ByteString}
  deriving stock (Eq, Show)

instance MimeUnrender FormEncoded FormFields where
  mimeUnrender _ = Right . FormFields . Lazy.toStrict

instance MimeRender FormEncoded FormFields where
  mimeRender _ fields = Lazy.fromStrict fields.encoded

instance ToSchema FormFields where
  declareNamedSchema _ =
    pure . NamedSchema (Just "FormFields") $
      mempty
        & type_ ?~ OpenApiTypeSingle OpenApiObject
        & description
          ?~ "The fields of an HTML form. mondo_revision is required: the revision whose consent text the page shows. mondo_token is the served form's token; a static page with plain posts allowed omits it and may send mondo_key, a retry key of 16 or more characters. mondo_work is the proof-of-work counter and website the decoy field, left empty. Every other field is named by a question's identifier: yes or no, an option key (repeated for multiple choice), an integer, a decimal number, a YYYY-MM-DD date, or text. Any other field name is refused."
        & properties
          .~ InsOrd.fromList
            [ (name, Inline (mempty & type_ ?~ OpenApiTypeSingle OpenApiString))
            | name <- ["mondo_revision", "mondo_token", "mondo_key", "mondo_work", "website"]
            ]
        & OpenApi.required .~ ["mondo_revision"]
        & additionalProperties ?~ OpenApi.AdditionalPropertiesSchema (Inline (mempty & type_ ?~ OpenApiTypeSingle OpenApiString))

type SubmitPageResponses =
  '[ Respond 200 "The confirmation, the same for an accepted and a discarded submission" HtmlPage,
     WithHeaders '[Header "Location" Text] Text (RespondEmpty 303 "Received; continue at the owner's success page"),
     Respond 400 "The fixed page for a missing revision, a missing token, a repeated reserved field or an unreadable body" HtmlPage,
     Respond 403 "The fixed page for an origin the form does not allow" HtmlPage,
     Respond 404 "The fixed page for a form that is not available" HtmlPage,
     Respond 409 "The served form again with a new token, after a token past its age or a changed revision; a conflict with an earlier submission under the same key; or a static page whose revision is out of date" HtmlPage,
     Respond 422 "The served form again with a message beside each failing question, or for a static page a list of the failing questions" HtmlPage,
     Respond 503 "The fixed page for a dependency that is unavailable" HtmlPage
   ]

data SubmitPageResult
  = SubmitPageShown !HtmlPage
  | SubmitPageRedirect !Text
  | SubmitPageInvalid !HtmlPage
  | SubmitPageRefused !HtmlPage
  | SubmitPageMissing !HtmlPage
  | SubmitPageConflict !HtmlPage
  | SubmitPageUnprocessable !HtmlPage
  | SubmitPageUnavailable !HtmlPage
  deriving stock (Eq, Show)

instance AsUnion SubmitPageResponses SubmitPageResult where
  toUnion = \case
    SubmitPageShown page -> Z (I page)
    SubmitPageRedirect target -> S (Z (I target))
    SubmitPageInvalid page -> S (S (Z (I page)))
    SubmitPageRefused page -> S (S (S (Z (I page))))
    SubmitPageMissing page -> S (S (S (S (Z (I page)))))
    SubmitPageConflict page -> S (S (S (S (S (Z (I page))))))
    SubmitPageUnprocessable page -> S (S (S (S (S (S (Z (I page)))))))
    SubmitPageUnavailable page -> S (S (S (S (S (S (S (Z (I page))))))))
  fromUnion = \case
    Z (I page) -> SubmitPageShown page
    S (Z (I target)) -> SubmitPageRedirect target
    S (S (Z (I page))) -> SubmitPageInvalid page
    S (S (S (Z (I page)))) -> SubmitPageRefused page
    S (S (S (S (Z (I page))))) -> SubmitPageMissing page
    S (S (S (S (S (Z (I page)))))) -> SubmitPageConflict page
    S (S (S (S (S (S (Z (I page))))))) -> SubmitPageUnprocessable page
    S (S (S (S (S (S (S (Z (I page)))))))) -> SubmitPageUnavailable page
    S (S (S (S (S (S (S (S impossible))))))) -> case impossible of {}
