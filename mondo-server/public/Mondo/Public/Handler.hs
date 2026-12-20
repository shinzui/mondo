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
import Data.ByteString (ByteString)
import Data.ByteString.Char8 qualified as Char8
import Data.Char (isDigit)
import Data.List (nubBy)
import Data.List.NonEmpty qualified as NonEmpty
import Data.Map.Strict (Map)
import Data.Map.Strict qualified as Map
import Data.Maybe (fromMaybe, isJust, isNothing)
import Data.Set qualified as Set
import Data.Text (Text)
import Data.Text qualified as Text
import Data.Time (NominalDiffTime, UTCTime, addUTCTime, getCurrentTime)
import Data.Vault.Lazy (Vault)
import Data.Vector qualified as Vector
import Mondo.Api.Problem (Problem (..), ProblemCode (..), ProblemItem (..), Result (..), problemFor, resultFor, resultWithProblems)
import Mondo.App.Config (AppConfig (..))
import Mondo.App.Settings (Settings (..))
import Mondo.Http.Problem (problemError)
import Mondo.Instrument.AuthoringApi (JsonObject (..))
import Mondo.Instrument.Definition (Definition (..), Question (..), QuestionId, definitionSections, questionIdText, validatedDefinition)
import Mondo.Instrument.Identity (InstrumentId, instrumentIdText, parseInstrumentId)
import Mondo.Instrument.Locale (Locale, localeTag)
import Mondo.Instrument.PublicAccess (PublicAccess (..), originText, parseOrigin, successUrlOrigin)
import Mondo.Public.Api
import Mondo.Public.Automation (AutomationSettings (..), DropReason (..), Encoding (..), Presented (..), Verdict (..), checkSubmission, decoyFieldName, workAlgorithm)
import Mondo.Public.Config (PublicSettings (..))
import Mondo.Public.Counters (Outcome, OutcomeKey, reportFound, reportOutcome)
import Mondo.Public.Counters qualified as Outcome
import Mondo.Public.DropMemory (DropMemory, Latency (..), Recalled (..), answerFingerprint, recall, recordLatency, remember, waitLike)
import Mondo.Public.FormBody (Decoded (..), Envelope (..), FieldResult (..), conversionProblems, decodeFormBody, decodedPatch, parseFormPairs, splitEnvelope)
import Mondo.Public.FormToken (issueToken)
import Mondo.Public.Headers (CorsGrant (..), GrantKey, PagePolicy (..), grantOrigin, grantPage)
import Mondo.Public.Html (FormPage (..), QuestionView (..), SectionView (..), contentSecurityPolicy, formPage, messagePolicy, problemsPage, renderPage)
import Mondo.Public.Pages (confirmationPage, conflictPage, fixedPage, stalePage, tokenRequiredPage, unknownFieldPage)
import Mondo.Public.RateLimit (monotonicSeconds)
import Mondo.Public.Wording (Wording (..), problemSentence, wordingFor)
import Mondo.Receipt (ReceiptKeyring, VisitorKey (..), VisitorKeySource (..))
import Mondo.Response.Answer (AnswerProblem (..))
import Mondo.Response.Identity (CollectionMode (..))
import Mondo.Response.Path (AnswerEdit (..), AnswerPatch (..), PatchEntry (..), Path (..), PathStep (..), computePath, normalizeSubmission)
import Mondo.Response.Visitor
import Network.HTTP.Types (hContentType, hRetryAfter)
import Numeric.Natural (Natural)
import Servant (throwError)
import Servant.Health (ProbeCheck, healthServer)
import Servant.Server (Handler, ServerError (..))
import Servant.Server.Generic (AsServerT)
import Text.Blaze.Html5 (Html)

