-- | The handlers of the public process. A submission is refused in a fixed
-- order, which is part of the contract: the rate and body limits
-- (middleware), the entry count, the form, the origin, the envelope, the
-- automation check, the answers' structure, then the command. Nothing reads a
-- cookie or an authorization header.
module Mondo.Public.Handler (PublicRuntime (..), publicServer) where

import Control.Monad.IO.Class (liftIO)
import Data.Aeson (FromJSON (..), Value (..), fromJSON, toJSON, withObject, (.:), (.:?))
import Data.Aeson qualified as Aeson
import Data.Aeson.KeyMap qualified as KeyMap
import Data.ByteString.Char8 qualified as Char8
import Data.List (nubBy)
import Data.List.NonEmpty qualified as NonEmpty
import Data.Text (Text)
import Data.Time (NominalDiffTime, UTCTime, addUTCTime, getCurrentTime)
import Data.Vault.Lazy (Vault)
import Data.Vector qualified as Vector
import Mondo.Api.Problem (Problem (..), ProblemCode (..), ProblemItem (..), Result (..), problemFor, resultFor, resultWithProblems)
import Mondo.App.Config (AppConfig)
import Mondo.Http.Problem (problemError)
import Mondo.Instrument.AuthoringApi (JsonObject (..))
import Mondo.Instrument.Definition (Definition (..), QuestionId, questionIdText, validatedDefinition)
import Mondo.Instrument.Identity (InstrumentId, instrumentIdText, parseInstrumentId)
import Mondo.Instrument.PublicAccess (PublicAccess (..), parseOrigin)
import Mondo.Public.Api
import Mondo.Public.Automation (AutomationSettings (..), DropReason (..), Encoding (..), Presented (..), Verdict (..), checkSubmission, decoyFieldName, workAlgorithm)
import Mondo.Public.Config (PublicSettings (..))
import Mondo.Public.Counters (Outcome, OutcomeKey, reportOutcome)
import Mondo.Public.Counters qualified as Outcome
import Mondo.Public.FormToken (issueToken)
import Mondo.Public.Headers (CorsGrant (..), GrantKey, grantOrigin)
import Mondo.Receipt (ReceiptKeyring)
import Mondo.Response.Answer (AnswerProblem (..))
import Mondo.Response.Identity (CollectionMode (..))
import Mondo.Response.Path (AnswerEdit (..), AnswerPatch (..), PatchEntry (..))
import Mondo.Response.Visitor
import Network.HTTP.Types (hRetryAfter)
import Numeric.Natural (Natural)
import Servant (throwError)
import Servant.Health (ProbeCheck, healthServer)
import Servant.Server (Handler, ServerError (..))
import Servant.Server.Generic (AsServerT)

data PublicRuntime = PublicRuntime
  { config :: !AppConfig,
    settings :: !PublicSettings,
    keys :: !ReceiptKeyring,
    window :: !NominalDiffTime,
    grants :: !GrantKey,
    outcomes :: !OutcomeKey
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
      submitForm = \key body -> liftIO (submit key body) >>= either throwError pure,
      preflight = liftIO answerPreflight
    }
  where
    automation = runtime.settings.automation

    readFormDocument =
      withForm resultFor $ \instrument current -> do
        allow current False
        now <- getCurrentTime
        token <- issueToken automation.keys instrument current.revision now
        pure (Success (formDocument automation now token instrument current))

    -- A full daily cap is the only refusal with its own header, so it is
    -- thrown as a complete response.
    submit :: Maybe (Either Text Text) -> Either String SubmissionBody -> IO (Either ServerError (Result Received))
    submit key body = case body of
      Left _ -> answer (resultFor InvalidRequest)
      Right (SubmissionBody value)
        | entryCount value > runtime.settings.fields -> answer (resultFor InvalidRequest)
        | otherwise ->
            withForm (Right . resultFor) $ \instrument current ->
              case originCheck current.access of
                OriginRefused -> answer (resultFor OriginNotAllowed)
                _ -> do
                  allow current False
                  case fromJSON value of
                    Aeson.Error _ -> answer (resultFor InvalidRequest)
                    Aeson.Success (AutomationInputs revision token decoy work) -> do
                      now <- getCurrentTime
                      let presented =
                            Presented
                              { encoding = JsonBody,
                                revision,
                                token,
                                decoy,
                                work,
                                origin = origin >>= either (const Nothing) Just,
                                explicitKey = either (const "") id <$> key
                              }
                      case checkSubmission automation now current presented of
                        Refuse code -> answer (resultFor code)
                        -- A discarded submission is answered like an acceptance.
                        Drop reason -> do
                          report $ case reason of
                            DropTooFast -> Outcome.DroppedTooFast
                            DropDecoy -> Outcome.DroppedDecoy
                            DropWork -> Outcome.DroppedWork
                          pure (Right (Success received))
                        -- Only an HTML post may derive its key from its answers.
                        DeriveAfterValidation -> answer (resultFor InvalidRequest)
                        Pass visitor -> case submission value of
                          Just (_, answers) -> accept instrument current revision answers visitor
                          Nothing -> answer (resultFor InvalidRequest)

    -- A refusal's outcome follows from its problem.
    answer result = do
      case result of
        Success _ -> pure ()
        _ -> report (outcomeOf result)
      pure (Right result)

    report :: Outcome -> IO ()
    report = reportOutcome runtime.outcomes cells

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
      case outcome of
        Right accepted -> do
          report (if accepted.replayed then Outcome.Replayed else Outcome.Accepted)
          pure (Right (Success received))
        Left VisitorFormUnavailable -> answer (resultFor FormNotFound)
        Left VisitorFormChanged -> answer (resultFor FormChanged)
        Left (VisitorAnswersInvalid problems) ->
          answer (resultWithProblems AnswerInvalid (Just (answerItems (NonEmpty.toList problems))))
        Left VisitorKeyConflict -> answer (resultFor RequestKeyConflict)
        Left (VisitorCapReached seconds) -> do
          report Outcome.RefusedCap
          pure (Left (capReached seconds))
        Left VisitorDependencyUnavailable -> answer (resultFor DependencyUnavailable)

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

