-- | The owner's and the operator's discard of visitor responses over HTTP,
-- against an isolated store. No worker runs: the test projects responses
-- with a rebuild and finishes removals itself, as the worker would.
module Main (main) where

import Control.Concurrent (threadDelay)
import Control.Monad (forM, forM_, unless)
import Crypto.Hash (Digest, SHA256, hash)
import Data.Aeson (Value (..), eitherDecode, encode, object, (.=))
import Data.Aeson.Key qualified as Key
import Data.Aeson.KeyMap qualified as KeyMap
import Data.ByteString (ByteString)
import Data.ByteString.Lazy qualified as Lazy
import Data.Text (Text)
import Data.Text qualified as Text
import Data.Text.Encoding qualified as Text
import Data.Time (UTCTime, addUTCTime, getCurrentTime)
import Data.Time.Format.ISO8601 (iso8601Show)
import Hasql.Decoders qualified as Decode
import Hasql.DynamicStatements.Snippet (Snippet)
import Hasql.DynamicStatements.Snippet qualified as Sql
import Hasql.Transaction qualified as Tx
import Keiro.Projection.Catalog (mkRebuildGroupId)
import Keiro.ReadModel.Rebuild
import Kiroku.Store.Subscription (initializeSubscriptionCheckpoint)
import Kiroku.Store.Subscription.Types (MissingCheckpointPolicy (FromBeginning), SubscriptionName (..))
import Kiroku.Store.Transaction (runTransaction)
import Kiroku.Store.Types (GlobalPosition (..))
import Mondo.App.Config (AppConfig (..), withAppConfig)
import Mondo.App.Settings (Limits (..), Settings (..), environmentKeys, loadSettings, settingsConfig, settingsValidators)
import Mondo.Instrument.Authoring
import Mondo.Instrument.Command (CreateDecision (..), applyCreateInstrument, prepareCreate)
import Mondo.Instrument.Definition
import Mondo.Instrument.Event (CreateInstrumentData (..))
import Mondo.Instrument.Identity (IdentityPolicy (Attributed), InstrumentId, instrumentIdText)
import Mondo.Instrument.PublicAccess (PublicAccessInput (..), validatePublicAccess)
import Mondo.Instrument.Schedule (InstrumentDeadline (..))
import Mondo.Instrument.Title (parseInstrumentTitle)
import Mondo.Invitation.Audience
import Mondo.Invitation.Command (invitationIdText)
import Mondo.Invitation.Persistence (InvitationRow (..))
import Mondo.Migrations.TestSupport (resolveMondoPlan, withMondoMigratedDatabase)
import Mondo.Postgres.Runner (runStore)
import Mondo.Receipt
import Mondo.Removal qualified as Removal
import Mondo.Response.Admission (RespondentAccess (SubjectAccess), ResponseAdmission (OpenReceiptConflict))
import Mondo.Response.Answer (Answer (TextAnswer))
import Mondo.Response.Authoring
import Mondo.Response.Identity
import Mondo.Response.Opening qualified as Response
import Mondo.Response.Path (AnswerEdit (Enter), AnswerPatch (..), PatchEntry (..))
import Mondo.Response.Retention (applyResponseRetention)
import Mondo.Response.Visitor
import Mondo.Results.Policy (ProgressTotals (..))
import Mondo.Results.Progress (instrumentProgress)
import Mondo.Results.Query (InstrumentResults (..), instrumentResults)
import Mondo.Subject (Caller (..), SubjectKind (Person), SubjectRef, parseSubjectRef)
import Network.HTTP.Types (methodGet, methodPost)
import Network.HTTP.Types.Status (statusCode)
import Network.Wai (Application)
import Network.Wai.Test (SResponse (..))
import Relay.Pagination (Direction (Forward), PageRequest (..))
import ResponseHttpFixture (sendJsonAs, withFixtureAppTokens)
import System.Environment (setEnv)

fingerprintSecret :: Text
fingerprintSecret = "discard-test-fingerprint-key-32-chars"

-- | The answers every visitor fixture gives.
sentence, address :: Text
sentence = "The discarded visitor counted lanterns 5c21e."
address = "discarded-visitor-5c21e@example.org"

ownerToken, agentToken, otherToken, otherAgentToken, operatorToken :: ByteString
ownerToken = "mondo-discard-owner-token"
agentToken = "mondo-discard-agent-token"
otherToken = "mondo-discard-other-token"
otherAgentToken = "mondo-discard-other-agent-token"
operatorToken = "mondo-discard-operator-token"

