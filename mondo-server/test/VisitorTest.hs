-- | A visitor's submission to a public instrument, end to end against an
-- isolated store: admission, idempotency, the fact, the authority rows and
-- the owner's reads.
module Main (main) where

import Control.Concurrent (forkFinally, newEmptyMVar, putMVar, takeMVar)
import Control.Exception (throwIO)
import Control.Monad (forM, unless)
import Data.Aeson (Value (Bool, Object), eitherDecodeFileStrict', eitherDecodeStrict', object, (.=))
import Data.Aeson.KeyMap qualified as KeyMap
import Data.ByteString (ByteString)
import Data.Foldable (toList)
import Data.Functor.Contravariant ((>$<))
import Data.List (nub)
import Data.Text (Text)
import Data.Text qualified as Text
import Data.Text.Encoding qualified as Text
import Data.Time (getCurrentTime)
import Hasql.Decoders qualified as Decode
import Hasql.Encoders qualified as Encode
import Hasql.Statement (preparable)
import Hasql.Transaction qualified as Tx
import Keiro.Projection.Catalog (mkRebuildGroupId)
import Keiro.ReadModel.Rebuild
import Keiro.Stream qualified as Stream
import Kiroku.Store.Read (readStreamForward)
import Kiroku.Store.Subscription (initializeSubscriptionCheckpoint)
import Kiroku.Store.Subscription.Types (MissingCheckpointPolicy (FromBeginning), SubscriptionName (..))
import Kiroku.Store.Transaction (runTransaction)
import Kiroku.Store.Types (EventType (..), GlobalPosition (..), RecordedEvent (..), StreamVersion (..))
import Mondo.App.Config (AppConfig (..), withAppConfig)
import Mondo.App.Settings (Settings (..), environmentKeys, loadSettings, settingsConfig, settingsValidators)
import Mondo.Instrument.Authoring
import Mondo.Instrument.Command (CreateDecision (..), applyCreateInstrument, mintCommandId, prepareCreate)
import Mondo.Instrument.Definition
import Mondo.Instrument.Event (CreateInstrumentData (..))
import Mondo.Instrument.Identity (IdentityPolicy (..), InstrumentId, instrumentIdText, parseInstrumentId)
import Mondo.Instrument.PublicAccess (PublicAccess (..))
import Mondo.Instrument.Schedule (InstrumentDeadline (..))
import Mondo.Instrument.Title (parseInstrumentTitle)
import Mondo.Invitation.Command
import Mondo.Invitation.Types (invitationDeadline)
import Mondo.Migrations.TestSupport (resolveMondoPlan, withMondoMigratedDatabase)
import Mondo.Postgres.Runner (runStore)
import Mondo.Receipt (ReceiptKeyring, VisitorKey (..), VisitorKeySource (..), makeReceiptKeyring)
import Mondo.Response.Admission qualified as Response
import Mondo.Response.Answer (Answer (..), AnswerProblem (..))
import Mondo.Response.Authoring qualified as Response
import Mondo.Response.Command (responseStreamFor)
import Mondo.Response.Identity (CollectionMode (..), ResponseId, responseIdText)
import Mondo.Response.Identity qualified as Response
import Mondo.Response.Intake (pruneIntakeCounts)
import Mondo.Response.Opening qualified as Response
import Mondo.Response.Path (AnswerEdit (..), AnswerPatch (..), PatchEntry (..))
import Mondo.Response.Visitor
import Mondo.Results.Policy (ProgressTotals (..))
import Mondo.Results.Progress (instrumentProgress)
import Mondo.Results.Query (InstrumentResults (..), instrumentResults)
import Mondo.Results.Responses (AttributedResponse (..), responseResult)
import Mondo.Subject (Caller (..), SubjectKind (..), parseSubjectRef)
import Network.HTTP.Types (methodPut, status200)
import Network.Wai (Application)
import Network.Wai.Test (SResponse (..))
import Relay.Pagination (Direction (Forward), PageRequest (..))
import ResponseHttpFixture (fixtureSubject, sendJson, withFixtureApp)
import System.Environment (setEnv)

fingerprintSecret, rotatedSecret :: Text
fingerprintSecret = "test-fingerprint-key-is-32-characters"
rotatedSecret = "rotated-fingerprint-key-of-32-characters"

-- | Distinctive values that must never reach a fact.
sentence, email :: Text
sentence = "The lighthouse keeper counts herons at dusk."
email = "visitor-fixture@example.org"

