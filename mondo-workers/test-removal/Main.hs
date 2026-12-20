module Main (main) where

import Control.Concurrent (threadDelay)
import Control.Concurrent.Async (concurrently)
import Control.Monad (forM, forM_, unless, void, when)
import Data.Foldable (toList)
import Data.List (sort)
import Data.Maybe (isJust, isNothing)
import Data.Text (Text)
import Data.Text qualified as Text
import Data.Time (addUTCTime, getCurrentTime)
import Hasql.Decoders qualified as Decode
import Hasql.DynamicStatements.Snippet (Snippet)
import Hasql.DynamicStatements.Snippet qualified as Sql
import Hasql.Encoders qualified as Encode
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
import Mondo.App.Settings (Settings (..), environmentKeys, loadSettings, settingsConfig, settingsValidators)
import Mondo.Instrument.Authoring
import Mondo.Instrument.Command (CreateDecision (..), applyCreateInstrument, prepareCreate)
import Mondo.Instrument.Definition
import Mondo.Instrument.Event (CreateInstrumentData (..))
import Mondo.Instrument.Identity (IdentityPolicy (Attributed), instrumentIdText)
import Mondo.Instrument.PublicAccess (PublicAccessInput (..), validatePublicAccess)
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
import Mondo.Removal.Timer (findRetentionTimer)
import Mondo.Response.Admission (RespondentAccess (SubjectAccess), ResponseAdmission (OpenReceiptConflict))
import Mondo.Response.Admission qualified as Admission
import Mondo.Response.Answer (Answer (TextAnswer))
import Mondo.Response.Authoring
import Mondo.Response.Command (responseStreamFor)
import Mondo.Response.Identity
import Mondo.Response.Opening qualified as Response
import Mondo.Response.Path (AnswerEdit (Enter), AnswerPatch (..), PatchEntry (..))
import Mondo.Response.ReadModel (deliverResponseView, resolveResponseViewDelivery)
import Mondo.Response.Retention (applyResponseRetention, dueResponses)
import Mondo.Response.Visitor
import Mondo.Results.Policy (ProgressTotals (..))
import Mondo.Results.Progress (instrumentProgress)
import Mondo.Results.Reader (ResultsError (MissingResponse))
import Mondo.Results.Responses (responseResult)
import Mondo.Subject (Caller (..), SubjectKind (Agent, Person), SubjectRef, parseSubjectRef)
import Mondo.Workers.Registry (runWorkers)
import Network.HTTP.Types (status204)
import Network.Wai (responseLBS)
import Network.Wai.Handler.Warp (testWithApplication)
import System.Environment (lookupEnv, setEnv)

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
      setEnv "MONDO_VISITOR_LOOKUP_KEY" "removal-test-visitor-lookup-key-32-chars"
      setEnv "OTEL_TRACES_EXPORTER" "none"
      setEnv "OTEL_METRICS_EXPORTER" "none"
      plan <- resolveMondoPlan
      settings <- loadSettings "Prove Mondo hard deletion" settingsConfig (settingsValidators id) environmentKeys >>= require "Fixture settings"
      withAppConfig plan settings $ \config -> do
        verifyRegistry config
        verifyDeletion config
        verifyWorklist config
        verifyVisitorRemoval config
        verifyDiscard config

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

visitorAnswer, visitorEmail :: Text
visitorAnswer = "The visitor fixture answer should vanish 41c7d2."
visitorEmail = "visitor-removal-5e1b@example.org"

