module Main (main) where

import Control.Concurrent (forkFinally, newEmptyMVar, putMVar, takeMVar)
import Control.Exception (IOException, throwIO, try)
import Control.Monad (forM, unless)
import Data.Foldable (toList)
import Data.Map.Strict qualified as Map
import Data.Text qualified as Text
import Data.Time (addUTCTime, getCurrentTime)
import Hasql.Decoders qualified as Decode
import Hasql.Encoders qualified as Encode
import Hasql.Statement (preparable)
import Hasql.Transaction qualified as Tx
import Keiro.Projection (CatalogAsyncApplyOutcome (..))
import Keiro.Projection.Catalog (mkRebuildGroupId)
import Keiro.ReadModel.Rebuild
import Keiro.Stream qualified as Stream
import Kiroku.Store.Read (readStreamForward)
import Kiroku.Store.Subscription (initializeSubscriptionCheckpoint)
import Kiroku.Store.Subscription.Types (MissingCheckpointPolicy (FromBeginning), SubscriptionName (..))
import Kiroku.Store.Transaction (runTransaction)
import Kiroku.Store.Types (EventType (..), GlobalPosition (..), RecordedEvent (..), StreamVersion (..))
import Mondo.App.Config (AppConfig (..), adoptProjections, withAppConfig)
import Mondo.App.Settings (environmentKeys, loadSettings, settingsConfig, settingsValidators)
import Mondo.Instrument.Authoring
import Mondo.Instrument.Command (CreateDecision (..), applyCreateInstrument, mintCommandId, prepareCreate)
import Mondo.Instrument.Definition (AnswerDomain (..), Definition (..), Question (..), parseQuestionId, questionIdText)
import Mondo.Instrument.Event (CreateInstrumentData (..))
import Mondo.Instrument.Identity (IdentityPolicy (..), InstrumentId)
import Mondo.Instrument.Persistence (loadAuthority, loadRevision)
import Mondo.Instrument.Schedule (InstrumentDeadline (..))
import Mondo.Instrument.Title (parseInstrumentTitle)
import Mondo.Invitation.Command
import Mondo.Invitation.Link (linkDigest, newLinkToken)
import Mondo.Invitation.Persistence (findInvitation, resolveActiveLink)
import Mondo.Invitation.Timer (cancelInvitationTimers)
import Mondo.Invitation.Types (RecipientReference (..), invitationDeadline)
import Mondo.Migrations.TestSupport (resolveMondoPlan, withMondoMigratedDatabase)
import Mondo.Postgres.Runner (runStore)
import Mondo.Response.Admission qualified as Response
import Mondo.Response.Answer qualified as Response
import Mondo.Response.Authoring qualified as Response
import Mondo.Response.Command qualified as Response (responseStreamFor)
import Mondo.Response.Expiration qualified as Response
import Mondo.Response.Fold qualified as Response
import Mondo.Response.Identity qualified as Response
import Mondo.Response.Opening qualified as Response
import Mondo.Response.Participation qualified as Response
import Mondo.Response.Path qualified as Response
import Mondo.Response.ReadModel (deliverResponseView, resolveResponseViewDelivery)
import Mondo.Response.Reservation qualified as Response (lookupReservation)
import Mondo.Results.Query qualified as Results
import Mondo.Results.Reader (ResultsError (..))
import Mondo.Subject (Caller (..), SubjectKind (..), SubjectRef, parseSubjectRef)
import Relay.Pagination (Direction (Forward), PageRequest (..))
import ResponseHttpFixture (verifyResponseSaveHttp)
import System.Environment (setEnv)