data PublicRuntime = PublicRuntime
  { config :: !AppConfig,
    settings :: !PublicSettings,
    keys :: !ReceiptKeyring,
    window :: !NominalDiffTime,
    grants :: !GrantKey,
    outcomes :: !OutcomeKey,
    drops :: !DropMemory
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
      preflight = liftIO answerPreflight,
      readPage = liftIO readFormPage,
      submitPage = \body -> liftIO (submitFormPage body) >>= either throwError pure
    }
  where
    automation = runtime.settings.automation

    readFormDocument =
      withForm (pure . resultFor) $ \instrument current -> do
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
            withForm (pure . Right . resultFor) $ \instrument current ->
              case originCheck current.access of
                OriginRefused -> answer (resultFor OriginNotAllowed)
                _ -> do
                  allow current False
                  case fromJSON value of
                    Aeson.Error _ -> answer (resultFor InvalidRequest)
                    Aeson.Success (AutomationInputs revision token decoy work) -> do
                      started <- monotonicSeconds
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
                      let normalized answers continue = case normalizeSubmission runtime.config.settings.limits current.definition answers of
                            Left problems -> answer (resultWithProblems AnswerInvalid (Just (answerItems (NonEmpty.toList problems))))
                            Right (kept, _) -> continue (answerFingerprint (visitorFingerprintValues revision kept))
                          -- A key a drop was answered under is answered
                          -- from memory, as its receipt would be.
                          recalled visitor fingerprint unknown =
                            recall runtime.drops visitor fingerprint >>= \case
                              Nothing -> unknown
                              Just (SameAnswers reason) -> do
                                waitLike runtime.drops Replay started
                                report (droppedOutcome reason)
                                pure (Right (Success received))
                              Just OtherAnswers -> do
                                waitLike runtime.drops Replay started
                                answer (resultFor RequestKeyConflict)
                          -- A discarded submission is answered like an
                          -- acceptance, after as long as one takes.
                          discarded reason = do
                            waitLike runtime.drops FirstAcceptance started
                            report (droppedOutcome reason)
                            pure (Right (Success received))
                      case checkSubmission automation now current presented of
                        Refuse code -> answer (resultFor code)
                        -- Only an HTML post may derive its key from its answers.
                        DeriveAfterValidation -> answer (resultFor InvalidRequest)
                        Drop reason dropKey -> case submission value of
                          Nothing -> answer (resultFor InvalidRequest)
                          Just (_, answers) -> normalized answers $ \fingerprint -> case dropKey of
                            Nothing -> discarded reason
                            Just visitor -> recalled visitor fingerprint $ do
                              remember runtime.drops visitor fingerprint reason (lifetimeOf visitor)
                              discarded reason
                        Pass visitor -> case submission value of
                          Just (_, answers) -> normalized answers $ \fingerprint ->
                            recalled visitor fingerprint (accept started instrument current revision answers visitor)
                          Nothing -> answer (resultFor InvalidRequest)

    -- A refusal's outcome follows from its problem.
    answer result = do
      case result of
        Success _ -> pure ()
        _ -> report (outcomeOf result)
      pure (Right result)

    report :: Outcome -> IO ()
    report = reportOutcome runtime.outcomes cells

    accept started instrument current revision answers visitor = do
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
          took started accepted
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

    -- A form post. Before any lookup: a readable body, the field count and
    -- no repeated reserved field. Then the form, the origin, the revision,
    -- the automation check, the answers and the command, as for JSON.
    submitFormPage :: Either String FormFields -> IO (Either ServerError SubmitPageResult)
    submitFormPage body = case parseFormPairs . (.encoded) =<< either (const Nothing) Just body of
      Nothing -> refusedEarly
      Just pairs
        | length pairs > runtime.settings.fields -> refusedEarly
        | otherwise -> case splitEnvelope pairs of
            Nothing -> refusedEarly
            Just envelope -> withForm postRefused (posted envelope)
      where
        refusedEarly = Right <$> fixedAnswer Outcome.InvalidRequest SubmitPageInvalid 400
        postRefused = \case
          FormNotFound -> Right <$> fixedAnswer Outcome.Unavailable SubmitPageMissing 404
          _ -> Right <$> fixedAnswer Outcome.Unavailable SubmitPageUnavailable 503

    posted :: Envelope -> InstrumentId -> PublicForm -> IO (Either ServerError SubmitPageResult)
    posted envelope instrument current = case pageOrigin of
      Nothing -> Right <$> fixedAnswer Outcome.RefusedOrigin SubmitPageRefused 403
      Just raw -> case readNatural =<< envelope.revision of
        Nothing -> Right <$> fixedAnswer Outcome.InvalidRequest SubmitPageInvalid 400
        Just revision -> do
          started <- monotonicSeconds
          now <- getCurrentTime
          let presented =
                Presented
                  { encoding = FormBody,
                    revision,
                    token = envelope.token,
                    decoy = envelope.decoy,
                    work = envelope.work,
                    origin = Just raw,
                    explicitKey = envelope.key
                  }
          case checkSubmission automation now current presented of
            Refuse FormTokenRequired -> Right <$> pageAnswer Outcome.RefusedToken messagePolicy (SubmitPageInvalid (HtmlPage (tokenRequiredPage current.access.locale)))
            Refuse FormExpired -> Right <$> servedAgain instrument current (Just (wordingFor current.access.locale).expiredNotice) (decoded current).entered
            Refuse FormChanged -> Right <$> servedAgain instrument current (Just (wordingFor current.access.locale).changedNotice) Map.empty
            Refuse _ -> Right <$> fixedAnswer Outcome.InvalidRequest SubmitPageInvalid 400
            -- A discarded submission takes the same path as an accepted
            -- one up to the command, and is answered like it.
            Drop reason (Just key) -> answered (Just key) $ \visitor fingerprint ->
              recalled started visitor fingerprint $ do
                remember runtime.drops visitor fingerprint reason (lifetimeOf visitor)
                discarded started reason
            Drop reason Nothing -> answered Nothing (\_ _ -> discarded started reason)
            Pass key -> answered (Just key) $ \visitor fingerprint ->
              recalled started visitor fingerprint (submitted started revision visitor)
            DeriveAfterValidation -> answered Nothing (\visitor _ -> submitted started revision visitor)
          where
            from = maybe StaticPage (const ServedForm) envelope.token
            answered key onValid
              -- A static copy must show the current revision's consent.
              | from == StaticPage && revision /= current.revision = Right <$> pageAnswer Outcome.RefusedToken messagePolicy (SubmitPageConflict (HtmlPage (stalePage current.access.locale)))
              | otherwise = validated revision (fromMaybe (VisitorKey DerivedKey "") key) onValid
            recalled started visitor fingerprint unknown =
              recall runtime.drops visitor fingerprint >>= \case
                Nothing -> unknown
                Just (SameAnswers reason) -> do
                  waitLike runtime.drops Replay started
                  report (droppedOutcome reason)
                  Right <$> succeeded current
                Just OtherAnswers -> do
                  waitLike runtime.drops Replay started
                  Right <$> pageAnswer Outcome.RefusedToken messagePolicy (SubmitPageConflict (HtmlPage (conflictPage current.access.locale)))
            discarded started reason = do
              waitLike runtime.drops FirstAcceptance started
              report (droppedOutcome reason)
              Right <$> succeeded current
      where
        -- Only the process's own origin, for its served form, and the
        -- origins the owner allows may post.
        pageOrigin = case origin of
          Just (Right raw)
            | Just parsed <- parseOrigin raw,
              parsed == runtime.settings.baseOrigin || parsed `elem` current.access.allowedOrigins ->
                Just (originText parsed)
          _ -> Nothing

        definition = validatedDefinition current.definition
        decoded form = decodeFormBody (validatedDefinition form.definition) envelope.fields

        validated revision key onValid
          | (decoded current).unknownField = invalid []
          | null problems = onValid key fingerprint
          | otherwise = invalid problems
          where
            given = Map.fromList [(identifier, value) | (identifier, Converted value) <- Map.toList (decoded current).results]
            path = computePath current.definition given
            asked = Set.fromList [step.questionId | step <- path.steps, step.asked]
            conversion = conversionProblems asked (decoded current)
            unreadable = Set.fromList [problem.questionId | problem <- conversion]
            normalizedAnswers = normalizeSubmission runtime.config.settings.limits current.definition (decodedPatch definition (decoded current))
            core = case normalizedAnswers of
              Left found -> [problem | problem <- NonEmpty.toList found, not (problem.code == "answer_required" && problem.questionId `Set.member` unreadable)]
              Right _ -> []
            fingerprint = answerFingerprint $ case normalizedAnswers of
              Right (kept, _) -> visitorFingerprintValues revision kept
              Left _ -> []
            problems = conversion <> core

        -- Invalid answers: the served form again, with its token, the
        -- entered values and a message per question; or, for a static page,
        -- the failing questions by prompt with no value.
        invalid problems = do
          report Outcome.InvalidAnswers
          let byQuestion = Map.fromListWith (\_ first -> first) [(problem.questionId, problem.code) | problem <- problems]
          Right <$> case (from, envelope.token) of
            (ServedForm, Just token)
              | null problems ->
                  formAnswer SubmitPageUnprocessable current.access (servedForm automation instrument current token (Just (problemSentence (wordingFor current.access.locale) "unknown_field")) (decoded current).entered Map.empty)
              | otherwise ->
                  formAnswer SubmitPageUnprocessable current.access (servedForm automation instrument current token Nothing (decoded current).entered byQuestion)
            _
              | null problems -> pageAnswer' messagePolicy (SubmitPageUnprocessable (HtmlPage (unknownFieldPage current.access.locale)))
              | otherwise ->
                  pageAnswer'
                    messagePolicy
                    ( SubmitPageUnprocessable
                        (htmlPage (problemsPage current.access.locale [(question.prompt, code) | question <- definition.questions, Just code <- [Map.lookup question.questionId byQuestion]]))
                    )
          where
            from = maybe StaticPage (const ServedForm) envelope.token

        submitted started revision key = do
          outcome <-
            submitVisitorResponse runtime.config runtime.keys runtime.window $
              VisitorSubmission
                { instrument,
                  revision,
                  answers = decodedPatch definition (decoded current),
                  key,
                  collectionMode = ViaForm,
                  access = current.access
                }
          case outcome of
            Right accepted -> do
              took started accepted
              report (if accepted.replayed then Outcome.Replayed else Outcome.Accepted)
              Right <$> succeeded current
            Left VisitorFormUnavailable -> Right <$> fixedAnswer Outcome.Unavailable SubmitPageMissing 404
            Left VisitorFormChanged ->
              -- The form changed between the read and the append.
              readPublicForm runtime.config instrument >>= \case
                Right fresh | isJust envelope.token -> Right <$> servedAgain instrument fresh (Just (wordingFor fresh.access.locale).changedNotice) Map.empty
                Right fresh -> Right <$> pageAnswer Outcome.RefusedToken messagePolicy (SubmitPageConflict (HtmlPage (stalePage fresh.access.locale)))
                Left FormUnavailable -> Right <$> fixedAnswer Outcome.Unavailable SubmitPageMissing 404
                Left FormDependencyUnavailable -> Right <$> fixedAnswer Outcome.Unavailable SubmitPageUnavailable 503
            Left (VisitorAnswersInvalid problems) -> invalid (NonEmpty.toList problems)
            Left VisitorKeyConflict -> Right <$> pageAnswer Outcome.RefusedToken messagePolicy (SubmitPageConflict (HtmlPage (conflictPage current.access.locale)))
            Left (VisitorCapReached seconds) -> do
              report Outcome.RefusedCap
              grantPage runtime.grants cells (PagePolicy messagePolicy False False)
              pure (Left (capPage runtime.settings.locale seconds))
            Left VisitorDependencyUnavailable -> Right <$> fixedAnswer Outcome.Unavailable SubmitPageUnavailable 503

    -- An expired token or a changed revision: the current form with a new
    -- token, its consent text, a notice and, for the same revision only,
    -- the entered values.
    servedAgain instrument current notice entered = do
      report Outcome.RefusedToken
      now <- getCurrentTime
      token <- issueToken automation.keys instrument current.revision now
      formAnswer SubmitPageConflict current.access (servedForm automation instrument current token notice entered Map.empty)

    -- How long an accepted or replayed submission took, which a drop waits
    -- out.
    took started accepted = do
      finished <- monotonicSeconds
      recordLatency runtime.drops (if accepted.replayed then Replay else FirstAcceptance) (finished - started)

    -- A token's key can be presented until the token expires; a key the
    -- page chose, for as long as a receipt would answer it.
    lifetimeOf = \case
      VisitorKey TokenNonce _ -> fromIntegral automation.maximumSeconds + 5
      _ -> realToFrac runtime.window

    droppedOutcome = \case
      DropTooFast -> Outcome.DroppedTooFast
      DropDecoy -> Outcome.DroppedDecoy
      DropWork -> Outcome.DroppedWork

    -- Accepted and discarded submissions get the same answer: the owner's
    -- success page when it is still allowed, otherwise the confirmation.
    succeeded current = case current.access.successUrl of
      Just url | isJust (successOrigin current.access) -> pure (SubmitPageRedirect url)
      _ -> do
        grantPage runtime.grants cells (confirmationPolicy current.access)
        pure (SubmitPageShown (HtmlPage (confirmationPage current.access.locale)))

    formAnswer constructor access page = do
      grantPage runtime.grants cells (formPolicy access)
      pure (constructor (htmlPage (formPage access.locale page)))

    fixedAnswer :: Outcome -> (HtmlPage -> b) -> Int -> IO b
    fixedAnswer outcome constructor status = pageAnswer outcome messagePolicy (constructor (HtmlPage (fixedPage runtime.settings.locale status)))

    pageAnswer :: Outcome -> ByteString -> b -> IO b
    pageAnswer outcome policy result = do
      report outcome
      pageAnswer' policy result

    pageAnswer' :: ByteString -> b -> IO b
    pageAnswer' policy result = do
      grantPage runtime.grants cells (PagePolicy policy False False)
      pure result

    answerPreflight =
      withForm (pure . refusal) $ \_ current -> do
        allow current True
        pure PreflightAnswered
      where
        refusal code = case code of
          FormNotFound -> PreflightMissing (problemFor FormNotFound)
          _ -> PreflightUnavailable (problemFor DependencyUnavailable)

    -- A malformed identifier and an unavailable form are the same refusal.
    withForm :: (ProblemCode -> IO a) -> (InstrumentId -> PublicForm -> IO a) -> IO a
    withForm refuse found = case parseInstrumentId rawInstrument of
      Left _ -> refuse FormNotFound
      Right instrument -> do
        current <- readPublicForm runtime.config instrument
        case current of
          Left FormUnavailable -> refuse FormNotFound
          Left FormDependencyUnavailable -> refuse DependencyUnavailable
          Right value -> do
            reportFound runtime.outcomes cells
            found instrument value

    -- The served form. Every refusal is a fixed page that names no form.
    readFormPage =
      withForm pageRefusal $ \instrument current -> do
        now <- getCurrentTime
        token <- issueToken automation.keys instrument current.revision now
        grantPage runtime.grants cells (formPolicy current.access)
        pure (FormPageShown (htmlPage (formPage current.access.locale (servedForm automation instrument current token Nothing Map.empty Map.empty))))
      where
        pageRefusal code = do
          grantPage runtime.grants cells (PagePolicy messagePolicy False False)
          pure $ case code of
            FormNotFound -> FormPageMissing (HtmlPage (fixedPage runtime.settings.locale 404))
            _ -> FormPageUnavailable (HtmlPage (fixedPage runtime.settings.locale 503))

    allow current preflight = case originCheck current.access of
      OriginAllowed raw -> grantOrigin runtime.grants cells (CorsGrant raw preflight)
      _ -> pure ()

    originCheck access = case origin of
      Nothing -> NoOrigin
      Just (Left _) -> OriginRefused
      Just (Right raw) -> case parseOrigin raw of
        -- The grant names the origin as it was allowed, never the bytes
        -- the request sent.
        Just parsed | parsed `elem` access.allowedOrigins -> OriginAllowed (originText parsed)
        _ -> OriginRefused