-- | A visitor response has no invitation. A timer removes one fixture and the
-- fallback scan the other; a retry with the original key never brings either
-- back, and nothing of them survives in any schema.
verifyVisitorRemoval :: AppConfig -> IO ()
verifyVisitorRemoval config = do
  (owner, form, patch) <- writeVisitorFixture config
  let keys = makeReceiptKeyring "removal-test-fingerprint-key-32-chars" []
      submitAs key = submitVisitorResponse config keys 3600 (VisitorSubmission form.instrument form.revision patch (VisitorKey ExplicitKey key) ViaForm form.access)
      accepted = \case
        Right outcome | not outcome.replayed -> pure outcome.responseId
        other -> fail ("The visitor fixture was not accepted: " <> show other)
  timed <- submitAs "visitor-removal-timer-key" >>= accepted
  scanned <- submitAs "visitor-removal-scan-key" >>= accepted
  let targets = [responseIdText timed, responseIdText scanned]
      needles = [visitorAnswer, visitorEmail] <> targets
      streamsOf = scalar Decode.int8 "SELECT count(*) FROM kiroku.streams WHERE category='response'"
  runWorkers config (eventually config (visitorsProjected targets))
  events <- runStore config.store (readStreamForward (streamName (responseStreamFor timed)) (StreamVersion 0) 3) >>= checked
  (identity, writer, _, _, _, _) <- checked resolveResponseViewDelivery
  let redeliver = forM_ (toList events) $ \event ->
        void (runStore config.store (deliverResponseView config identity writer event) >>= checked)

  -- The timer: advance the stored clock and its timer together. A timer
  -- holding the old clock is stale and removes nothing.
  timer <-
    run config $
      Tx.statement () $
        Sql.toStatement
          ("SELECT timer_id FROM mondo.timer_targets WHERE response_id=" <> Sql.param (responseIdText timed))
          (Decode.singleRow (TimerId <$> column Decode.uuid))
  (_, stage, original) <- run config (findRetentionTimer timer) >>= require "The visitor retention timer is missing."
  early <- applyResponseRetention config timed (Just (stage, original)) >>= checked
  when early (fail "A visitor timer removed a response before it was due.")
  due <-
    run config $ do
      advanced <-
        Tx.statement () $
          Sql.toStatement
            ("UPDATE mondo.response_state SET retention_due_at=statement_timestamp()-interval '1 second' WHERE response_id=" <> Sql.param (responseIdText timed) <> " RETURNING retention_due_at")
            (Decode.singleRow (column Decode.timestamptz))
      execute ("UPDATE mondo.timer_targets SET expected_deadline=" <> Sql.param advanced <> " WHERE response_id=" <> Sql.param (responseIdText timed))
      pure advanced
  stale <- applyResponseRetention config timed (Just (stage, original)) >>= checked
  when stale (fail "A stale visitor timer removed a response.")
  fired <- run config (findRetentionTimer timer) >>= require "The advanced visitor timer is missing."
  unless (fired == (timed, stage, due)) (fail "The visitor timer did not carry the advanced clock.")
  removedByTimer <- applyResponseRetention config timed (Just (stage, due)) >>= checked
  unless removedByTimer (fail "A due visitor timer did not start removal.")

  -- The fallback scan finds the other fixture by its visitor flag.
  run config $
    execute ("UPDATE mondo.response_state SET retention_due_at=statement_timestamp()-interval '1 second' WHERE response_id=" <> Sql.param (responseIdText scanned))
  dueNow <- run config dueResponses
  unless (dueNow == [scanned]) (fail ("The retention scan did not select exactly the due visitor: " <> show dueNow))
  removedByScan <- applyResponseRetention config scanned Nothing >>= checked
  unless removedByScan (fail "The retention scan did not start removal of a visitor.")

  -- Every read drops both at once, with workers paused.
  let ownerCaller = Caller owner Person Nothing False
  forM_ [timed, scanned] $ \response -> do
    found <- responseResult config ownerCaller response
    unless (either (== MissingResponse) (const False) found) (fail "A removed visitor response is still readable.")
  progress <- instrumentProgress config ownerCaller form.instrument
  unless (fmap (.visitorSubmissions) progress == Right (Just 0)) (fail ("Progress still counts a removed visitor: " <> show progress))

  -- During suppression a retry conflicts and history redelivery writes nothing.
  spentDuring <- submitAs "visitor-removal-timer-key"
  unless (spentDuring == Left VisitorKeyConflict) (fail ("A retry during suppression was not refused: " <> show spentDuring))
  -- Answers leave with the physical deletion. A rebuild while the removal is
  -- pending skips them, and a delayed redelivery cannot write them back.
  rebuildVisitorViews "pending"
  redeliver
  spent <-
    run config $
      scalar Decode.int8 "SELECT count(*) FROM mondo.command_receipts WHERE actor_kind='visitor' AND suppressed AND resource_id IS NULL AND command_id IS NULL AND fingerprint IS NULL"
  unless (spent == 2) (fail "Removal did not leave exactly two spent visitor keys.")
  hidden <- run config (scalar Decode.bool ("SELECT NOT EXISTS (SELECT 1 FROM mondo.response_answers WHERE response_id=" <> Sql.param (responseIdText timed) <> ")"))
  unless hidden (fail "Redelivery during suppression recreated a visitor's answers.")

  -- The production removal worker finishes both jobs once it has its
  -- destructive connection; earlier cases drive finishRemoval by hand.
  lookupEnv "DATABASE_URL" >>= require "The fixture database URL is missing." >>= setEnv "MONDO_REMOVAL_DATABASE_URL"
  runWorkers config (eventually config (removalsCompleted targets))
  redeliver
  streams <- run config streamsOf
  spentAfter <- submitAs "visitor-removal-scan-key"
  streamsAfter <- run config streamsOf
  unless (spentAfter == Left VisitorKeyConflict && streamsAfter == streams) (fail ("A retry after deletion recreated a visitor response: " <> show (spentAfter, streams, streamsAfter)))

  -- The spent keys disappear at their original expiry.
  run config $ do
    execute "UPDATE mondo.command_receipts SET expires_at=statement_timestamp() WHERE actor_kind='visitor' AND resource_id IS NULL"
    expireReceipts
  remaining <- run config (scalar Decode.int8 "SELECT count(*) FROM mondo.command_receipts WHERE actor_kind='visitor' AND resource_id IS NULL")
  unless (remaining == 0) (fail "A spent visitor key outlived its expiry.")
  rebuildVisitorViews "completed"
  retained <- scanSchemas config needles
  unless (null retained) (fail ("Visitor removal left fixture data in " <> show retained))
  where
    rebuildVisitorViews phase = forM_ ["response_authority", "response_views"] $ \name -> do
      group <- checked (mkRebuildGroupId name)
      runId <- checked (mkRebuildRunId ("visitor-removal-" <> phase <> "-" <> name))
      let options = defaultRebuildOptions (RebuildRequest runId "test" "Verify visitor removal survives projection replay" (GlobalPosition 0))
      rebuilt <- runStore config.store (startCatalogRebuild config.catalog group options) >>= checked >>= checked
      unless (rebuilt.runStatus == RebuildRunPromoted) (fail ("A visitor removal rebuild did not promote: " <> show rebuilt))

