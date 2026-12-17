-- | The handlers of the public process. A submission is refused in a fixed
-- order, which is part of the contract: the body limit (middleware), the
-- entry count, the form, the origin, the structure and key, then the
-- command. Nothing reads a cookie or an authorization header.
module Mondo.Public.Handler (PublicRuntime (..), publicServer) where

import Control.Monad.IO.Class (liftIO)
import Data.Aeson (FromJSON (..), Value (..), fromJSON, toJSON, withObject, (.:))
import Data.Aeson qualified as Aeson
import Data.Aeson.KeyMap qualified as KeyMap
import Data.List (nubBy)
import Data.List.NonEmpty qualified as NonEmpty
import Data.Text (Text)
import Data.Time (NominalDiffTime)
import Data.Vault.Lazy (Vault)
import Data.Vector qualified as Vector
import Mondo.Api.Problem (ProblemCode (..), ProblemItem (..), Result (..), problemFor, resultFor, resultWithProblems)
import Mondo.App.Config (AppConfig)
import Mondo.Instrument.AuthoringApi (JsonObject (..))
import Mondo.Instrument.Definition (Definition (..), QuestionId, questionIdText, validatedDefinition)
import Mondo.Instrument.Identity (InstrumentId, instrumentIdText, parseInstrumentId)
import Mondo.Instrument.PublicAccess (PublicAccess (..), parseOrigin)
import Mondo.Public.Api
import Mondo.Public.Config (PublicSettings (..))
import Mondo.Public.Headers (CorsGrant (..), GrantKey, grantOrigin)
import Mondo.Receipt (ReceiptKeyring, VisitorKey (..), VisitorKeySource (..), parseVisitorKey)
import Mondo.Response.Answer (AnswerProblem (..))
import Mondo.Response.Identity (CollectionMode (..))
import Mondo.Response.Path (AnswerEdit (..), AnswerPatch (..), PatchEntry (..))
import Mondo.Response.Visitor
import Numeric.Natural (Natural)
import Servant.Health (ProbeCheck, healthServer)
import Servant.Server (Handler)
import Servant.Server.Generic (AsServerT)

data PublicRuntime = PublicRuntime
  { config :: !AppConfig,
    settings :: !PublicSettings,
    keys :: !ReceiptKeyring,
    window :: !NominalDiffTime,
    grants :: !GrantKey
  }

publicServer :: ProbeCheck -> ProbeCheck -> PublicRuntime -> PublicApi (AsServerT Handler)
publicServer liveCheck readyCheck runtime =
  PublicApi
    { health = healthServer liveCheck readyCheck,
      form = formHandlers runtime
    }