main :: IO ()
main =
  withMondoMigratedDatabase $ \url -> do
    setEnv "DATABASE_URL" (Text.unpack url)
    setEnv "MONDO_RECEIPT_FINGERPRINT_KEY" "test-fingerprint-key-is-32-characters"
    setEnv "OTEL_TRACES_EXPORTER" "none"
    setEnv "OTEL_METRICS_EXPORTER" "none"
    settings <-
      loadSettings "Exercise Mondo authorization replay" settingsConfig (settingsValidators id) environmentKeys
        >>= maybe (fail "The replay test requires database settings.") pure
    plan <- resolveMondoPlan
    withAppConfig plan settings $ \config -> do
      owner <- maybe (fail "Invalid fixture owner.") pure (parseSubjectRef "person:owner")
      title <- maybe (fail "Invalid fixture title.") pure (parseInstrumentTitle "Replay question")
      question <- either (fail . Text.unpack) pure (parseQuestionId "question_01h455vb4pex5vsknk084sn021")
      let caller = Caller owner Person Nothing False
          definition = Definition [Question question "Repeat?" YesNo True Nothing Nothing] "The team reads this."
          claim _ _ = pure (Right ())
      now <- getCurrentTime
      created <- prepareCreate caller title Attributed now >>= either (fail . Text.unpack) pure
      status <- applyCreateInstrument config created (pure (Right ()))
      unless (status == Created) (fail "Creation failed.")
      draft <- runAuthoring config caller created.instrumentId (SaveDraft definition) claim
      unless (draft == Right (AcceptedDraft 1)) (fail "Draft save failed.")
      published <- runAuthoring config caller created.instrumentId (PublishDraft 1 0) claim
      unless (published == Right (AcceptedRevision 1)) (fail "Publication failed.")
      let readSnapshot =
            runStore config.store $
              runTransaction $
                (,,) <$> loadAuthority created.instrumentId <*> loadRevision created.instrumentId 1 <*> countFacts
      before <- readSnapshot
      changed <-
        runStore config.store $
          runTransaction $
            Tx.sql "UPDATE keiro.keiro_projection_rebuild_groups SET slice_fingerprint='slice-v6:previous-fixture' WHERE group_id='instrument_authority'"
      either (fail . show) pure changed
      adoptProjections plan url
      adopted <- readSnapshot
      unless (before == adopted) (fail "Catalog adoption changed the existing Instrument data.")
      group <- either (fail . show) pure (mkRebuildGroupId "instrument_authority")
      runId <- either (fail . Text.unpack) pure (mkRebuildRunId "authoring-replay-test")
      let options = defaultRebuildOptions (RebuildRequest runId "test" "Verify authored history and facts" (GlobalPosition 0))
      rebuilt <- runStore config.store (startCatalogRebuild config.catalog group options)
      case rebuilt of
        Right (Right report) | report.runStatus == RebuildRunPromoted -> pure ()
        _ -> fail ("Instrument authority rebuild did not promote: " <> show rebuilt)
      after <- readSnapshot
      case before of
        Right (Just _, Just _, 1) | before == after -> pure ()
        _ -> fail "Authority replay changed the revision or enqueued a second fact."

      verifyInvitationReplay config owner created.instrumentId
      response <- verifyResponseReservation config owner created.instrumentId
      verifyResponseViewReplay config (adoptProjections plan url) caller created.instrumentId response

verifyInvitationReplay :: AppConfig -> SubjectRef -> InstrumentId -> IO ()
verifyInvitationReplay config owner instrument = do
  let caller = Caller owner Person Nothing False
      claim _ _ = pure (Right ())
  configured <- runAuthoring config caller instrument (ConfigureInstrument False 3 (Just 90)) claim
  unless (configured == Right AcceptedInstrument) (fail "Instrument settings failed.")
  opened <- runAuthoring config caller instrument (BeginInstrument (InstrumentDeadline Nothing)) claim
  unless (opened == Right AcceptedInstrument) (fail "Instrument opening failed.")
  invitation <- mintInvitationId >>= either (fail . Text.unpack) pure
  command <- mintCommandId >>= either (fail . Text.unpack) pure
  at <- getCurrentTime
  token <- newLinkToken
  let deadline = addUTCTime 3600 at
      credential = linkDigest token
      payload = InviteLinkHolderData invitation instrument 1 Attributed False (RecipientReference (Just "replay-fixture")) (invitationDeadline (Just deadline)) owner 1 credential deadline command at
      snapshot = runStore config.store (runTransaction ((,,) <$> findInvitation invitation <*> resolveActiveLink credential <*> countFacts))
  issued <- runInvitationCommand config (InviteLinkHolder payload) (pure (Right () :: Either () ()))
  unless (issued == InvitationAccepted) (fail "Invitation booking failed.")
  before <- snapshot
  group <- either (fail . show) pure (mkRebuildGroupId "invitation_authority")
  runId <- either (fail . Text.unpack) pure (mkRebuildRunId "invitation-replay-test")
  let options = defaultRebuildOptions (RebuildRequest runId "test" "Verify invitation history and credential replay" (GlobalPosition 0))
  rebuilt <- runStore config.store (startCatalogRebuild config.catalog group options)
  case rebuilt of
    Right (Right report) | report.runStatus == RebuildRunPromoted -> pure ()
    _ -> fail "Invitation authority rebuild failed."
  after <- snapshot
  case before of
    Right (Just _, Just _, 3) | after == before -> pure ()
    _ -> fail "Invitation replay changed eligibility, credential or signed fact count."
  cancelled <- runStore config.store (runTransaction (cancelInvitationTimers invitation >> timerResidue))
  unless (cancelled == Right ("cancelled", True, 0)) (fail "Timer cancellation retained invitation data.")