tokenEntries :: String
tokenEntries =
  Text.unpack . Text.decodeUtf8 . Lazy.toStrict . encode $
    [ entry ownerToken "person:discard-owner" "person" Nothing False,
      entry agentToken "agent:discard-agent" "agent" (Just "person:discard-owner") False,
      entry otherToken "person:discard-other" "person" Nothing False,
      entry otherAgentToken "agent:discard-other-agent" "agent" (Just "person:discard-other") False,
      entry operatorToken "person:discard-operator" "person" Nothing True
    ]
  where
    entry :: ByteString -> Text -> Text -> Maybe Text -> Bool -> Value
    entry token subject kind actsFor operator =
      object
        ( ["sha256" .= show (hash token :: Digest SHA256), "subject" .= subject, "kind" .= kind]
            <> maybe [] (\owner -> ["actsFor" .= owner]) actsFor
            <> ["operator" .= True | operator]
        )

main :: IO ()
main =
  withMondoMigratedDatabase $ \url -> do
    setEnv "DATABASE_URL" (Text.unpack url)
    setEnv "MONDO_REMOVAL_DATABASE_URL" (Text.unpack url)
    setEnv "MONDO_RECEIPT_FINGERPRINT_KEY" (Text.unpack fingerprintSecret)
    setEnv "MONDO_VISITOR_LOOKUP_KEY" "discard-test-visitor-lookup-key-32-chars"
    -- Facts are recorded for delivery, and nothing sends them.
    setEnv "MONDO_WEBHOOK_URL" "http://127.0.0.1:9/events"
    setEnv "MONDO_WEBHOOK_SIGNING_KEY" "discard-test-webhook-signing-key-32-chars"
    setEnv "OTEL_TRACES_EXPORTER" "none"
    setEnv "OTEL_METRICS_EXPORTER" "none"
    settings <- loadSettings "Exercise visitor discards" settingsConfig (settingsValidators id) environmentKeys >>= require "The discard test requires settings."
    plan <- resolveMondoPlan
    withAppConfig plan settings $ \config ->
      withFixtureAppTokens config tokenEntries $ \app -> do
        let small = config {settings = config.settings {limits = config.settings.limits {discardResponses = 2}}}
        withFixtureAppTokens small tokenEntries $ \limited ->
          verifyDiscards config app limited