formHandlers :: PublicRuntime -> Text -> Vault -> Maybe (Either Text Text) -> PublicFormApi (AsServerT Handler)
formHandlers runtime rawInstrument cells origin =
  PublicFormApi
    { readForm = liftIO readFormDocument,
      submitForm = \key body -> liftIO (submit key body),
      preflight = liftIO answerPreflight
    }
  where
    readFormDocument =
      withForm resultFor $ \instrument current -> do
        allow current False
        pure (Success (formDocument instrument current))

    submit key body = case body of
      Left _ -> pure (resultFor InvalidRequest)
      Right (SubmissionBody value)
        | entryCount value > runtime.settings.fields -> pure (resultFor InvalidRequest)
        | otherwise ->
            withForm resultFor $ \instrument current ->
              case originCheck current.access of
                OriginRefused -> pure (resultFor OriginNotAllowed)
                _ -> do
                  allow current False
                  case (submission value, key >>= either (const Nothing) visitorKey) of
                    (Just (revision, answers), Just visitor) -> accept instrument current revision answers visitor
                    _ -> pure (resultFor InvalidRequest)

    accept instrument current revision answers visitor = do
      outcome <-
        submitVisitorResponse runtime.config runtime.keys runtime.window $
          VisitorSubmission
            { instrument,
              revision,
              answers,
              key = visitor,
              collectionMode = ViaForm,
              access = current.access
            }
      pure $ case outcome of
        Right _ -> Success received
        Left VisitorFormUnavailable -> resultFor FormNotFound
        Left VisitorFormChanged -> resultFor FormChanged
        Left (VisitorAnswersInvalid problems) ->
          resultWithProblems AnswerInvalid (Just (answerItems (NonEmpty.toList problems)))
        Left VisitorKeyConflict -> resultFor RequestKeyConflict
        Left VisitorDependencyUnavailable -> resultFor DependencyUnavailable

    answerPreflight =
      withForm refusal $ \_ current -> do
        allow current True
        pure PreflightAnswered
      where
        refusal code = case code of
          FormNotFound -> PreflightMissing (problemFor FormNotFound)
          _ -> PreflightUnavailable (problemFor DependencyUnavailable)

    -- A malformed identifier and an unavailable form are the same refusal.
    withForm :: (ProblemCode -> a) -> (InstrumentId -> PublicForm -> IO a) -> IO a
    withForm refuse found = case parseInstrumentId rawInstrument of
      Left _ -> pure (refuse FormNotFound)
      Right instrument -> do
        current <- readPublicForm runtime.config instrument
        case current of
          Left FormUnavailable -> pure (refuse FormNotFound)
          Left FormDependencyUnavailable -> pure (refuse DependencyUnavailable)
          Right value -> found instrument value

    allow current preflight = case originCheck current.access of
      OriginAllowed raw -> grantOrigin runtime.grants cells (CorsGrant raw preflight)
      _ -> pure ()

    originCheck access = case origin of
      Nothing -> NoOrigin
      Just (Left _) -> OriginRefused
      Just (Right raw) -> case parseOrigin raw of
        Just parsed | parsed `elem` access.allowedOrigins -> OriginAllowed raw
        _ -> OriginRefused

data OriginCheck = NoOrigin | OriginAllowed !Text | OriginRefused

formDocument :: InstrumentId -> PublicForm -> PublicFormDocument
formDocument instrument current =
  PublicFormDocument
    { instrumentId = instrumentIdText instrument,
      revision = current.revision,
      consentText = definition.consentText,
      attribution = attributionStatement,
      retentionDays = current.retentionDays,
      questions = map (JsonObject . toJSON) definition.questions
    }
  where
    definition = validatedDefinition current.definition

-- | Entries counted on the loosely decoded body, before any lookup. A body
-- without an answer list counts none and is refused later as malformed.
entryCount :: Value -> Int
entryCount = \case
  Object fields | Just (Array entries) <- KeyMap.lookup "answers" fields -> Vector.length entries
  _ -> 0

-- | The checked structure: a revision and answers, each entered. The blank
-- and clear edits of the invited flow are refused here.
submission :: Value -> Maybe (Natural, AnswerPatch)
submission value = case fromJSON value of
  Aeson.Success (Envelope revision entries)
    | all entered entries -> Just (revision, AnswerPatch entries)
  _ -> Nothing
  where
    entered (PatchEntry _ edit) = case edit of
      Enter _ -> True
      _ -> False

data Envelope = Envelope !Natural ![PatchEntry]

instance FromJSON Envelope where
  parseJSON = withObject "PublicSubmission" $ \fields ->
    Envelope <$> fields .: "revision" <*> fields .: "answers"

visitorKey :: Text -> Maybe VisitorKey
visitorKey raw = VisitorKey ExplicitKey raw <$ parseVisitorKey raw

-- | One item per question, naming the question and the problem but never
-- the answer.
answerItems :: [AnswerProblem] -> [ProblemItem]
answerItems problems =
  [ ProblemItem (Just (questionIdText problem.questionId)) problem.code
  | problem <- nubBy sameQuestion problems
  ]
  where
    sameQuestion :: AnswerProblem -> AnswerProblem -> Bool
    sameQuestion left right = (left.questionId :: QuestionId) == right.questionId