writeVisitorFixture :: AppConfig -> IO (SubjectRef, PublicForm, AnswerPatch)
writeVisitorFixture config = writeVisitorFixtureWith config "Visitor removal fixture" Nothing visitorAnswer visitorEmail

writeVisitorFixtureWith :: AppConfig -> Text -> Maybe Integer -> Text -> Text -> IO (SubjectRef, PublicForm, AnswerPatch)
writeVisitorFixtureWith config name cap sentence address = do
  owner <- require "Visitor fixture owner" (parseSubjectRef "proof-visitor-owner")
  title <- require "Visitor fixture title" (parseInstrumentTitle name)
  comment <- checked (parseQuestionId "question_01h455vb4pex5vsknk084sn031")
  email <- checked (parseQuestionId "question_01h455vb4pex5vsknk084sn032")
  now <- getCurrentTime
  let ownerCaller = Caller owner Person Nothing False
      noReceipt _ _ = pure (Right ())
      definition =
        Definition
          [ Question comment "Describe your visit" (FreeText 200) True Nothing Nothing,
            Question email "Your email" (FormattedText Email) True Nothing Nothing
          ]
          "The owner reads this response."
  prepared <- prepareCreate ownerCaller title Attributed now >>= checked
  created <- applyCreateInstrument config prepared (pure (Right ()))
  unless (created == Created) (fail "The visitor fixture instrument did not create.")
  access <- either (fail . show) pure (validatePublicAccess config.settings.limits (PublicAccessInput (Just True) Nothing Nothing Nothing cap Nothing Nothing))
  let instrument = prepared.instrumentId
      author request expected = do
        decision <- runAuthoring config ownerCaller instrument request noReceipt >>= checked
        unless (decision == expected) (fail "The visitor fixture instrument did not accept authoring.")
  author (SaveDraft definition) (AcceptedDraft 1)
  author (PublishDraft 1 0) (AcceptedRevision 1)
  author (ConfigureInstrument False 1 (Just 1)) AcceptedInstrument
  author (BeginInstrument (InstrumentDeadline Nothing)) AcceptedInstrument
  author (ConfigurePublicAccess access) AcceptedPublicAccess
  form <- readPublicForm config instrument >>= either (fail . show) pure
  pure (owner, form, AnswerPatch [PatchEntry comment (Enter (TextAnswer sentence)), PatchEntry email (Enter (TextAnswer address))])