data OriginCheck = NoOrigin | OriginAllowed !Text | OriginRefused

-- | The pages a form post is answered with. A post of the served form
-- carries a token; a plain post from the owner's static page does not.
data PostedFrom = ServedForm | StaticPage
  deriving stock (Eq)

-- | The served form for a token, with the values and problems of the
-- request being answered, if any.
servedForm :: AutomationSettings -> InstrumentId -> PublicForm -> Text -> Maybe Text -> Map QuestionId [Text] -> Map QuestionId Text -> FormPage
servedForm automation instrument current token notice entered problems =
  FormPage
    { action = "/f/" <> instrumentIdText instrument <> "/form",
      consentText = definition.consentText,
      retentionDays = current.retentionDays,
      sections = [SectionView title (map view questions) | (title, questions) <- definitionSections definition],
      token,
      revision = current.revision,
      notice,
      workBits = if current.access.proofOfWork then Just automation.workBits else Nothing
    }
  where
    definition = validatedDefinition current.definition
    view question =
      QuestionView
        { question,
          markRequired = question.required && isNothing question.rule,
          requiredWhenAsked = question.required && not (isNothing question.rule),
          entered = Map.findWithDefault [] question.questionId entered,
          problem = Map.lookup question.questionId problems
        }

-- | A form page may be framed by the allowed origins alone and may post to
-- itself or to the owner's success page.
formPolicy :: PublicAccess -> PagePolicy
formPolicy access =
  PagePolicy
    { contentSecurity = contentSecurityPolicy origins (successOrigin access),
      holdsForm = True,
      denyFraming = null origins
    }
  where
    origins = map originText access.allowedOrigins