main :: IO ()
main =
  withMondoMigratedDatabase $ \url -> do
    setEnv "DATABASE_URL" (Text.unpack url)
    setEnv "MONDO_RECEIPT_FINGERPRINT_KEY" (Text.unpack fingerprintSecret)
    setEnv "MONDO_VISITOR_LOOKUP_KEY" "visitor-lookup-secret-of-at-least-32-bytes"
    setEnv "OTEL_TRACES_EXPORTER" "none"
    setEnv "OTEL_METRICS_EXPORTER" "none"
    settings <-
      loadSettings "Exercise visitor submissions" settingsConfig (settingsValidators id) environmentKeys
        >>= maybe (fail "The visitor test requires database settings.") pure
    plan <- resolveMondoPlan
    withAppConfig plan settings $ \config -> withFixtureApp config $ \app -> do
      owner <- maybe (fail "Invalid fixture owner.") pure (parseSubjectRef fixtureSubject)
      let caller = Caller owner Person Nothing False
          keys = makeReceiptKeyring fingerprintSecret []
      instrument <- createOpenInstrument config app caller
      form <- expectForm config instrument
      unless (form.revision == 1 && form.retentionDays == 30 && form.access.enabled) (fail "The public form did not carry the current revision and access.")

      verifyUnavailable config app caller keys instrument
      verifyMissingLookupSecret config keys form

      -- Every problem is refused together and nothing is appended.
      invalid <- submit config keys form "visitor-invalid-0001" [(q3, TextAnswer "not an address")]
      case invalid of
        Left (VisitorAnswersInvalid problems)
          | sameProblems (toList problems) [AnswerProblem q1 "answer_required", AnswerProblem q3 "answer_bad_format"] -> pure ()
        _ -> fail ("Invalid answers were not refused together: " <> show invalid)
      expectCount config "SELECT count(*) FROM kiroku.streams WHERE category='response'" 0

      -- A skipped answer is accepted and dropped.
      let answers = [(q1, BooleanAnswer False), (q2, BooleanAnswer True), (q3, TextAnswer email), (q4, TextAnswer sentence)]
      first <- submit config keys form "visitor-first-key-0001" answers >>= expectAccepted False
      events <- runStore config.store (readStreamForward (Stream.streamName (responseStreamFor first)) (StreamVersion 0) 10)
      case fmap toList events of
        Right [event]
          | event.eventType == EventType "VisitorResponseSubmitted",
            Object payload <- event.payload,
            Just stored <- KeyMap.lookup "answers" payload,
            Just path <- KeyMap.lookup "path" payload,
            not (Text.isInfixOf (questionIdText q2) (Text.pack (show stored))),
            Text.isInfixOf (questionIdText q2) (Text.pack (show path)) ->
              pure ()
        other -> fail ("The visitor response stream does not hold exactly one event without the skipped answer: " <> show (fmap (map (\event -> (event.eventType, eventBytes event))) other))

      -- The same key replays, also after the fingerprint key rotates.
      replay <- submit config keys form "visitor-first-key-0001" answers >>= expectAccepted True
      rotated <- submit config (makeReceiptKeyring rotatedSecret [fingerprintSecret]) form "visitor-first-key-0001" answers >>= expectAccepted True
      unless (replay == first && rotated == first) (fail "A replay did not return the first response.")
      conflict <- submit config keys form "visitor-first-key-0001" [(q1, BooleanAnswer True), (q3, TextAnswer email)]
      unless (conflict == Left VisitorKeyConflict) (fail ("A changed body under the same key was not a conflict: " <> show conflict))
      expectCount config "SELECT count(*) FROM kiroku.streams WHERE category='response'" 1

      -- Concurrent submissions with one key elect one response.
      waits <- forM ([1 .. 20] :: [Int]) $ \_ -> do
        done <- newEmptyMVar
        _ <- forkFinally (submit config keys form "visitor-concurrent-0001" answers) (putMVar done)
        pure done
      outcomes <- traverse (\done -> takeMVar done >>= either throwIO pure) waits
      case nub [accepted.responseId | Right accepted <- outcomes] of
        [_] | length [() | Right _ <- outcomes] == 20 -> pure ()
        _ -> fail ("Concurrent visitor submissions did not elect one response: " <> show outcomes)
      expectCount config "SELECT count(*) FROM kiroku.streams WHERE category='response'" 2

      verifyAuthorityRows config first
      verifyFact config first

      -- Progress reads the authority rows, so it is current before any
      -- projection runs.
      progress <- instrumentProgress config caller instrument
      unless (fmap (.visitorSubmissions) progress == Right (Just 2)) (fail ("Progress did not count visitors at once: " <> show progress))

      submitInvited config caller instrument
      verifyOwnerReads config caller instrument first
      verifyAuthorityReplay config first

      verifyStaleForms config app caller keys instrument
      verifyDailyCap config app caller keys
      verifyIntakePruning config

