module Main (main) where

import Control.Concurrent (threadDelay)
import Control.Monad (forM_, unless, void, when)
import Data.Foldable (toList)
import Data.List (sort)
import Data.Text (Text)
import Data.Text qualified as Text
import Data.Time (addUTCTime, getCurrentTime)
import Hasql.Decoders qualified as Decode
import Hasql.DynamicStatements.Snippet (Snippet)
import Hasql.DynamicStatements.Snippet qualified as Sql
import Hasql.Transaction qualified as Tx
import Keiro.Connection (qualifyTable)
import Keiro.Projection.Catalog (mkRebuildGroupId)
import Keiro.ReadModel.Rebuild (RebuildRequest (..), RebuildRunReport (runStatus), RebuildRunStatus (RebuildRunPromoted), defaultRebuildOptions, mkRebuildRunId, startCatalogRebuild)
import Keiro.Schema (keiroSchema)
import Keiro.Stream (entityStream, streamName)
import Keiro.Timer (TimerId (..), cancelTimerTx)
import Kiroku.Store.Error (StoreError (HistoryRetentionActive))
import Kiroku.Store.HistoryRetention
import Kiroku.Store.Lifecycle (hardDeleteStream)
import Kiroku.Store.Read (readStreamForward)
import Kiroku.Store.Transaction (runTransaction)
import Kiroku.Store.Types (GlobalPosition (..), StreamVersion (..))
import Mondo.App.Config (AppConfig (..), withAppConfig)
import Mondo.App.Settings (environmentKeys, loadSettings, settingsConfig, settingsValidators)
import Mondo.Instrument.Authoring
import Mondo.Instrument.Command (CreateDecision (..), applyCreateInstrument, prepareCreate)
import Mondo.Instrument.Definition
import Mondo.Instrument.Event (CreateInstrumentData (..))
import Mondo.Instrument.Identity (IdentityPolicy (Attributed))
import Mondo.Instrument.Schedule (InstrumentDeadline (..))
import Mondo.Instrument.Title (parseInstrumentTitle)
import Mondo.Invitation.Audience
import Mondo.Invitation.Command (InvitationId, invitationCategory, invitationIdText)
import Mondo.Invitation.Persistence (InvitationRow (..))
import Mondo.Invitation.Precondition (InvitationAdmission (AdmissionEnded))
import Mondo.Invitation.Timer (cancelInvitationTimers, prepareDeadlineTimer, scheduleDeadline)
import Mondo.Migrations.TestSupport (resolveMondoPlan, withMondoMigratedDatabase)
import Mondo.Postgres.Runner (runStore)
import Mondo.Receipt
import Mondo.Removal qualified as Removal
import Mondo.Response.Admission (RespondentAccess (SubjectAccess), ResponseAdmission (OpenReceiptConflict))
import Mondo.Response.Admission qualified as Admission
import Mondo.Response.Answer (Answer (TextAnswer))
import Mondo.Response.Authoring
import Mondo.Response.Command (responseStreamFor)
import Mondo.Response.Identity
import Mondo.Response.Opening qualified as Response
import Mondo.Response.Path (AnswerEdit (Enter), AnswerPatch (..), PatchEntry (..))
import Mondo.Response.ReadModel (deliverResponseView, resolveResponseViewDelivery)
import Mondo.Response.Retention (applyResponseRetention)
import Mondo.Subject (Caller (..), SubjectKind (Person), parseSubjectRef)
import Mondo.Workers.Registry (runWorkers)
import Network.HTTP.Types (status204)
import Network.Wai (responseLBS)
import Network.Wai.Handler.Warp (testWithApplication)
import System.Environment (setEnv)

markerSubject, markerAnswer :: Text
markerSubject = "fixture-erasure-respondent-08971d"
markerAnswer = "The synthetic response memory should be erased 298ee8."