timerResidue :: Tx.Transaction (Text.Text, Bool, Int)
timerResidue =
  Tx.statement () $
    preparable
      "SELECT status, payload='{}'::jsonb AND correlation_id LIKE 'timer_%', (SELECT count(*) FROM mondo.timer_targets) FROM keiro.keiro_timers"
      Encode.noParams
      (Decode.singleRow ((,,) <$> Decode.column (Decode.nonNullable Decode.text) <*> Decode.column (Decode.nonNullable Decode.bool) <*> (fromIntegral <$> Decode.column (Decode.nonNullable Decode.int8))))

verifyResponseReservation :: AppConfig -> SubjectRef -> InstrumentId -> IO Response.ResponseId
verifyResponseReservation config owner instrument = do
  respondent <- maybe (fail "Invalid fixture respondent.") pure (parseSubjectRef "person:response-recipient")
  invitation <- mintInvitationId >>= either (fail . Text.unpack) pure
  command <- mintCommandId >>= either (fail . Text.unpack) pure
  at <- getCurrentTime
  let dataToInvite = InviteSubjectData invitation instrument 1 Attributed False respondent Person (invitationDeadline Nothing) owner command at
      direct = Response.SubjectAccess (Caller respondent Person Nothing False) invitation
      delegated = Response.SubjectAccess (Caller owner Agent (Just respondent) False) invitation
      status = runStore config.store (runTransaction (Response.lookupReservation invitation))
      review actor revision = Response.openResponse config actor revision Response.ViaApi (Response.RunReference Nothing) (\_ _ -> pure (Right ()))
      open actor = review actor (Just 1)
  invited <- runInvitationCommand config (InviteSubject dataToInvite) (pure (Right () :: Either () ()))
  unless (invited == InvitationAccepted) (fail "Response fixture invitation failed.")
  before <- status
  unless (fmap Response.participation before == Right Response.NotStarted) (fail "Invitation already showed participation.")
  rejected <- open delegated
  unless (rejected == Left Response.RespondentInvitationMissing) (fail "A delegated caller impersonated the recipient.")
  missing <- review direct Nothing
  mismatch <- review direct (Just 2)
  untouched <- status
  unless (missing == Left Response.RevisionAcknowledgementRequired && mismatch == Left Response.ResponseRevisionMismatch && untouched == before) $
    fail "Opening without the pinned revision changed the reservation."
  completions <- forM ([1 .. 50] :: [Int]) $ \_ -> do
    result <- newEmptyMVar
    _ <- forkFinally (open direct) (putMVar result)
    pure result
  opened <- traverse (\result -> takeMVar result >>= either throwIO pure) completions
  response <- case [identifier | Right (Response.Opened identifier) <- opened] of
    [identifier] | all (matches identifier) opened -> pure identifier
    _ -> fail "Concurrent opens did not elect one Response stream."
  counted <- runStore config.store (runTransaction countResponseStreams)
  unless (counted == Right 1) (fail "A competing response left a stream behind.")
  after <- status
  unless (fmap Response.participation after == Right Response.InProgress) (fail "Response opening did not establish participation.")
  mismatchOnResume <- review direct (Just 2)
  unless (mismatchOnResume == Left Response.ResponseRevisionMismatch) (fail "Resume bypassed the pinned revision check.")

  lost <- runStore config.store (runTransaction (Tx.sql "DELETE FROM mondo.response_state"))
  either (fail . show) pure lost
  refused <- open direct
  unless (refused == Left Response.ResponseAdmissionUnavailable) (fail "A missing response state admitted a new open.")

  group <- either (fail . show) pure (mkRebuildGroupId "response_authority")
  runId <- either (fail . Text.unpack) pure (mkRebuildRunId "response-replay-test")
  let options = defaultRebuildOptions (RebuildRequest runId "test" "Preserve the unique response reservation" (GlobalPosition 0))
  rebuilt <- runStore config.store (startCatalogRebuild config.catalog group options)
  case rebuilt of
    Right (Right report) | report.runStatus == RebuildRunPromoted -> pure ()
    _ -> fail "Response authority rebuild failed."
  recovered <- open direct
  unless (recovered == Right (Response.AlreadyOpen response)) (fail "Replay lost the existing reservation.")
  verifyResponseSaves config direct
  verifyResponseSubmission config direct response
  verifyUnfinishedExpiry config respondent owner instrument
  pure response
  where
    matches identifier = \case
      Right (Response.Opened actual) -> actual == identifier
      Right (Response.AlreadyOpen actual) -> actual == identifier
      _ -> False