-- The daily cap ------------------------------------------------------------

-- | Fifty concurrent submissions under a cap of ten; then a raised cap, a
-- lowered cap, replays at a full cap, yesterday's count and a failure after
-- the count, which must roll every write back.
verifyDailyCap :: AppConfig -> Application -> Caller -> ReceiptKeyring -> IO ()
verifyDailyCap config app caller keys = do
  instrument <- createInstrument config caller "Capped visitor form"
  opened <- author config caller instrument (BeginInstrument (InstrumentDeadline Nothing))
  unless (opened == AcceptedInstrument) (fail "Instrument opening failed.")
  let identifier = instrumentIdText instrument
      capped cap key = setAccess app instrument key (object ["enabled" .= True, "allowedOrigins" .= ["https://www.example.com" :: Text], "dailyCap" .= (cap :: Int)])
      responses = expectCountFor config "SELECT count(*) FROM mondo.response_state WHERE visitor AND instrument_id=$1" identifier
      limitFacts = expectCountFor config "SELECT count(*) FROM mondo.fact_deliveries WHERE instrument_id=$1 AND convert_from(body,'UTF8')::jsonb->>'type'='instrument.intake_limit_reached'" identifier
      admitted = expectCountFor config "SELECT coalesce(sum(count),0)::bigint FROM mondo.public_intake_counts WHERE instrument_id=$1 AND outcome='accepted'" identifier
      receipts = expectCountFor config "SELECT count(*) FROM mondo.command_receipts WHERE actor_kind='visitor' AND actor_subject=$1" identifier
  capped 10 "visitor-cap-access-0001"
  form <- expectForm config instrument
  waits <- forM ([1 .. 50] :: [Int]) $ \index -> do
    done <- newEmptyMVar
    _ <- forkFinally (submit config keys form (Text.pack ("visitor-cap-key-" <> show (1000 + index))) validAnswers) (putMVar done)
    pure done
  outcomes <- traverse (\done -> takeMVar done >>= either throwIO pure) waits
  let accepted = [response | Right response <- outcomes]
      refused = [seconds | Left (VisitorCapReached seconds) <- outcomes]
  unless
    (length accepted == 10 && length refused == 40 && all (\seconds -> seconds >= 1 && seconds <= 86400) refused)
    (fail ("Fifty concurrent submissions did not admit exactly ten: " <> show outcomes))
  responses 10
  admitted 10
  receipts 10
  limitFacts 1
  -- At a full cap a replay still finds its response, and other answers
  -- under an admitted key are a conflict, not the cap.
  let firstKey = head' [Text.pack ("visitor-cap-key-" <> show (1000 + index)) | (index, Right _) <- zip [1 :: Int ..] outcomes]
  replay <- submit config keys form firstKey validAnswers
  case replay of
    Right again | again.replayed -> pure ()
    _ -> fail ("A replay at a full cap was not answered with its response: " <> show replay)
  conflict <- submit config keys form firstKey [(q1, BooleanAnswer False), (q3, TextAnswer email)]
  unless (conflict == Left VisitorKeyConflict) (fail ("A conflicting retry at a full cap was not a conflict: " <> show conflict))
  -- Raising the cap admits two more and fills the new cap once.
  capped 12 "visitor-cap-access-0002"
  raised <- expectForm config instrument
  more <- traverse (\index -> submit config keys raised (Text.pack ("visitor-cap-more-" <> show (1000 + index))) validAnswers) [1 .. 3 :: Int]
  case more of
    [Right _, Right _, Left (VisitorCapReached _)] -> pure ()
    _ -> fail ("A raised cap did not admit exactly two more: " <> show more)
  responses 12
  limitFacts 2
  -- A lowered cap admits nothing while the day's total meets it.
  capped 5 "visitor-cap-access-0003"
  lowered <- expectForm config instrument
  blocked <- submit config keys lowered "visitor-cap-lowered-0001" validAnswers
  case blocked of
    Left (VisitorCapReached _) -> pure ()
    _ -> fail ("A lowered cap admitted a response: " <> show blocked)
  responses 12
  limitFacts 2
  -- Yesterday's full count does not count today.
  fresh <- createInstrument config caller "Yesterday's visitor form"
  _ <- author config caller fresh (BeginInstrument (InstrumentDeadline Nothing))
  setAccess app fresh "visitor-cap-access-0004" (object ["enabled" .= True, "allowedOrigins" .= ["https://www.example.com" :: Text], "dailyCap" .= (1 :: Int)])
  execute config ("INSERT INTO mondo.public_intake_counts VALUES ('" <> instrumentIdText fresh <> "', date_trunc('day', now() AT TIME ZONE 'UTC') AT TIME ZONE 'UTC' - interval '1 hour', 'accepted', 50)")
  freshForm <- expectForm config fresh
  _ <- submit config keys freshForm "visitor-cap-today-0001" validAnswers >>= expectAccepted False
  -- A failure after the count rolls back the count, the receipt, the
  -- response and both facts.
  failing <- createInstrument config caller "Failing visitor form"
  _ <- author config caller failing (BeginInstrument (InstrumentDeadline Nothing))
  setAccess app failing "visitor-cap-access-0005" (object ["enabled" .= True, "allowedOrigins" .= ["https://www.example.com" :: Text], "dailyCap" .= (1 :: Int)])
  failingForm <- expectForm config failing
  execute config "CREATE OR REPLACE FUNCTION public.mondo_test_refuse_limit_fact() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN IF convert_from(NEW.body,'UTF8')::jsonb->>'type'='instrument.intake_limit_reached' THEN RAISE EXCEPTION 'simulated fact failure'; END IF; RETURN NEW; END $$"
  execute config "CREATE TRIGGER mondo_test_refuse_limit_fact AFTER INSERT ON mondo.fact_deliveries FOR EACH ROW EXECUTE FUNCTION public.mondo_test_refuse_limit_fact()"
  broken <- submit config keys failingForm "visitor-cap-failing-0001" validAnswers
  execute config "DROP TRIGGER mondo_test_refuse_limit_fact ON mondo.fact_deliveries"
  execute config "DROP FUNCTION public.mondo_test_refuse_limit_fact()"
  unless (broken == Left VisitorDependencyUnavailable) (fail ("A failed fact did not fail the submission: " <> show broken))
  let failingId = instrumentIdText failing
  expectCountFor config "SELECT count(*) FROM mondo.response_state WHERE instrument_id=$1" failingId 0
  expectCountFor config "SELECT count(*) FROM mondo.public_intake_counts WHERE instrument_id=$1" failingId 0
  expectCountFor config "SELECT count(*) FROM mondo.command_receipts WHERE actor_kind='visitor' AND actor_subject=$1" failingId 0
  expectCountFor config "SELECT count(*) FROM mondo.fact_deliveries WHERE instrument_id=$1 AND convert_from(body,'UTF8')::jsonb->>'type' IN ('response.submitted','instrument.intake_limit_reached')" failingId 0
  -- The same submission succeeds once the fault is gone.
  _ <- submit config keys failingForm "visitor-cap-failing-0001" validAnswers >>= expectAccepted False
  expectCountFor config "SELECT count(*) FROM mondo.fact_deliveries WHERE instrument_id=$1 AND convert_from(body,'UTF8')::jsonb->>'type'='instrument.intake_limit_reached'" failingId 1
  where
    head' = \case
      found : _ -> found
      [] -> error "No admitted key."