-- | The origin of the owner's success page, read as it was read when the
-- owner set it, and still one of the allowed origins.
successOrigin :: PublicAccess -> Maybe Text
successOrigin access = do
  origin <- successUrlOrigin =<< access.successUrl
  if origin `elem` access.allowedOrigins then Just (originText origin) else Nothing

-- | The confirmation may be framed where the form was, and holds no form.
confirmationPolicy :: PublicAccess -> PagePolicy
confirmationPolicy access =
  PagePolicy
    { contentSecurity = contentSecurityPolicy origins Nothing,
      holdsForm = False,
      denyFraming = null origins
    }
  where
    origins = map originText access.allowedOrigins

-- | A full daily cap on an HTML route: the fixed page, with the delay.
capPage :: Locale -> Int -> ServerError
capPage locale seconds =
  ServerError
    { errHTTPCode = 429,
      errReasonPhrase = "Too Many Requests",
      errBody = fixedPage locale 429,
      errHeaders = [(hContentType, "text/html;charset=utf-8"), (hRetryAfter, Char8.pack (show seconds))]
    }

-- | A revision number as a form sends it: decimal digits only.
readNatural :: Text -> Maybe Natural
readNatural raw
  | not (Text.null raw) && Text.length raw <= 9 && Text.all isDigit raw = Just (read (Text.unpack raw))
  | otherwise = Nothing

htmlPage :: Html -> HtmlPage
htmlPage = HtmlPage . renderPage

formDocument :: AutomationSettings -> UTCTime -> Text -> InstrumentId -> PublicForm -> PublicFormDocument
formDocument automation now token instrument current =
  PublicFormDocument
    { instrumentId = instrumentIdText instrument,
      revision = current.revision,
      consentText = definition.consentText,
      attribution = attributionStatement current.access.locale,
      locale = localeTag current.access.locale,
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
  Aeson.Success (JsonEnvelope revision entries)
    | all entered entries -> Just (revision, AnswerPatch entries)
  _ -> Nothing
  where
    entered (PatchEntry _ edit) = case edit of
      Enter _ -> True
      _ -> False

data JsonEnvelope = JsonEnvelope !Natural ![PatchEntry]

instance FromJSON JsonEnvelope where
  parseJSON = withObject "PublicSubmission" $ \fields ->
    JsonEnvelope <$> fields .: "revision" <*> fields .: "answers"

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