verifyResponseSaves :: AppConfig -> Response.RespondentAccess -> IO ()
verifyResponseSaves config direct = do
  question <- either (fail . Text.unpack) pure (parseQuestionId "question_01h455vb4pex5vsknk084sn021")
  let patch value = Response.AnswerPatch [Response.PatchEntry question (Response.Enter value)]
      save count value = Response.saveRespondentAnswers config direct count (patch value) (\_ _ -> pure (Right ()))
      readAnswers = fmap (\document -> (document.history.saveCount, Response.visibleAnswers document.history.answers)) <$> Response.readRespondentDocument config direct
  invalid <- save 0 (Response.ScaleAnswer 14)
  case invalid of
    Left (Response.AnswerValidationFailed _) -> pure ()
    _ -> fail "A response saved an invalid answer."
  empty <- readAnswers
  unless (empty == Right (0, Map.empty)) (fail "An invalid save changed the response.")
  verifyResponseSaveHttp config (Response.accessInvitation direct) (questionIdText question)
  loaded <- readAnswers
  unless (loaded == Right (1, Map.singleton question (Response.BooleanAnswer True))) (fail "The persisted answer did not fold correctly.")
  stale <- save 0 (Response.BooleanAnswer False)
  unless (stale == Left Response.ReviewedResponseChanged) (fail "A stale save count accepted a replacement answer.")

verifyResponseSubmission :: AppConfig -> Response.RespondentAccess -> Response.ResponseId -> IO ()
verifyResponseSubmission config recipient response = do
  let submit count = Response.submitRespondentResponse config recipient count (\_ _ -> pure (Right ()))
  first <- submit 1
  replay <- submit 1
  stale <- submit 0
  unless (first == Right () && replay == first && stale == Left Response.ReviewedResponseChanged) $
    fail ("Submission did not preserve the reviewed save count. Outcomes were " <> show (first, replay, stale))
  document <- Response.readRespondentDocument config recipient
  case document of
    Right accepted
      | Just path <- accepted.history.submittedPath,
        [step] <- path.steps,
        step.asked ->
          pure ()
    _ -> fail "Submitted response did not preserve its asked path."
  constancy <- Response.expireResponseForInvitation config (Response.accessInvitation recipient)
  unless (constancy == Right False) (fail "Expiry changed a submitted response.")
  fact <-
    runStore config.store $
      runTransaction $
        Tx.statement (Response.responseIdText response) $
          preparable
            "SELECT count(*), bool_and(NOT (convert_from(body, 'UTF8')::jsonb ?| array['answer','answers','path'])) FROM mondo.fact_deliveries WHERE response_id=$1"
            (Encode.param (Encode.nonNullable Encode.text))
            (Decode.singleRow ((,) <$> Decode.column (Decode.nonNullable Decode.int8) <*> Decode.column (Decode.nullable Decode.bool)))
  unless (fact == Right (1, Just True)) (fail "Submission failed to create one answer-free fact.")