-- | Pruning removes only whole UTC days older than the window, at most a
-- thousand rows a call.
verifyIntakePruning :: AppConfig -> IO ()
verifyIntakePruning config = do
  -- Day arithmetic in UTC, as the worker does it, so a daylight-saving
  -- change in the session's zone cannot move the edge.
  let utc offset = "((date_trunc('day', now() AT TIME ZONE 'UTC') - interval '" <> offset <> "') AT TIME ZONE 'UTC')"
      prune = runStore config.store (runTransaction (pruneIntakeCounts 90)) >>= either (fail . show) pure
      remaining = countFor config "SELECT count(*) FROM mondo.public_intake_counts WHERE instrument_id LIKE 'instrument_prune%'" ""
  execute config ("INSERT INTO mondo.public_intake_counts SELECT 'instrument_prune' || index, " <> utc "91 days" <> ", 'read', 1 FROM generate_series(1, 1500) AS index")
  execute config ("INSERT INTO mondo.public_intake_counts VALUES ('instrument_prune_edge', " <> utc "90 days" <> ", 'read', 1), ('instrument_prune_late', " <> utc "90 days 1 hour" <> ", 'read', 1), ('instrument_prune_today', " <> utc "0 days" <> ", 'read', 1)")
  removed <- traverse (const prune) [1 .. 3 :: Int]
  unless (removed == [1000, 501, 0]) (fail ("Pruning was not bounded to old days: " <> show removed))
  left <- remaining
  unless (left == 2) (fail ("Pruning removed counts within the window: " <> show left))
  execute config "DELETE FROM mondo.public_intake_counts WHERE instrument_id LIKE 'instrument_prune%'"