verifyDiscards :: AppConfig -> Application -> Application -> IO ()
verifyDiscards config app limited = do
  owner <- require "Owner" (parseSubjectRef "person:discard-owner")
  let ownerCaller = Caller owner Person Nothing False
      keys = makeReceiptKeyring fingerprintSecret []
  (main', mainForm, patch) <- writePublicInstrument config owner "Discard fixture"
  (other, otherForm, _) <- writePublicInstrument config owner "Other discard fixture"
  let submitTo form key = submitVisitorResponse config keys 3600 (VisitorSubmission form.instrument form.revision patch (VisitorKey ExplicitKey key) ViaForm form.access)
      accepted = \case
        Right outcome | not outcome.replayed -> pure outcome.responseId
        other' -> fail ("A visitor fixture was not accepted: " <> show other')
      timedVisitor form key = do
        before <- getCurrentTime
        threadDelay 20000
        response <- submitTo form key >>= accepted
        pure (before, response)
  -- Five visitor responses a few milliseconds apart, and one invited one.
  timed <- forM [1 .. 5 :: Int] $ \index -> timedVisitor mainForm ("discard-visitor-key-" <> Text.pack (show index))
  let visitors = map snd timed
  (v1, v2, v4) <- case visitors of
    [a, b, _, d, _] -> pure (a, b, d)
    _ -> fail "The visitor fixtures are missing."
  (beforeV2, beforeV5) <- case map fst timed of
    [_, b, _, _, e] -> pure (b, e)
    _ -> fail "The visitor times are missing."
  invited <- writeInvitedResponse config keys owner main'
  others <- forM [1 .. 3 :: Int] $ \index -> submitTo otherForm ("discard-other-key-" <> Text.pack (show index)) >>= accepted
  (o1, o2, o3) <- case others of
    [a, b, c] -> pure (a, b, c)
    _ -> fail "The other fixtures are missing."
  -- Project every response; every fact stays undelivered.
  rebuild config "response_views" "discard-view-initial"
  projected <- run config (scalar Decode.int8 "SELECT count(DISTINCT response_id) FROM mondo.response_path_steps")
  unless (projected == 9) (fail ("The fixtures were not projected: " <> show projected))
  outboxBefore <- run config (scalar Decode.int8 "SELECT count(*) FROM keiro.keiro_outbox")
  counts config ownerCaller main' (6, 5)

  let base instrument = "/instruments/" <> Text.encodeUtf8 (instrumentIdText instrument) <> "/visitor-responses"
      one instrument response = base instrument <> "/" <> Text.encodeUtf8 (responseIdText response) <> "/discard"
      windowPath instrument = base instrument <> "/discards"
      preview instrument from to = base instrument <> "/discards/preview?submittedFrom=" <> stamp from <> "&submittedTo=" <> stamp to
      status instrument removal = base instrument <> "/discards/" <> Text.encodeUtf8 removal
      windowBody from to expected = Just (object ["submittedFrom" .= from, "submittedTo" .= to, "expectedCount" .= (expected :: Int)])
      as token = sendJsonAs token app

  -- One response by its owner: suppressed at once, with the workers paused.
  single <- as ownerToken methodPost (one main' v1) (Just "discard-single-key-0001") Nothing
  (r1, count1) <- started 202 single
  unless (count1 == 1) (fail "A single discard did not count one response.")
  counts config ownerCaller main' (5, 4)
  again <- as ownerToken methodPost (one main' v1) (Just "discard-single-key-0001") Nothing
  (r1Again, _) <- started 202 again
  unless (r1Again == r1) (fail "A retry under the same key started another discard.")
  as ownerToken methodPost (one main' v2) (Just "discard-single-key-0001") Nothing >>= expectProblem 409 "request_key_conflict"
  as ownerToken methodPost (one main' invited) (Just "discard-invited-key-0001") Nothing >>= expectProblem 409 "response_not_discardable"
  counts config ownerCaller main' (5, 4)
  as ownerToken methodPost (one main' o1) (Just "discard-crossed-key-0001") Nothing >>= expectProblem 404 "response_not_found"

  -- Another owner, as a person or through an agent, finds no instrument.
  now <- getCurrentTime
  forM_ [(otherToken, 404, "instrument_not_found"), (otherAgentToken, 404, "instrument_not_found")] $ \(token, code, problem) -> do
    sendJsonAs token app methodGet (preview main' beforeV2 now) Nothing Nothing >>= expectProblem code problem
    sendJsonAs token app methodPost (windowPath main') (Just "discard-refused-key-0001") (windowBody beforeV2 now 1) >>= expectProblem code problem
    sendJsonAs token app methodPost (one main' v2) (Just "discard-refused-key-0002") Nothing >>= expectProblem code problem
    sendJsonAs token app methodGet (status main' r1) Nothing Nothing >>= expectProblem code problem

  -- An agent acting for the owner reads the owner's discard, and discards a
  -- window of three: a stale count is refused, the right one discards.
  agentStatus <- as agentToken methodGet (status main' r1) Nothing Nothing
  unless (statusCode agentStatus.simpleStatus == 200) (fail ("The owner's agent could not read a discard: " <> show agentStatus.simpleBody))
  previewed <- as agentToken methodGet (preview main' beforeV2 beforeV5) Nothing Nothing
  unless (jsonField "count" previewed == Just (Number 3)) (fail ("The preview did not count three: " <> show previewed.simpleBody))
  as agentToken methodPost (windowPath main') (Just "discard-window-key-0001") (windowBody beforeV2 beforeV5 2) >>= expectProblem 409 "discard_count_changed"
  counts config ownerCaller main' (5, 4)
  window <- as agentToken methodPost (windowPath main') (Just "discard-window-key-0002") (windowBody beforeV2 beforeV5 3)
  (r3, count3) <- started 202 window
  unless (count3 == 3) (fail "The window discard did not count three responses.")
  counts config ownerCaller main' (2, 1)
  -- The audit records the agent's role and nothing of who it is.
  agentAudit <- run config (scalar Decode.text ("SELECT cause||'/'||authorized_by FROM mondo.removal_audit WHERE removal_id=" <> Sql.param r3))
  unless (agentAudit == "discard/owner-agent") (fail ("The agent's discard was recorded as " <> show agentAudit))
  future <- addUTCTime 3600 <$> getCurrentTime
  as ownerToken methodPost (windowPath main') (Just "discard-future-key-0001") (windowBody beforeV2 future 1) >>= expectProblem 400 "invalid_request"
  as ownerToken methodGet (preview main' beforeV2 future) Nothing Nothing >>= expectProblem 400 "invalid_request"
  allOthers <- getCurrentTime
  let longAgo = addUTCTime (-86400) allOthers
  sendJsonAs ownerToken limited methodPost (windowPath other) (Just "discard-large-key-0001") (windowBody longAgo allOthers 3) >>= expectProblem 422 "discard_too_large"
  -- An empty window answers zero and writes no audit, also when retried.
  auditsBefore <- run config (scalar Decode.int8 "SELECT count(*) FROM mondo.removal_audit")
  forM_ [1 :: Int, 2] $ \_ -> do
    empty <- as ownerToken methodPost (windowPath main') (Just "discard-empty-key-0001") (windowBody longAgo (addUTCTime (-3600) allOthers) 0)
    unless (statusCode empty.simpleStatus == 200 && jsonField "count" empty == Just (Number 0)) (fail ("An empty window did not answer zero: " <> show empty))
  auditsAfter <- run config (scalar Decode.int8 "SELECT count(*) FROM mondo.removal_audit")
  unless (auditsAfter == auditsBefore) (fail "An empty window wrote an audit.")
  -- A submission admitted after a discard survives it.
  -- Results count it once the paused workers project it.
  (_, survivor) <- timedVisitor mainForm "discard-survivor-key-0001"
  counts config ownerCaller main' (2, 2)
  outboxAfter <- run config (scalar Decode.int8 "SELECT count(*) FROM keiro.keiro_outbox")
  unless (outboxAfter == outboxBefore + 1) (fail ("A discard published a fact: " <> show (outboxBefore, outboxAfter)))

  -- The survivor's fact is undelivered. Discarding it blocks the fact; a
  -- send already claimed holds the deletion back until it finishes.
  as ownerToken methodPost (one main' survivor) (Just "discard-survivor-key-0002") Nothing >>= started 202 >>= \(r6, _) -> do
    blocked <- run config (scalar Decode.bool ("SELECT bool_and(blocked_for_removal) FROM mondo.fact_deliveries WHERE response_id=" <> Sql.param (responseIdText survivor)))
    unless blocked (fail "The discarded response's fact was not blocked.")
    job <- either (fail . show) pure (Removal.parseRemovalId r6)
    -- The projection has seen the suppression, so only the send holds it.
    rebuild config "response_views" "discard-view-held"
    run config (execute ("UPDATE mondo.fact_deliveries SET sending_until=statement_timestamp()+interval '1 hour' WHERE response_id=" <> Sql.param (responseIdText survivor)))
    let streamPresent = run config (scalar Decode.bool ("SELECT EXISTS (SELECT 1 FROM kiroku.streams WHERE stream_name=" <> Sql.param ("response-" <> responseIdText survivor) <> ")"))
    held <- Removal.finishRemoval config config.store job >>= either (fail . show) pure
    present <- streamPresent
    unless (not held && present) (fail "Deletion did not wait for a claimed send.")
    run config (execute ("UPDATE mondo.fact_deliveries SET sending_until=NULL WHERE response_id=" <> Sql.param (responseIdText survivor)))
    _ <- Removal.finishRemoval config config.store job >>= either (fail . show) pure
    deleted <- not <$> streamPresent
    unless deleted (fail "Deletion did not proceed once the send finished.")

  -- Status: pending while the workers are paused; the key of a discarded
  -- visitor recreates nothing.
  pending <- as ownerToken methodGet (status main' r1) Nothing Nothing
  unless
    (jsonField "state" pending == Just (String "pending") && jsonField "cause" pending == Just (String "discard") && jsonField "count" pending == Just (Number 1))
    (fail ("The pending status is wrong: " <> show pending.simpleBody))
  replay <- submitTo mainForm "discard-visitor-key-1"
  unless (replay == Left VisitorKeyConflict) (fail ("A discarded visitor's key was accepted during removal: " <> show replay))

  -- The operator discards on an instrument they do not own, and erases one
  -- visitor response by its identifier.
  byOperator <- as operatorToken methodPost (one other o2) (Just "discard-operator-key-0001") Nothing
  (rOperator, _) <- started 202 byOperator
  authority <- run config (scalar Decode.text ("SELECT cause||'/'||authorized_by FROM mondo.removal_audit WHERE removal_id=" <> Sql.param rOperator))
  unless (authority == "discard/operator") (fail ("The operator's discard is recorded as " <> show authority))
  erased <- as operatorToken methodPost "/operator/erasures" (Just "erase-visitor-key-0001") (Just (object ["responseId" .= responseIdText o3]))
  unless (statusCode erased.simpleStatus == 202) (fail ("The operator could not erase a visitor response: " <> show erased))
  erasedId <- maybe (fail "The erasure has no removal.") pure (jsonText "removalId" erased)
  erasure <- run config (scalar Decode.text ("SELECT cause||'/'||authorized_by FROM mondo.removal_audit WHERE removal_id=" <> Sql.param erasedId))
  unless (erasure == "erasure/operator") (fail ("The visitor erasure is recorded as " <> show erasure))
  unknownErasure <- as operatorToken methodPost "/operator/erasures" (Just "erase-visitor-key-0002") (Just (object ["responseId" .= responseIdText v1]))
  unless (statusCode unknownErasure.simpleStatus == 200) (fail ("Erasing a removed visitor response did not answer no target: " <> show unknownErasure))
  as ownerToken methodPost (one main' invited) (Just "discard-invited-key-0002") Nothing >>= expectProblem 409 "response_not_discardable"

  -- Retention of another instrument's response: its removal is not a
  -- discard, so neither status route shows it.
  run config (execute ("UPDATE mondo.response_state SET retention_due_at=statement_timestamp()-interval '1 second' WHERE response_id=" <> Sql.param (responseIdText o1)))
  _ <- applyResponseRetention config o1 Nothing
  retention <- run config (scalar Decode.text "SELECT removal_id FROM mondo.removal_audit WHERE cause='retention'")
  as ownerToken methodGet (status other retention) Nothing Nothing >>= expectProblem 404 "removal_not_found"
  as ownerToken methodGet (status other r1) Nothing Nothing >>= expectProblem 404 "removal_not_found"

  -- Every removal is finished, one batch at a time, as the worker would.
  finishAll config
  forM_ [(r1, 1), (r3, 3)] $ \(removal, expected) -> do
    complete <- as ownerToken methodGet (status main' removal) Nothing Nothing
    unless
      (jsonField "state" complete == Just (String "complete") && jsonField "count" complete == Just (Number expected))
      (fail ("A completed discard's status is wrong: " <> show complete.simpleBody))
  retried <- as ownerToken methodPost (one main' v1) (Just "discard-single-key-0001") Nothing
  (r1Late, count1Late) <- started 202 retried
  unless (r1Late == r1 && count1Late == 1) (fail "A retry after completion did not recover the discard.")
  replayAfter <- submitTo mainForm "discard-visitor-key-4"
  unless (replayAfter == Left VisitorKeyConflict) (fail ("A discarded visitor's key was accepted after removal: " <> show replayAfter))
  -- The fifth visitor response and the invited one remain.
  counts config ownerCaller main' (2, 1)
  -- Nothing of the discarded responses remains. Their answers are the
  -- same as those of the responses kept, so the scan looks for their
  -- identifiers, which every row about them carries.
  retained <- scanSchemas config (map responseIdText [v1, v2, v4, survivor, o2, o3])
  unless (null retained) (fail ("Discarded data remains in " <> show retained))
  where
    stamp :: UTCTime -> ByteString
    stamp = Text.encodeUtf8 . Text.replace "+" "%2B" . Text.pack . iso8601Show

-- | The instrument's total responses and visitor submissions, as the owner
-- reads them.
counts :: AppConfig -> Caller -> InstrumentId -> (Integer, Integer) -> IO ()
counts config caller instrument (total, visitors) = do
  results <- instrumentResults config caller instrument Nothing (PageRequest 5 Forward Nothing)
  progress <- instrumentProgress config caller instrument
  unless
    (fmap (.responses) results == Right (Just (fromIntegral total)) && fmap (.visitorSubmissions) progress == Right (Just (fromIntegral visitors)))
    (fail ("Expected " <> show (total, visitors) <> " responses and visitor submissions, found " <> show (fmap (.responses) results, fmap (.visitorSubmissions) progress)))

started :: Int -> SResponse -> IO (Text, Integer)
started code response = do
  unless (statusCode response.simpleStatus == code) (fail ("Expected " <> show code <> ": " <> show response))
  case (jsonText "removalId" response, jsonField "count" response) of
    (Just removal, Just (Number count)) -> pure (removal, round count)
    _ -> fail ("The discard did not name its removal and count: " <> show response.simpleBody)

expectProblem :: Int -> Text -> SResponse -> IO ()
expectProblem code problem response =
  unless
    (statusCode response.simpleStatus == code && jsonField "code" response == Just (String problem))
    (fail ("Expected " <> show code <> " " <> Text.unpack problem <> ": " <> show response))

jsonField :: Text -> SResponse -> Maybe Value
jsonField name response = case eitherDecode response.simpleBody of
  Right (Object fields) -> KeyMap.lookup (Key.fromText name) fields
  _ -> Nothing

jsonText :: Text -> SResponse -> Maybe Text
jsonText name response = case jsonField name response of
  Just (String value) -> Just value
  _ -> Nothing

-- Fixtures ------------------------------------------------------------------

writePublicInstrument :: AppConfig -> SubjectRef -> Text -> IO (InstrumentId, PublicForm, AnswerPatch)
writePublicInstrument config owner name = do
  title <- require "Fixture title" (parseInstrumentTitle name)
  comment <- either (fail . show) pure (parseQuestionId "question_01h455vb4pex5vsknk084sn041")
  email <- either (fail . show) pure (parseQuestionId "question_01h455vb4pex5vsknk084sn042")
  now <- getCurrentTime
  let ownerCaller = Caller owner Person Nothing False
      noReceipt _ _ = pure (Right ())
      definition =
        Definition
          [ Question comment "Describe your visit" (FreeText 200) True Nothing Nothing,
            Question email "Your email" (FormattedText Email) True Nothing Nothing
          ]
          "The owner reads this response."
  prepared <- prepareCreate ownerCaller title Attributed now >>= either (fail . show) pure
  created <- applyCreateInstrument config prepared (pure (Right ()))
  unless (created == Created) (fail "A fixture instrument did not create.")
  access <- either (fail . show) pure (validatePublicAccess config.settings.limits (PublicAccessInput (Just True) Nothing Nothing Nothing Nothing Nothing Nothing))
  let instrument = prepared.instrumentId
      author request expected = do
        decision <- runAuthoring config ownerCaller instrument request noReceipt >>= either (fail . show) pure
        unless (decision == expected) (fail "A fixture instrument did not accept authoring.")
  author (SaveDraft definition) (AcceptedDraft 1)
  author (PublishDraft 1 0) (AcceptedRevision 1)
  author (ConfigureInstrument False 1 (Just 30)) AcceptedInstrument
  author (BeginInstrument (InstrumentDeadline Nothing)) AcceptedInstrument
  author (ConfigurePublicAccess access) AcceptedPublicAccess
  form <- readPublicForm config instrument >>= either (fail . show) pure
  pure (instrument, form, AnswerPatch [PatchEntry comment (Enter (TextAnswer sentence)), PatchEntry email (Enter (TextAnswer address))])

-- | A submitted response from an invitation on the same instrument.
writeInvitedResponse :: AppConfig -> ReceiptKeyring -> SubjectRef -> InstrumentId -> IO ResponseId
writeInvitedResponse config keys owner instrument = do
  recipientRef <- require "Invitee" (parseSubjectRef "person:discard-invitee")
  issueKey <- require "Issue key" (parseRequestKey "discard-invited-issue")
  openKey <- require "Open key" (parseRequestKey "discard-invited-open")
  comment <- either (fail . show) pure (parseQuestionId "question_01h455vb4pex5vsknk084sn041")
  email <- either (fail . show) pure (parseQuestionId "question_01h455vb4pex5vsknk084sn042")
  now <- getCurrentTime
  let ownerCaller = Caller owner Person Nothing False
      recipient = Caller recipientRef Person Nothing False
      noReceipt _ _ = pure (Right ())
  audience <- either (fail . show) pure (canonicalAudience 1 [audienceSubject Person recipientRef])
  members <- issueAudience config keys 3600 ownerCaller issueKey instrument (Just (addUTCTime 3600 now)) audience >>= either (fail . show) pure
  invitation <- case members of
    [(_, Right member)] -> pure member.invitation.invitationId
    _ -> fail "The invitation did not issue."
  let access = SubjectAccess recipient invitation
      input = ReceiptInput (BearerActor recipient) openKey "open-response" (Just (invitationIdText invitation)) ["1", "api", ""]
      claim command response = do
        result <- claimReceipt keys 3600 input command (responseIdText response)
        pure (if result == Claimed then Right () else Left OpenReceiptConflict)
  opened <- Response.openResponse config access (Just 1) ViaApi (RunReference Nothing) claim >>= either (fail . show) pure
  response <- case opened of
    Response.Opened identifier -> pure identifier
    _ -> fail "The invited response did not open."
  saved <- saveRespondentAnswers config access 0 (AnswerPatch [PatchEntry comment (Enter (TextAnswer "Invited answer")), PatchEntry email (Enter (TextAnswer "invitee@example.org"))]) noReceipt >>= either (fail . show) pure
  unless (saved == 1) (fail "The invited answers did not save.")
  submitRespondentResponse config access 1 noReceipt >>= either (fail . show) pure
  pure response

-- Database helpers ------------------------------------------------------------

scanSchemas :: AppConfig -> [Text] -> IO [(Text, Text)]
scanSchemas config needles = run config $ do
  relations <-
    Tx.statement () $
      Sql.toStatement
        "SELECT table_schema::text,table_name::text FROM information_schema.tables WHERE table_schema IN ('kiroku','keiro','mondo') AND table_type='BASE TABLE'"
        (Decode.rowList ((,) <$> column Decode.text <*> column Decode.text))
  fmap concat $ forM relations $ \relation@(schema, table) -> do
    found <- forM needles $ \needle ->
      scalar Decode.bool $
        "SELECT EXISTS (SELECT 1 FROM "
          <> Sql.sql (schema <> "." <> table)
          <> " item WHERE strpos(to_jsonb(item)::text,"
          <> Sql.param needle
          <> ")>0 OR strpos(to_jsonb(item)::text,encode(convert_to("
          <> Sql.param needle
          <> ",'UTF8'),'hex'))>0)"
    pure [relation | or found]

-- | Run 'Removal.finishRemoval' over every pending removal until each
-- completes.
finishAll :: AppConfig -> IO ()
finishAll config = go (50 :: Int)
  where
    go 0 = fail "The removals did not complete."
    go attempts = do
      rebuild config "response_views" ("discard-view-finish-" <> Text.pack (show attempts))
      pending <- run config (Tx.statement () (Sql.toStatement "SELECT removal_id FROM mondo.removal_audit WHERE completed_at IS NULL" (Decode.rowList (column Decode.text))))
      unless (null pending) $ do
        forM_ pending $ \raw -> do
          job <- either (fail . show) pure (Removal.parseRemovalId raw)
          Removal.finishRemoval config config.store job >>= either (fail . show) (const (pure ()))
        go (attempts - 1)

rebuild :: AppConfig -> Text -> Text -> IO ()
rebuild config name identifier = do
  initialized <- runStore config.store (initializeSubscriptionCheckpoint (SubscriptionName "mondo-response-view") 0 FromBeginning)
  case initialized of
    Right (Right _) -> pure ()
    _ -> fail "The response view checkpoint failed to initialize."
  group <- either (fail . show) pure (mkRebuildGroupId name)
  runId <- either (fail . Text.unpack) pure (mkRebuildRunId identifier)
  let options = defaultRebuildOptions (RebuildRequest runId "test" "Project the discard fixtures" (GlobalPosition 0))
  rebuilt <- runStore config.store (startCatalogRebuild config.catalog group options)
  case rebuilt of
    Right (Right report) | report.runStatus == RebuildRunPromoted -> pure ()
    _ -> fail ("The " <> Text.unpack name <> " rebuild did not promote: " <> show rebuilt)

execute :: Snippet -> Tx.Transaction ()
execute statement = Tx.statement () (Sql.toStatement statement Decode.noResult)

scalar :: Decode.Value a -> Snippet -> Tx.Transaction a
scalar decoder statement = Tx.statement () (Sql.toStatement statement (Decode.singleRow (column decoder)))

column :: Decode.Value a -> Decode.Row a
column = Decode.column . Decode.nonNullable

run :: AppConfig -> Tx.Transaction a -> IO a
run config transaction = runStore config.store (runTransaction transaction) >>= either (fail . show) pure

require :: String -> Maybe a -> IO a
require label = maybe (fail label) pure