verifyUnfinishedExpiry :: AppConfig -> SubjectRef -> SubjectRef -> InstrumentId -> IO ()
verifyUnfinishedExpiry config respondent owner instrument = do
  other <- maybe (fail "Invalid expiry fixture subject.") pure (parseSubjectRef "person:expiry-recipient")
  invitation <- mintInvitationId >>= either (fail . Text.unpack) pure
  command <- mintCommandId >>= either (fail . Text.unpack) pure
  ending <- mintCommandId >>= either (fail . Text.unpack) pure
  now <- getCurrentTime
  let payload = InviteSubjectData invitation instrument 1 Attributed False other Person (invitationDeadline Nothing) owner command now
      direct = Response.SubjectAccess (Caller other Person Nothing False) invitation
      claim _ _ = pure (Right ())
      open = Response.openResponse config direct (Just 1) Response.ViaApi (Response.RunReference Nothing) claim
  unless (other /= respondent) (fail "Expiry needs a separate subject.")
  _ <- runInvitationCommand config (InviteSubject payload) (pure (Right () :: Either () ()))
  open >>= \case
    Right (Response.Opened _) -> pure ()
    _ -> fail "Expiry fixture response did not open."
  incomplete <- Response.submitRespondentResponse config direct 0 (\_ _ -> pure (Right ()))
  case incomplete of
    Left (Response.SubmissionIncomplete _) -> pure ()
    _ -> fail "A required-answer omission submitted."
  question <- either (fail . Text.unpack) pure (parseQuestionId "question_01h455vb4pex5vsknk084sn021")
  let patch = Response.AnswerPatch [Response.PatchEntry question (Response.Enter (Response.BooleanAnswer False))]
  saved <- Response.saveRespondentAnswers config direct 0 patch (\_ _ -> pure (Right ()))
  unless (saved == Right 1) (fail "The expiry fixture could not save its draft answer.")
  let revoke = RevokeInvitation (RevokeInvitationData invitation owner ending now)
  ended <- runInvitationCommand config revoke (pure (Right () :: Either () ()))
  unless (ended == InvitationAccepted) (fail "Fixture revocation failed.")
  expired <- Response.expireResponseForInvitation config invitation
  retried <- Response.expireResponseForInvitation config invitation
  readResult <- Response.readRespondentDocument config direct
  unless (expired == Right True && retried == Right False && readResult == Left (Response.AdmissionFailed Response.ResponseEnded)) $
    fail "Revocation did not expire the unfinished response exactly once."

countResponseStreams :: Tx.Transaction Int
countResponseStreams =
  Tx.statement () $
    preparable "SELECT count(*) FROM kiroku.streams WHERE category='response'" Encode.noParams $
      fromIntegral <$> Decode.singleRow (Decode.column (Decode.nonNullable Decode.int8))