execute :: AppConfig -> Text -> IO ()
execute config sql =
  runStore config.store (runTransaction (Tx.statement () (preparable sql Encode.noParams Decode.noResult))) >>= either (fail . show) pure

-- Instrument setup --------------------------------------------------------

q1, q2, q3, q4 :: QuestionId
q1 = question "question_01h455vb4pex5vsknk084sn021"
q2 = question "question_01h455vb4pex5vsknk084sn022"
q3 = question "question_01h455vb4pex5vsknk084sn023"
q4 = question "question_01h455vb4pex5vsknk084sn024"

question :: Text -> QuestionId
question = either (error . Text.unpack) id . parseQuestionId

definition :: Text -> Definition
definition consent =
  Definition
    [ Question q1 "Did you visit before?" YesNo True Nothing Nothing,
      Question q2 "Did you enjoy it?" YesNo False (Just (Conditional (Equals q1 (Bool True)))) Nothing,
      Question q3 "Your email" (FormattedText Email) True Nothing Nothing,
      Question q4 "Anything else?" (FreeText 200) False Nothing Nothing
    ]
    consent

createInstrument :: AppConfig -> Caller -> Text -> IO InstrumentId
createInstrument config caller name = do
  title <- maybe (fail "Invalid fixture title.") pure (parseInstrumentTitle name)
  now <- getCurrentTime
  created <- prepareCreate caller title Attributed now >>= either (fail . Text.unpack) pure
  status <- applyCreateInstrument config created (pure (Right ()))
  unless (status == Created) (fail "Creation failed.")
  draft <- author config caller created.instrumentId (SaveDraft (definition "The team reads these answers."))
  unless (draft == AcceptedDraft 1) (fail "Draft save failed.")
  published <- author config caller created.instrumentId (PublishDraft 1 0)
  unless (published == AcceptedRevision 1) (fail "Publication failed.")
  configured <- author config caller created.instrumentId (ConfigureInstrument False 1 (Just 30))
  unless (configured == AcceptedInstrument) (fail "Instrument settings failed.")
  pure created.instrumentId

createOpenInstrument :: AppConfig -> Application -> Caller -> IO InstrumentId
createOpenInstrument config app caller = do
  instrument <- createInstrument config caller "Visitor form"
  opened <- author config caller instrument (BeginInstrument (InstrumentDeadline Nothing))
  unless (opened == AcceptedInstrument) (fail "Instrument opening failed.")
  setAccess app instrument "visitor-access-0001" (object ["enabled" .= True, "allowedOrigins" .= ["https://www.example.com" :: Text]])
  pure instrument

author :: AppConfig -> Caller -> InstrumentId -> AuthoringRequest -> IO AcceptedResource
author config caller instrument command =
  runAuthoring config caller instrument command (\_ _ -> pure (Right ())) >>= either (fail . show) pure

-- | Public access is set over HTTP, the way an owner sets it.
setAccess :: Application -> InstrumentId -> ByteString -> Value -> IO ()
setAccess app instrument key body = do
  response <- sendJson app methodPut ("/instruments/" <> Text.encodeUtf8 (instrumentIdText instrument) <> "/public-access") (Just key) (Just body)
  unless (response.simpleStatus == status200) (fail ("Setting public access failed: " <> show response.simpleBody))

-- Submission helpers ------------------------------------------------------

submit :: AppConfig -> ReceiptKeyring -> PublicForm -> Text -> [(QuestionId, Answer)] -> IO (Either VisitorRefusal VisitorAccepted)
submit config keys form key answers =
  submitVisitorResponse config keys 86400 $
    VisitorSubmission
      form.instrument
      form.revision
      (AnswerPatch [PatchEntry identifier (Enter answer) | (identifier, answer) <- answers])
      (VisitorKey ExplicitKey key)
      ViaForm
      form.access

validAnswers :: [(QuestionId, Answer)]
validAnswers = [(q1, BooleanAnswer True), (q3, TextAnswer email)]

expectAccepted :: Bool -> Either VisitorRefusal VisitorAccepted -> IO ResponseId
expectAccepted replayed = \case
  Right accepted | accepted.replayed == replayed -> pure accepted.responseId
  other -> fail ("Expected an accepted visitor submission, replayed " <> show replayed <> ", got " <> show other)