main :: IO ()
main =
  testWithApplication (pure (\_ done -> done (responseLBS status204 [] ""))) $ \port ->
    withMondoMigratedDatabase $ \url -> do
      setEnv "DATABASE_URL" (Text.unpack url)
      setEnv "MONDO_RECEIPT_FINGERPRINT_KEY" "removal-test-fingerprint-key-32-chars"
      setEnv "MONDO_WEBHOOK_URL" ("http://127.0.0.1:" <> show port <> "/events")
      setEnv "MONDO_WEBHOOK_SIGNING_KEY" "removal-test-webhook-signing-key-32-chars"
      setEnv "OTEL_TRACES_EXPORTER" "none"
      setEnv "OTEL_METRICS_EXPORTER" "none"
      plan <- resolveMondoPlan
      settings <- loadSettings "Prove Mondo hard deletion" settingsConfig (settingsValidators id) environmentKeys >>= require "Fixture settings"
      withAppConfig plan settings $ \config -> do
        verifyRegistry config
        verifyDeletion config
        verifyWorklist config

verifyRegistry :: AppConfig -> IO ()
verifyRegistry config = do
  tables <-
    run config $
      Tx.statement () $
        Sql.toStatement
          "SELECT table_name::text FROM information_schema.tables WHERE table_schema='mondo' AND table_type='BASE TABLE' ORDER BY table_name"
          (Decode.rowList (column Decode.text))
  unless (tables == sort (map fst Removal.removalDrops <> map fst Removal.removalExemptions)) $
    fail "An application table is absent from the removal registry or appears twice."

verifyWorklist :: AppConfig -> IO ()
verifyWorklist config = do
  (invitation, response) <- writeFixture config
  let invite = invitationIdText invitation
      reply = responseIdText response
      stream = streamName (responseStreamFor response)
      needles = [markerSubject, markerAnswer, invite, reply]
  runWorkers config (eventually config (projectedAndSent invite reply))
  subject <- require "Fixture subject" (parseSubjectRef markerSubject)
  let access = SubjectAccess (Caller subject Person Nothing False) invitation
  -- Exercise the append guard against a response whose opening clock ran out.
  run config $
    execute $
      "UPDATE mondo.response_state SET state='in_progress',retention_due_at=statement_timestamp() WHERE response_id=" <> Sql.param reply
  lateWrite <- run config (Admission.writeReservation access)
  case lateWrite of
    Left (Admission.InvitationAdmissionRefused AdmissionEnded) -> pure ()
    _ -> fail "A response write could pass its commit guard after the retention deadline."
  due <-
    run config $
      Tx.statement () $
        Sql.toStatement
          ("UPDATE mondo.response_state SET state='submitted' WHERE response_id=" <> Sql.param reply <> " RETURNING retention_due_at")
          (Decode.singleRow (column Decode.timestamptz))
  staleTimer <- applyResponseRetention config response (Just ("in_progress", due)) >>= checked
  when staleTimer (fail "An opening timer claimed a submitted response.")
  events <- runStore config.store (readStreamForward stream (StreamVersion 0) 3) >>= checked
  unless (length events == 3) (fail "The erasure fixture did not record all response events.")
  -- Reuse the captured events even after the store no longer holds them.
  (identity, writer, _, _, _, _) <- checked resolveResponseViewDelivery
  let redeliver = forM_ (toList events) $ \event ->
        void (runStore config.store (deliverResponseView config identity writer event) >>= checked)
  operator <- require "Fixture operator" (parseSubjectRef "proof-removal-operator")
  job <- Removal.mintRemovalId >>= checked
  let request = Removal.OperatorErasure (Caller operator Person Nothing True) (Removal.EraseSubject Person subject)
  started <- run config (Removal.beginRemoval job request (const (pure True))) >>= checked
  unless (started == Just job) (fail "The erasure did not start.")
  owner <- checked (mkHistoryRetentionLeaseOwner "mondo-worklist-proof")
  reason <- checked (mkHistoryRetentionLeaseReason "Hold the completed read-model history")
  duration <- checked (mkHistoryRetentionLeaseDuration 30)
  lease <- runStore config.store (acquireHistoryRetentionLease (HistoryRetentionLeaseRequest owner reason duration)) >>= checked
  attempted <- Removal.finishRemoval config config.store job >>= checked
  pending <- run config (Removal.readRemoval job)
  case pending of
    Just report | not attempted && report.waitingOnLease && report.completedAt == Nothing -> pure ()
    _ -> fail "The durable worklist did not wait on the Kiroku lease."
  _ <- runStore config.store (releaseHistoryRetentionLease (HistoryRetentionLeaseHandle lease.leaseId owner)) >>= checked
  rebuildAll "pending"
  redeliver
  hidden <-
    run config $
      scalar Decode.bool $
        "SELECT NOT EXISTS (SELECT 1 FROM mondo.response_answers WHERE response_id="
          <> Sql.param reply
          <> ") AND NOT EXISTS (SELECT 1 FROM mondo.invitation_identity WHERE invitation_id="
          <> Sql.param invite
          <> ")"
  unless hidden (fail "History replay recreated a target from the active worklist.")
  -- Simulate interruption after the first hard delete and before marking its target.
  interrupted <- runStore config.store (hardDeleteStream stream) >>= checked
  _ <- require "The response was missing before the first physical deletion." interrupted
  beforeResume <- run config (Removal.readRemoval job) >>= require "The interrupted worklist lost its audit."
  unless (beforeResume.completedAt == Nothing && beforeResume.streamCount == 2) (fail "An interrupted removal changed its audit.")
  completed <- Removal.finishRemoval config config.store job >>= checked
  unless completed (fail "Removing the lease did not allow cleanup to resume.")
  afterResume <- run config (Removal.readRemoval job) >>= require "The completed worklist lost its audit."
  unless (afterResume.completedAt /= Nothing && afterResume.streamCount == 2) (fail "The audit did not count both verified deletions.")
  rebuildAll "completed"
  redeliver
  retained <- scanSchemas config needles
  unless (null retained) (fail ("The removal worklist left fixture data in " <> show retained))
  where
    rebuildAll phase = forM_ ["instrument_authority", "instrument_views", "invitation_authority", "invitation_views", "response_authority", "response_views"] $ \name -> do
      group <- checked (mkRebuildGroupId name)
      runId <- checked (mkRebuildRunId ("removal-" <> phase <> "-" <> name))
      let options = defaultRebuildOptions (RebuildRequest runId "test" "Verify removal survives projection replay" (GlobalPosition 0))
      rebuilt <- runStore config.store (startCatalogRebuild config.catalog group options) >>= checked >>= checked
      unless (rebuilt.runStatus == RebuildRunPromoted) (fail ("A removal rebuild did not promote: " <> show rebuilt))