formDocument :: AutomationSettings -> UTCTime -> Text -> InstrumentId -> PublicForm -> PublicFormDocument
formDocument automation now token instrument current =
  PublicFormDocument
    { instrumentId = instrumentIdText instrument,
      revision = current.revision,
      consentText = definition.consentText,
      attribution = attributionStatement,
      retentionDays = current.retentionDays,
      questions = map (JsonObject . toJSON) definition.questions,
      token,
      minimumFillSeconds = fromIntegral automation.minimumSeconds,
      expiresAt = addUTCTime (fromIntegral automation.maximumSeconds) now,
      decoyField = decoyFieldName,
      work =
        if current.access.proofOfWork
          then Just (PublicWork workAlgorithm (fromIntegral automation.workBits))
          else Nothing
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

-- | What the automation check reads of a body, before the answers: the
-- revision, the token, the decoy field (filled when it holds anything but an
-- empty string or null) and the proof-of-work counter.
data AutomationInputs = AutomationInputs !Natural !(Maybe Text) !(Maybe Text) !(Maybe Text)

instance FromJSON AutomationInputs where
  parseJSON = withObject "PublicSubmission" $ \fields -> do
    decoy <- fields .:? "website"
    AutomationInputs
      <$> fields .: "revision"
      <*> fields .:? "token"
      <*> pure (decoyText =<< decoy)
      <*> fields .:? "work"
    where
      decoyText = \case
        Null -> Nothing
        String text -> Just text
        _ -> Just "filled"

-- | The outcome counted for a refused submission.
outcomeOf :: Result a -> Outcome
outcomeOf result = case problemOf result of
  Just problem -> case problem.code of
    "origin_not_allowed" -> Outcome.RefusedOrigin
    "form_token_required" -> Outcome.RefusedToken
    "form_expired" -> Outcome.RefusedToken
    "form_changed" -> Outcome.RefusedToken
    "request_key_conflict" -> Outcome.RefusedToken
    "answer_invalid" -> Outcome.InvalidAnswers
    "form_not_found" -> Outcome.Unavailable
    "dependency_unavailable" -> Outcome.Unavailable
    _ -> Outcome.InvalidRequest
  Nothing -> Outcome.InvalidRequest
  where
    problemOf = \case
      Success _ -> Nothing
      Invalid problem -> Just problem
      Refused problem -> Just problem
      Missing problem -> Just problem
      Conflict problem -> Just problem
      Unprocessable problem -> Just problem
      Unavailable problem -> Just problem
      Failed problem -> Just problem

-- | The day's cap is full: the limiter's refusal, with the seconds until
-- the next UTC midnight.
capReached :: Int -> ServerError
capReached seconds =
  (problemError RateLimited) {errHeaders = (hRetryAfter, Char8.pack (show seconds)) : (problemError RateLimited).errHeaders}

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