expectForm :: AppConfig -> InstrumentId -> IO PublicForm
expectForm config instrument = readPublicForm config instrument >>= either (fail . ("The public form was refused: " <>) . show) pure

sameProblems :: [AnswerProblem] -> [AnswerProblem] -> Bool
sameProblems actual expected = all (`elem` expected) actual && all (`elem` actual) expected && length actual == length expected

eventBytes :: RecordedEvent -> ByteString
eventBytes event = Text.encodeUtf8 (Text.pack (show event.payload))

-- Cases -------------------------------------------------------------------

-- | An unknown, a draft, a private and a closed instrument are refused with
-- one value by both functions.
verifyUnavailable :: AppConfig -> Application -> Caller -> ReceiptKeyring -> InstrumentId -> IO ()
verifyUnavailable config app caller keys open = do
  unknown <- either (fail . Text.unpack) pure (parseInstrumentId "instrument_01h455vb4pex5vsknk084sn0zz")
  draft <- createInstrument config caller "Draft visitor form"
  setAccess app draft "visitor-draft-access-0001" (object ["enabled" .= True])
  private <- createInstrument config caller "Private visitor form"
  _ <- author config caller private (BeginInstrument (InstrumentDeadline Nothing))
  closed <- createInstrument config caller "Closed visitor form"
  setAccess app closed "visitor-closed-access-0001" (object ["enabled" .= True])
  _ <- author config caller closed (BeginInstrument (InstrumentDeadline Nothing))
  _ <- author config caller closed EndInstrument
  template <- expectForm config open
  results <- forM [unknown, draft, private, closed] $ \instrument -> do
    form <- readPublicForm config instrument
    submitted <- submit config keys (PublicForm instrument template.revision template.definition template.retentionDays template.access) ("visitor-unavailable-" <> instrumentIdText instrument) validAnswers
    pure (form, submitted)
  unless (all (== (Left FormUnavailable, Left VisitorFormUnavailable)) results) $
    fail ("Unavailable instruments were not refused alike: " <> show results)

verifyMissingLookupSecret :: AppConfig -> ReceiptKeyring -> PublicForm -> IO ()
verifyMissingLookupSecret config keys form = do
  let unconfigured = config {settings = config.settings {visitorLookupKey = Nothing}}
  refused <- submit unconfigured keys form "visitor-no-secret-0001" validAnswers
  unless (refused == Left VisitorDependencyUnavailable) (fail "A visitor was admitted without the lookup secret.")
  expectCount config "SELECT count(*) FROM mondo.command_receipts WHERE actor_kind='visitor'" 0

-- | One timer, a visitor authority row and no reservation.
verifyAuthorityRows :: AppConfig -> ResponseId -> IO ()
verifyAuthorityRows config response = do
  let target = responseIdText response
  expectCountFor config "SELECT count(*) FROM mondo.timer_targets WHERE response_id=$1" target 1
  expectCountFor config "SELECT count(*) FROM mondo.response_state WHERE response_id=$1 AND visitor AND state='submitted'" target 1
  expectCountFor config "SELECT count(*) FROM mondo.response_identity WHERE response_id=$1" target 0
  expectCountFor config "SELECT count(*) FROM mondo.command_receipts WHERE resource_id=$1 AND actor_kind='visitor' AND request_key NOT LIKE 'visitor-%'" target 1