verifyDeletion :: AppConfig -> IO ()
verifyDeletion config = do
  (invitation, response) <- writeFixture config
  let invite = invitationIdText invitation
      reply = responseIdText response
      needles = [markerSubject, markerAnswer, invite, reply]
      invitationStream = streamName (entityStream invitationCategory invite)
      responseStream = streamName (responseStreamFor response)
  pending <- scanSchemas config needles
  runWorkers config (eventually config (projectedAndSent invite reply))
  projected <- scanSchemas config needles
  unless (all (`elem` (pending <> projected)) [("kiroku", "events"), ("mondo", "response_answers"), ("mondo", "timer_targets"), ("mondo", "fact_deliveries")]) $
    fail "The proof did not put respondent data in each expected store."
  run config $ do
    Tx.sql "CREATE TABLE mondo.fixture_removal_decision (authorized_role text NOT NULL, decided_at timestamptz NOT NULL)"
    Tx.sql "INSERT INTO mondo.fixture_removal_decision VALUES ('fixture operator',statement_timestamp())"
    cancelInvitationTimers invitation
    dropApplicationRows invite reply
  owner <- checked (mkHistoryRetentionLeaseOwner "mondo-removal-proof")
  reason <- checked (mkHistoryRetentionLeaseReason "Protect the fixture history during removal")
  duration <- checked (mkHistoryRetentionLeaseDuration 30)
  lease <- runStore config.store (acquireHistoryRetentionLease (HistoryRetentionLeaseRequest owner reason duration)) >>= checked
  blocked <- runStore config.store (hardDeleteStream responseStream)
  case blocked of
    Left HistoryRetentionActive {} -> pure ()
    _ -> fail "A live history retention lease did not block hard deletion."
  released <- runStore config.store (releaseHistoryRetentionLease (HistoryRetentionLeaseHandle lease.leaseId owner)) >>= checked
  case released of
    HistoryRetentionReleased _ -> pure ()
    _ -> fail "The fixture lease was not released."
  forM_ [responseStream, invitationStream] $ \stream -> do
    erased <- runStore config.store (hardDeleteStream stream) >>= checked
    _ <- require "The fixture stream was missing" erased
    repeated <- runStore config.store (hardDeleteStream stream) >>= checked
    unless (repeated == Nothing) (fail "Repeating a hard delete found the stream again.")
  retained <- scanSchemas config needles
  unless (null retained) (fail ("Hard deletion left fixture data in " <> show retained))