verifyResponseViewReplay :: AppConfig -> IO () -> Caller -> InstrumentId -> Response.ResponseId -> IO ()
verifyResponseViewReplay config adopt caller instrument response = do
  initialized <- runStore config.store (initializeSubscriptionCheckpoint (SubscriptionName "mondo-response-view") 0 FromBeginning)
  case initialized of
    Right (Right _) -> pure ()
    _ -> fail "Response view subscription checkpoint failed to initialize."
  group <- either (fail . show) pure (mkRebuildGroupId "response_views")
  runId <- either (fail . Text.unpack) pure (mkRebuildRunId "response-view-replay-test")
  let options = defaultRebuildOptions (RebuildRequest runId "test" "Rebuild the answer-free response view" (GlobalPosition 0))
  rebuilt <- runStore config.store (startCatalogRebuild config.catalog group options)
  case rebuilt of
    Right (Right report) | report.runStatus == RebuildRunPromoted -> pure ()
    _ -> fail ("Response query view rebuild failed: " <> show rebuilt)
  shape <-
    runStore config.store $
      runTransaction $
        Tx.statement () $
          preparable
            "SELECT count(*) FILTER (WHERE state='submitted' AND submitted_path IS NOT NULL), count(*) FILTER (WHERE state='expired' AND submitted_path IS NULL), bool_and(NOT (to_jsonb(view_row) ?| array['answer','answers'])) FROM mondo.responses view_row"
            Encode.noParams
            (Decode.singleRow ((,,) <$> Decode.column (Decode.nonNullable Decode.int8) <*> Decode.column (Decode.nonNullable Decode.int8) <*> Decode.column (Decode.nullable Decode.bool)))
  unless (shape == Right (1, 1, Just True)) (fail "The rebuilt response view changed participation or copied an answer.")
  let readTargets =
        runStore config.store $
          runTransaction $
            Tx.statement () $
              preparable
                ( "SELECT (SELECT jsonb_agg(to_jsonb(a) ORDER BY a.response_id,a.question_id)::text FROM mondo.response_answers a),"
                    <> " (SELECT jsonb_agg(to_jsonb(p) ORDER BY p.response_id,p.question_id)::text FROM mondo.response_path_steps p)"
                )
                Encode.noParams
                (Decode.singleRow ((,) <$> Decode.column (Decode.nonNullable Decode.text) <*> Decode.column (Decode.nonNullable Decode.text)))
  first <- readTargets
  case first of
    Right (answers, steps)
      | Text.isInfixOf "\"value\": true" answers,
        Text.isInfixOf "\"asked\": true" steps,
        not (Text.isInfixOf "\"value\": false" answers) ->
          pure ()
    _ -> fail "The response projection lost a submitted answer or kept an expired draft."

  events <- runStore config.store (readStreamForward (Stream.streamName (Response.responseStreamFor response)) (StreamVersion 0) 3)
  olderSave <- case fmap (filter ((== EventType "AnswersSaved") . (.eventType)) . toList) events of
    Right [saved] -> pure saved
    _ -> fail "The submitted response does not have its fixture save event."
  (identity, writer, _, _, _, _) <- either (fail . Text.unpack) pure resolveResponseViewDelivery
  redelivered <- runStore config.store (deliverResponseView config identity writer olderSave)
  unless (redelivered `elem` [Right CatalogAsyncApplied, Right CatalogAsyncDuplicate]) (fail "The response view rejected harmless redelivery.")
  afterRedelivery <- readTargets
  unless (afterRedelivery == first) (fail "Redelivering an older save changed the submitted projection.")

  legacy <- runStore config.store $ runTransaction $ do
    Tx.sql "TRUNCATE mondo.response_answers, mondo.response_path_steps"
    Tx.sql "UPDATE mondo.responses SET projected_save_count=NULL"
    Tx.sql "UPDATE keiro.keiro_projection_rebuild_groups SET slice_fingerprint='slice-v6:legacy-response-view' WHERE group_id='response_views'"
    Tx.sql "CREATE FUNCTION mondo.interrupt_response_replay() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN RAISE EXCEPTION 'fixture replay interruption'; END $$"
    Tx.sql "CREATE TRIGGER interrupt_response_replay BEFORE INSERT ON mondo.response_answers FOR EACH ROW EXECUTE FUNCTION mondo.interrupt_response_replay()"
  either (fail . show) pure legacy
  interrupted <- try @IOException adopt
  case interrupted of
    Left _ -> pure ()
    Right () -> fail "The interrupted rebuild promoted a partial projection."
  fenced <- Results.instrumentResults config caller instrument Nothing (PageRequest 5 Forward Nothing)
  unless (fenced == Left ResultsUnavailable) (fail "An owner query read a fenced results projection.")
  unblocked <- runStore config.store $ runTransaction $ do
    Tx.sql "DROP TRIGGER interrupt_response_replay ON mondo.response_answers"
    Tx.sql "DROP FUNCTION mondo.interrupt_response_replay()"
  either (fail . show) pure unblocked
  adopt
  adopt
  adopted <- readTargets
  unless (adopted == first) (fail "Catalog adoption failed to rebuild the response answer and path tables.")

countFacts :: Tx.Transaction Int
countFacts =
  Tx.statement () $
    preparable "SELECT count(*) FROM keiro.keiro_outbox" Encode.noParams $
      fromIntegral <$> Decode.singleRow (Decode.column (Decode.nonNullable Decode.int8))