discardAnswer, discardEmail :: Text
discardAnswer = "The discarded flood answer must vanish 7a90c3."
discardEmail = "discard-flood-3b8e@example.org"

-- | A discard of a window of a thousand visitor responses: who may start
-- it, the checks on the window, suppression in one transaction, deletion in
-- batches of at most a hundred that survives an interruption, an audit that
-- names the instrument and nothing removed, and no trace afterwards.
verifyDiscard :: AppConfig -> IO ()
verifyDiscard config = do
  (owner, form, patch) <- writeVisitorFixtureWith config "Discard fixture" (Just 5000) discardAnswer discardEmail
  agentRef <- require "Discard agent" (parseSubjectRef "proof-discard-agent")
  strangerRef <- require "Discard stranger" (parseSubjectRef "proof-discard-stranger")
  operatorRef <- require "Discard operator" (parseSubjectRef "proof-discard-operator")
  let keys = makeReceiptKeyring "removal-test-fingerprint-key-32-chars" []
      submitAs key = submitVisitorResponse config keys 3600 (VisitorSubmission form.instrument form.revision patch (VisitorKey ExplicitKey key) ViaForm form.access)
      accepted = \case
        Right outcome | not outcome.replayed -> pure outcome.responseId
        other -> fail ("A discard fixture was not accepted: " <> show other)
      ownerCaller = Caller owner Person Nothing False
      -- An agent may discard only for the owner it acts for.
      strangerAgent = Caller agentRef Agent (Just strangerRef) False
      stranger = Caller strangerRef Person Nothing False
      operator = Caller operatorRef Person Nothing True
      instrumentKey = Sql.param (instrumentIdText form.instrument)
      attempt caller target limit claimed = do
        job <- Removal.mintRemovalId >>= checked
        outcome <- run config (Removal.beginRemoval job (Removal.VisitorDiscard caller form.instrument target limit) (const (pure claimed)))
        pure (job, outcome)
      audits = run config (scalar Decode.int8 "SELECT count(*) FROM mondo.removal_audit WHERE cause='discard'")
  from <- addUTCTime (-60) <$> getCurrentTime
  flood <- forM [1 .. 1000 :: Int] $ \index -> submitAs ("discard-flood-key-" <> Text.pack (show index)) >>= accepted
  threadDelay 20000
  to <- getCurrentTime
  firstResponse <- case flood of
    response : _ -> pure response
    [] -> fail "The flood is empty."
  let floodIds = map responseIdText flood
  -- Projected and every fact delivered, so no send is in flight when the
  -- workers stop.
  runWorkers config $
    eventuallyWithin 1200 config $
      scalar Decode.bool $
        "SELECT (SELECT count(DISTINCT response_id)=1000 FROM mondo.response_path_steps WHERE response_id IN (SELECT response_id FROM mondo.response_state WHERE instrument_id="
          <> instrumentKey
          <> ")) AND NOT EXISTS (SELECT 1 FROM mondo.fact_deliveries WHERE instrument_id="
          <> instrumentKey
          <> ")"
  admitted <- run config (scalar Decode.int8 ("SELECT coalesce(sum(count),0)::bigint FROM mondo.public_intake_counts WHERE outcome='accepted' AND instrument_id=" <> instrumentKey))
  unless (admitted == 1000) (fail ("The flood was not counted as admitted: " <> show admitted))

  -- Who may discard, and the checks on the window. None writes an audit.
  previewed <- run config (Removal.countDiscardable form.instrument from to)
  unless (previewed == Just 1000) (fail ("The preview did not count the flood: " <> show previewed))
  future <- addUTCTime 3600 <$> getCurrentTime
  invalid <- run config (Removal.countDiscardable form.instrument to from)
  unless (invalid == Nothing) (fail "A window ending before it starts was previewed.")
  let window expected = Removal.DiscardWindow from to expected
  refusals <-
    sequence
      [ snd <$> attempt strangerAgent (window 1000) 10000 True,
        snd <$> attempt stranger (window 1000) 10000 True,
        snd <$> attempt ownerCaller (Removal.DiscardWindow from future 1000) 10000 True,
        snd <$> attempt ownerCaller (Removal.DiscardWindow to from 1000) 10000 True,
        snd <$> attempt ownerCaller (window 1000) 999 True,
        snd <$> attempt ownerCaller (window 999) 10000 True,
        snd <$> attempt ownerCaller (window 1000) 10000 False
      ]
  let expectedRefusals =
        map Left [Removal.RemovalForbidden, Removal.RemovalForbidden, Removal.RemovalInvalidWindow, Removal.RemovalInvalidWindow, Removal.RemovalTooLarge, Removal.RemovalCountChanged, Removal.RemovalReceiptConflict]
  unless (refusals == expectedRefusals) (fail ("The discard refusals are not as specified: " <> show refusals))
  noAudit <- audits
  unless (noAudit == 0) (fail "A refused discard wrote an audit.")
  -- One response, on its own.
  single <- snd <$> attempt ownerCaller (Removal.DiscardOne firstResponse) 10000 True
  remaining <- case single of
    Right (Just singleJob) -> do
      report <- run config (Removal.readRemoval singleJob) >>= require "The single discard has no audit."
      unless
        (report.cause == "discard" && report.authorizedBy == "owner" && report.instrument == Just (instrumentIdText form.instrument) && report.streamCount == 1)
        (fail ("The single discard's audit is wrong: " <> show report))
      again <- snd <$> attempt ownerCaller (Removal.DiscardOne firstResponse) 10000 True
      unless (again == Left Removal.RemovalTargetMissing) (fail ("A discarded response was found again: " <> show again))
      done <- Removal.finishRemoval config config.store singleJob >>= checked
      unless done (fail "The single discard did not finish in one step.")
      pure 999
    other -> fail ("Discarding one response failed: " <> show other)

  -- The window, by the operator, in one transaction.
  (job, started) <- attempt operator (window remaining) 10000 True
  unless (started == Right (Just job)) (fail ("The window discard did not start: " <> show started))
  suppressed <- run config (Removal.countDiscardable form.instrument from to)
  unless (suppressed == Just 0) (fail "The discarded window is still previewed.")
  progress <- instrumentProgress config ownerCaller form.instrument
  unless (fmap (.visitorSubmissions) progress == Right (Just 0)) (fail ("Progress still counts discarded responses: " <> show progress))
  report <- run config (Removal.readRemoval job) >>= require "The window discard has no audit."
  unless
    (report.cause == "discard" && report.authorizedBy == "operator" && report.streamCount == 999 && isNothing report.completedAt)
    (fail ("The window discard's audit is wrong: " <> show report))
  rescoped <- runStore config.store (runTransaction (execute ("UPDATE mondo.removal_audit SET instrument_id='instrument_other' WHERE removal_id=" <> Sql.param (Removal.removalIdText job))))
  unless (either (const True) (const False) rescoped) (fail "A discard's scope could be changed.")
  empty <- attempt ownerCaller (window 0) 10000 True
  unless (snd empty == Right Nothing) (fail ("An empty window did not discard nothing: " <> show (snd empty)))
  audited <- audits
  unless (audited == 2) (fail ("The empty window wrote an audit: " <> show audited))

  -- Deletion in batches. One step deletes a hundred; an interrupted job
  -- finishes when the worker comes back, a hundred at a time.
  let streamsLeft = run config (scalar Decode.int8 ("SELECT count(*) FROM kiroku.streams WHERE stream_name=ANY(" <> textArray (map ("response-" <>) floodIds) <> ")"))
  before <- streamsLeft
  first <- Removal.finishRemoval config config.store job >>= checked
  afterFirst <- streamsLeft
  when first (fail "The first step completed a thousand-response discard.")
  unless (before == 999 && afterFirst == 899) (fail ("The first batch did not delete exactly a hundred streams: " <> show (before, afterFirst)))
  steps <- resume job afterFirst (20 :: Int)
  unless (all (\step -> step >= 0 && step <= 100) steps && sum steps == 899) (fail ("A batch exceeded a hundred streams: " <> show steps))
  finished <- run config (Removal.readRemoval job) >>= require "The completed discard lost its audit."
  unless
    (isJust finished.completedAt && finished.streamCount == 999 && finished.instrument == Just (instrumentIdText form.instrument))
    (fail ("The completed discard's audit is wrong: " <> show finished))
  columns <-
    run config $
      Tx.statement () $
        Sql.toStatement
          "SELECT key FROM jsonb_object_keys((SELECT to_jsonb(audit) FROM mondo.removal_audit audit WHERE cause='discard' AND completed_at IS NOT NULL AND authorized_by='operator')) key ORDER BY key"
          (Decode.rowList (column Decode.text))
  unless (columns == ["authorized_by", "cause", "completed_at", "instrument_id", "removal_id", "started_at", "verified_count"]) (fail ("The audit holds more than the decision: " <> show columns))
  stillAdmitted <- run config (scalar Decode.int8 ("SELECT coalesce(sum(count),0)::bigint FROM mondo.public_intake_counts WHERE outcome='accepted' AND instrument_id=" <> instrumentKey))
  unless (stillAdmitted == 1000) (fail "A discard lowered the day's admitted count.")

  -- A preview locks nothing: retention that removes a response in the
  -- window changes the count, and a discard stating the old one is refused
  -- until a fresh preview.
  raceFrom <- addUTCTime (-1) <$> getCurrentTime
  late <- forM [1 .. 3 :: Int] $ \index -> submitAs ("discard-race-key-" <> Text.pack (show index)) >>= accepted
  threadDelay 20000
  raceTo <- getCurrentTime
  (lateFirst, lateSecond, lateThird) <- case late of
    [a, b, c] -> pure (a, b, c)
    _ -> fail "The race fixtures are missing."
  stale <- run config (Removal.countDiscardable form.instrument raceFrom raceTo)
  unless (stale == Just 3) (fail ("The race preview is wrong: " <> show stale))
  run config (execute ("UPDATE mondo.response_state SET retention_due_at=statement_timestamp()-interval '1 second' WHERE response_id=" <> Sql.param (responseIdText lateFirst)))
  retainedLate <- applyResponseRetention config lateFirst Nothing >>= checked
  unless retainedLate (fail "Retention did not take the due response.")
  outdated <- snd <$> attempt ownerCaller (Removal.DiscardWindow raceFrom raceTo 3) 10000 True
  unless (outdated == Left Removal.RemovalCountChanged) (fail ("A discard with a stale count was not refused: " <> show outdated))
  fresh <- run config (Removal.countDiscardable form.instrument raceFrom raceTo)
  unless (fresh == Just 2) (fail ("The fresh preview is wrong: " <> show fresh))
  -- Two discards of one response at once: one owns it, the other finds
  -- nothing; and a window discard racing a discard of a response in it
  -- either removes both or is refused, never shares a target.
  (left, right) <- concurrently (snd <$> attempt ownerCaller (Removal.DiscardOne lateSecond) 10000 True) (snd <$> attempt operator (Removal.DiscardOne lateSecond) 10000 True)
  let owned = length [() | Right (Just _) <- [left, right]]
  unless (owned == 1 && Left Removal.RemovalTargetMissing `elem` [left, right]) (fail ("Two discards shared a target: " <> show (left, right)))
  (windowed, alone) <- concurrently (snd <$> attempt ownerCaller (Removal.DiscardWindow raceFrom raceTo 1) 10000 True) (snd <$> attempt operator (Removal.DiscardOne lateThird) 10000 True)
  unless (length [() | Right (Just _) <- [windowed, alone]] == 1) (fail ("A window and a single discard both or neither took the response: " <> show (windowed, alone)))
  owners <- run config (scalar Decode.int8 ("SELECT count(*) FROM mondo.removal_streams WHERE target_id=" <> Sql.param (responseIdText lateThird)))
  unless (owners == 1) (fail ("The raced response has " <> show owners <> " worklist owners."))

  -- A retry under a flood key cannot bring one back.
  replayed <- submitAs "discard-flood-key-7"
  unless (replayed == Left VisitorKeyConflict) (fail ("A discarded visitor's key was accepted again: " <> show replayed))

  -- The workers finish the raced removals; nothing of the flood or the
  -- race survives, even after every projection replays.
  runWorkers config (eventuallyWithin 600 config (scalar Decode.bool "SELECT NOT EXISTS (SELECT 1 FROM mondo.removal_audit WHERE completed_at IS NULL)"))
  let needles = [discardAnswer, discardEmail] <> take 3 floodIds <> take 3 (reverse floodIds)
  rebuildDiscardViews
  retained <- scanSchemas config needles
  unless (null retained) (fail ("The discard left flood data in " <> show retained))
  where
    resume _ 0 _ = fail "The discard did not complete."
    resume job left retries = do
      done <- Removal.finishRemoval config config.store job >>= checked
      now <- run config (scalar Decode.int8 ("SELECT count(*) FROM mondo.removal_streams WHERE NOT deleted AND removal_id=" <> Sql.param (Removal.removalIdText job)))
      if done then pure [left] else (left - now :) <$> resume job now (retries - 1)
    rebuildDiscardViews = forM_ ["response_authority", "response_views"] $ \name -> do
      group <- checked (mkRebuildGroupId name)
      runId <- checked (mkRebuildRunId ("discard-" <> name))
      let options = defaultRebuildOptions (RebuildRequest runId "test" "Verify a discard survives projection replay" (GlobalPosition 0))
      rebuilt <- runStore config.store (startCatalogRebuild config.catalog group options) >>= checked >>= checked
      unless (rebuilt.runStatus == RebuildRunPromoted) (fail ("A discard rebuild did not promote: " <> show rebuilt))