writeFixture :: AppConfig -> IO (InvitationId, ResponseId)
writeFixture config = do
  owner <- require "Fixture owner" (parseSubjectRef "proof-instrument-owner")
  subject <- require "Fixture subject" (parseSubjectRef markerSubject)
  title <- require "Fixture title" (parseInstrumentTitle "Removal fixture")
  question <- checked (parseQuestionId "question_01h455vb4pex5vsknk084sn021")
  issueKey <- require "Issuer request key" (parseRequestKey "removal-proof-invite")
  responseKey <- require "Response request key" (parseRequestKey "removal-proof-respond")
  now <- getCurrentTime
  let ownerCaller = Caller owner Person Nothing False
      recipient = Caller subject Person Nothing False
      noReceipt _ _ = pure (Right ())
      keys = makeReceiptKeyring "removal-test-fingerprint-key-32-chars" []
      definition = Definition [Question question "Describe your experience" (FreeText 200) True Nothing] "The owner reads this response."
  prepared <- prepareCreate ownerCaller title Attributed now >>= checked
  created <- applyCreateInstrument config prepared (pure (Right ()))
  unless (created == Created) (fail "The fixture instrument did not create.")
  let instrument = prepared.instrumentId
      author request expected = do
        decision <- runAuthoring config ownerCaller instrument request noReceipt >>= checked
        unless (decision == expected) (fail "The fixture instrument did not accept authoring.")
  author (SaveDraft definition) (AcceptedDraft 1)
  author (PublishDraft 1 0) (AcceptedRevision 1)
  author (ConfigureInstrument False 1 (Just 90)) AcceptedInstrument
  author (BeginInstrument (InstrumentDeadline Nothing)) AcceptedInstrument
  audience <- checked (canonicalAudience 1 [audienceSubject Person subject])
  members <- issueAudience config keys 3600 ownerCaller issueKey instrument (Just (addUTCTime 3600 now)) audience >>= checked
  invitation <- case members of
    [(_, Right member)] -> pure member.invitation.invitationId
    _ -> fail "The fixture invitation did not issue."
  let access = SubjectAccess recipient invitation
      input = ReceiptInput (BearerActor recipient) responseKey "open-response" (Just (invitationIdText invitation)) ["1", "api", ""]
      claim command response = do
        result <- claimReceipt keys 3600 input command (responseIdText response)
        pure (if result == Claimed then Right () else Left OpenReceiptConflict)
  opened <- Response.openResponse config access (Just 1) ViaApi (RunReference Nothing) claim >>= checked
  response <- case opened of
    Response.Opened identifier -> pure identifier
    _ -> fail "The fixture response did not open."
  let patch = AnswerPatch [PatchEntry question (Enter (TextAnswer markerAnswer))]
  saved <- saveRespondentAnswers config access 0 patch noReceipt >>= checked
  unless (saved == 1) (fail "The fixture answer did not save.")
  submitRespondentResponse config access 1 noReceipt >>= checked
  due <- prepareDeadlineTimer invitation (addUTCTime (-10) now)
  run config (scheduleDeadline due)
  pure (invitation, response)