-- | One answer-free fact with no subject, and none for a replay.
verifyFact :: AppConfig -> ResponseId -> IO ()
verifyFact config response = do
  facts <-
    runStore config.store $
      runTransaction $
        Tx.statement (responseIdText response, sentence, email) $
          preparable
            ( "SELECT count(*), bool_and(NOT (body_json ?| array['answer','answers','path','subject'])"
                <> " AND strpos(body_text,$2)=0 AND strpos(body_text,$3)=0 AND body_json->>'type'='response.submitted')"
                <> " FROM (SELECT convert_from(body,'UTF8') AS body_text, convert_from(body,'UTF8')::jsonb AS body_json"
                <> " FROM mondo.fact_deliveries WHERE response_id=$1) delivered"
            )
            ( ((\(a, _, _) -> a) >$< Encode.param (Encode.nonNullable Encode.text))
                <> ((\(_, b, _) -> b) >$< Encode.param (Encode.nonNullable Encode.text))
                <> ((\(_, _, c) -> c) >$< Encode.param (Encode.nonNullable Encode.text))
            )
            (Decode.singleRow ((,) <$> Decode.column (Decode.nonNullable Decode.int8) <*> Decode.column (Decode.nullable Decode.bool)))
  unless (facts == Right (1, Just True)) (fail ("The visitor fact was not one answer-free, subject-free fact: " <> show facts))
  -- The queued body has exactly the fields of the published fixture.
  fixture <- eitherDecodeFileStrict' @Value "../tests/contracts/response-submitted-visitor-v1.json" >>= either fail pure
  body <-
    runStore config.store $
      runTransaction $
        Tx.statement (responseIdText response) $
          preparable
            "SELECT body FROM mondo.fact_deliveries WHERE response_id=$1"
            (Encode.param (Encode.nonNullable Encode.text))
            (Decode.singleRow (Decode.column (Decode.nonNullable Decode.bytea)))
  case (fixture, eitherDecodeStrict' @Value <$> body) of
    (Object expected, Right (Right (Object queued)))
      | KeyMap.keys expected == KeyMap.keys queued -> pure ()
    other -> fail ("The queued visitor fact does not match its contract fixture: " <> show other)

-- | One invited submission beside the visitors, for the owner's totals.
submitInvited :: AppConfig -> Caller -> InstrumentId -> IO ()
submitInvited config caller instrument = do
  respondent <- maybe (fail "Invalid invited respondent.") pure (parseSubjectRef "person:invited-respondent")
  invitation <- mintInvitationId >>= either (fail . Text.unpack) pure
  command <- mintCommandIdIO
  at <- getCurrentTime
  let payload = InviteSubjectData invitation instrument 1 Attributed False respondent Person (invitationDeadline Nothing) caller.subject command at
      direct = Response.SubjectAccess (Caller respondent Person Nothing False) invitation
      claim _ _ = pure (Right ())
  invited <- runInvitationCommand config (InviteSubject payload) (pure (Right () :: Either () ()))
  unless (invited == InvitationAccepted) (fail "The invited fixture failed.")
  opened <- Response.openResponse config direct (Just 1) ViaApi (Response.RunReference Nothing) claim
  case opened of
    Right (Response.Opened _) -> pure ()
    _ -> fail "The invited fixture did not open."
  saved <- Response.saveRespondentAnswers config direct 0 (AnswerPatch [PatchEntry q1 (Enter (BooleanAnswer False)), PatchEntry q3 (Enter (TextAnswer "invited@example.org"))]) claim
  unless (saved == Right 1) (fail ("The invited fixture could not save: " <> show saved))
  submitted <- Response.submitRespondentResponse config direct 1 claim
  unless (submitted == Right ()) (fail ("The invited fixture could not submit: " <> show submitted))

-- | After catch-up the owner's reads count one invited and two visitor
-- responses, and the read of one visitor response names no subject.
verifyOwnerReads :: AppConfig -> Caller -> InstrumentId -> ResponseId -> IO ()
verifyOwnerReads config caller instrument visitor = do
  initialized <- runStore config.store (initializeSubscriptionCheckpoint (SubscriptionName "mondo-response-view") 0 FromBeginning)
  case initialized of
    Right (Right _) -> pure ()
    _ -> fail "The response view checkpoint failed to initialize."
  rebuild config "response_views" "visitor-view-test"
  results <- instrumentResults config caller instrument Nothing (PageRequest 5 Forward Nothing)
  unless (fmap (.responses) results == Right (Just 3)) (fail "Results did not count the invited and visitor responses.")
  one <- responseResult config caller visitor
  case one of
    Right (_, row) | row.respondentKind == "visitor" && row.subject == Nothing && row.runReference == Nothing -> pure ()
    _ -> fail "The read of one visitor response was wrong."
  progress <- instrumentProgress config caller instrument
  unless (progress == Right (ProgressTotals (Just 1) (Just 1) (Just 1) Nothing (Just 2))) $
    fail ("Progress did not report the invited and visitor totals: " <> show progress)
  answers <- countFor config "SELECT count(*) FROM mondo.response_answers WHERE response_id=$1" (responseIdText visitor)
  skipped <- countFor config ("SELECT count(*) FROM mondo.response_path_steps WHERE response_id=$1 AND question_id='" <> questionIdText q2 <> "' AND NOT asked") (responseIdText visitor)
  unless (answers == 3 && skipped == 1) (fail "The projected visitor response kept a skipped answer or lost its path.")

-- | Replaying the authority writers issues no second timer and no fact.
verifyAuthorityReplay :: AppConfig -> ResponseId -> IO ()
verifyAuthorityReplay config response = do
  timers <- countFor config "SELECT count(*) FROM mondo.timer_targets WHERE response_id IS NOT NULL" ""
  facts <- countFor config "SELECT count(*) FROM mondo.fact_deliveries" ""
  rebuild config "response_authority" "visitor-authority-test"
  timersAfter <- countFor config "SELECT count(*) FROM mondo.timer_targets WHERE response_id IS NOT NULL" ""
  factsAfter <- countFor config "SELECT count(*) FROM mondo.fact_deliveries" ""
  unless (timers == timersAfter && facts == factsAfter) (fail "Replaying response authority issued a second timer or fact.")
  verifyAuthorityRows config response

-- | Changes between the form check and the append refuse the stale
-- submission; a submission that acknowledges the new form is accepted.
verifyStaleForms :: AppConfig -> Application -> Caller -> ReceiptKeyring -> InstrumentId -> IO ()
verifyStaleForms config app caller keys instrument = do
  beforeOrigins <- expectForm config instrument
  setAccess app instrument "visitor-access-0002" (object ["enabled" .= True, "allowedOrigins" .= ["https://forms.example.com" :: Text]])
  staleOrigins <- submit config keys beforeOrigins "visitor-stale-origins-1" validAnswers
  unless (staleOrigins == Left VisitorFormChanged) (fail "A submission checked against old origins committed.")

  beforeOff <- expectForm config instrument
  setAccess app instrument "visitor-access-0003" (object ["enabled" .= False])
  off <- submit config keys beforeOff "visitor-access-off-0001" validAnswers
  offForm <- readPublicForm config instrument
  unless (off == Left VisitorFormUnavailable && offForm == Left FormUnavailable) (fail "Turning public access off did not refuse visitors.")
  setAccess app instrument "visitor-access-0004" (object ["enabled" .= True])

  beforeRevision <- expectForm config instrument
  _ <- author config caller instrument (SaveDraft (definition "The team reads these answers, revised."))
  _ <- author config caller instrument (PublishDraft 2 1)
  staleRevision <- submit config keys beforeRevision "visitor-stale-revision-1" validAnswers
  unless (staleRevision == Left VisitorFormChanged) (fail "A submission to an old revision committed.")
  current <- expectForm config instrument
  unless (current.revision == 2) (fail "The form did not move to the new revision.")
  _ <- submit config keys current "visitor-new-revision-01" validAnswers >>= expectAccepted False

  beforeClose <- expectForm config instrument
  _ <- author config caller instrument EndInstrument
  closed <- submit config keys beforeClose "visitor-after-close-001" validAnswers
  closedForm <- readPublicForm config instrument
  unless (closed == Left VisitorFormUnavailable && closedForm == Left FormUnavailable) (fail "Closing did not refuse visitors.")

-- Store helpers -----------------------------------------------------------

rebuild :: AppConfig -> Text -> Text -> IO ()
rebuild config name run = do
  group <- either (fail . show) pure (mkRebuildGroupId name)
  runId <- either (fail . Text.unpack) pure (mkRebuildRunId run)
  let options = defaultRebuildOptions (RebuildRequest runId "test" "Verify visitor responses" (GlobalPosition 0))
  rebuilt <- runStore config.store (startCatalogRebuild config.catalog group options)
  case rebuilt of
    Right (Right report) | report.runStatus == RebuildRunPromoted -> pure ()
    _ -> fail ("The " <> Text.unpack name <> " rebuild did not promote: " <> show rebuilt)

countFor :: AppConfig -> Text -> Text -> IO Int
countFor config sql value = do
  let statement
        | Text.isInfixOf "$1" sql = Tx.statement value (preparable sql (Encode.param (Encode.nonNullable Encode.text)) single)
        | otherwise = Tx.statement () (preparable sql Encode.noParams single)
      single = fromIntegral <$> Decode.singleRow (Decode.column (Decode.nonNullable Decode.int8))
  runStore config.store (runTransaction statement) >>= either (fail . show) pure

expectCount :: AppConfig -> Text -> Int -> IO ()
expectCount config sql expected = do
  actual <- countFor config sql ""
  unless (actual == expected) (fail (Text.unpack sql <> " returned " <> show actual <> ", expected " <> show expected))

expectCountFor :: AppConfig -> Text -> Text -> Int -> IO ()
expectCountFor config sql value expected = do
  actual <- countFor config sql value
  unless (actual == expected) (fail (Text.unpack sql <> " returned " <> show actual <> ", expected " <> show expected))

mintCommandIdIO :: IO CommandId
mintCommandIdIO = mintCommandId >>= either (fail . Text.unpack) pure