textArray :: [Text] -> Snippet
textArray = Sql.encoderAndParam (Encode.nonNullable (Encode.foldableArray (Encode.nonNullable Encode.text)))

visitorsProjected :: [Text] -> Tx.Transaction Bool
visitorsProjected targets =
  fmap and $
    forM targets $ \target ->
      scalar Decode.bool ("SELECT EXISTS (SELECT 1 FROM mondo.response_path_steps WHERE response_id=" <> Sql.param target <> ")")

removalsCompleted :: [Text] -> Tx.Transaction Bool
removalsCompleted targets =
  fmap and $
    forM targets $ \target ->
      scalar Decode.bool $
        "SELECT NOT EXISTS (SELECT 1 FROM mondo.removal_streams WHERE target_id="
          <> Sql.param target
          <> ") AND NOT EXISTS (SELECT 1 FROM kiroku.streams WHERE stream_name="
          <> Sql.param ("response-" <> target)
          <> ") AND NOT EXISTS (SELECT 1 FROM mondo.removal_audit WHERE completed_at IS NULL)"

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
      definition = Definition [Question question "Describe your experience" (FreeText 200) True Nothing Nothing] "The owner reads this response."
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
eventually = eventuallyWithin 200

eventuallyWithin :: Int -> AppConfig -> Tx.Transaction Bool -> IO ()
eventuallyWithin attempts config = go attempts
  where
    go 0 _ = fail "The proof worker did not settle the projection, outbox and timers."
    go retries predicate = do
      finished <- run config predicate
      unless finished (threadDelay 100000 >> go (retries - 1) predicate)

checked :: (Show e) => Either e a -> IO a
checked = either (fail . show) pure

require :: String -> Maybe a -> IO a
require label = maybe (fail label) pure