projectedAndSent :: Text -> Text -> Tx.Transaction Bool
projectedAndSent invitation response =
  scalar Decode.bool $
    "SELECT EXISTS (SELECT 1 FROM mondo.invitations WHERE invitation_id="
      <> Sql.param invitation
      <> ")"
      <> " AND EXISTS (SELECT 1 FROM mondo.response_path_steps WHERE response_id="
      <> Sql.param response
      <> ")"
      <> " AND (SELECT count(*) FROM "
      <> Sql.sql (qualifyTable keiroSchema "keiro_outbox")
      <> " WHERE status='sent')>=3"
      <> " AND (SELECT count(*) FROM mondo.timer_targets WHERE invitation_id="
      <> Sql.param invitation
      <> ")=1"

dropApplicationRows :: Text -> Text -> Tx.Transaction ()
dropApplicationRows invitation response = do
  responseTimers <-
    Tx.statement () $
      Sql.toStatement
        ("DELETE FROM mondo.timer_targets WHERE response_id=" <> Sql.param response <> " RETURNING timer_id")
        (Decode.rowList (TimerId <$> column Decode.uuid))
  forM_ responseTimers (void . cancelTimerTx)
  execute $
    "DELETE FROM mondo.command_receipts WHERE actor_subject="
      <> Sql.param markerSubject
      <> " OR resource_id IN ("
      <> Sql.param invitation
      <> ","
      <> Sql.param response
      <> ")"
      <> " OR command_id IN (SELECT parent_command_id FROM mondo.invitation_receipt_members WHERE invitation_id="
      <> Sql.param invitation
      <> ")"
  execute ("DELETE FROM mondo.fact_deliveries WHERE invitation_id=" <> Sql.param invitation <> " OR response_id=" <> Sql.param response)
  forM_ ["response_answers", "response_path_steps", "responses", "response_state", "response_identity"] $ \table ->
    dropRows table "response_id" response
  forM_ ["invitation_links", "invitations", "invitation_identity"] $ \table ->
    dropRows table "invitation_id" invitation
  where
    dropRows table key value = execute ("DELETE FROM " <> Sql.sql (qualifyTable "mondo" table) <> " WHERE " <> Sql.sql key <> "=" <> Sql.param value)

execute :: Snippet -> Tx.Transaction ()
execute query = Tx.statement () (Sql.toStatement query Decode.noResult)

scanSchemas :: AppConfig -> [Text] -> IO [(Text, Text)]
scanSchemas config needles = run config $ do
  relations <-
    Tx.statement () $
      Sql.toStatement
        "SELECT table_schema::text,table_name::text FROM information_schema.tables WHERE table_schema IN ('kiroku','keiro','mondo') AND table_type='BASE TABLE'"
        (Decode.rowList ((,) <$> column Decode.text <*> column Decode.text))
  fmap concat $ traverse scan relations
  where
    scan relation@(schema, table) = do
      found <- traverse (findNeedle schema table) needles
      pure [relation | or found]
    findNeedle schema table needle =
      scalar Decode.bool $
        "SELECT EXISTS (SELECT 1 FROM "
          <> Sql.sql (qualifyTable schema table)
          <> " item"
          <> " WHERE strpos(to_jsonb(item)::text,"
          <> Sql.param needle
          <> ")>0"
          <> " OR strpos(to_jsonb(item)::text,encode(convert_to("
          <> Sql.param needle
          <> ",'UTF8'),'hex'))>0)"

scalar :: Decode.Value a -> Snippet -> Tx.Transaction a
scalar decoder query = Tx.statement () (Sql.toStatement query (Decode.singleRow (column decoder)))

column :: Decode.Value a -> Decode.Row a
column = Decode.column . Decode.nonNullable

run :: AppConfig -> Tx.Transaction a -> IO a
run config transaction = runStore config.store (runTransaction transaction) >>= checked

eventually :: AppConfig -> Tx.Transaction Bool -> IO ()
eventually config = go (200 :: Int)
  where
    go 0 _ = fail "The proof worker did not settle the projection, outbox and timers."
    go retries predicate = do
      finished <- run config predicate
      unless finished (threadDelay 100000 >> go (retries - 1) predicate)

checked :: (Show e) => Either e a -> IO a
checked = either (fail . show) pure

require :: String -> Maybe a -> IO a
require label = maybe (fail label) pure
