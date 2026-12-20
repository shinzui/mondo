-- | The public endpoint's database role, proved before any HTTP code: the
-- process starts without writing the projection catalog, reads a public form
-- and accepts a visitor's submission, and the role is refused on every table
-- that holds answers, identities or removal work.
module Main (main) where

import Control.Exception (SomeException, try)
import Control.Monad (forM, forM_, unless, when)
import Data.List (isInfixOf)
import Data.Text (Text)
import Data.Text qualified as Text
import Data.Time (getCurrentTime)
import Database.PostgreSQL.Migrate (MigrationPlan)
import Mondo.App.Config (AppConfig (..), withAppConfig, withVerifiedAppConfig)
import Mondo.App.Settings (Settings (..), environmentKeys, loadSettings, settingsConfig, settingsValidators)
import Mondo.Instrument.Authoring
import Mondo.Instrument.Command (CreateDecision (..), applyCreateInstrument, mintCommandId, prepareCreate)
import Mondo.Instrument.Definition
import Mondo.Instrument.Event (CreateInstrumentData (..))
import Mondo.Instrument.Identity (IdentityPolicy (..), InstrumentId)
import Mondo.Instrument.PublicAccess (PublicAccessInput (..), validatePublicAccess)
import Mondo.Instrument.Schedule (InstrumentDeadline (..))
import Mondo.Instrument.Title (parseInstrumentTitle)
import Mondo.Invitation.Command
import Mondo.Invitation.Types (invitationDeadline)
import Mondo.Migrations.TestSupport (resolveMondoPlan, withMondoMigratedDatabase)
import Mondo.Postgres.Runner (withStore)
import Mondo.Public.RateUsage (RateUsageRow (..), tryTradeRateUsage)
import Mondo.Receipt (VisitorKey (..), VisitorKeySource (..), makeReceiptKeyring)
import Mondo.Response.Admission qualified as Response
import Mondo.Response.Answer (Answer (..))
import Mondo.Response.Authoring qualified as Response
import Mondo.Response.Identity (CollectionMode (..), RunReference (..), responseIdText)

import Mondo.Response.Opening qualified as Response
import Mondo.Response.Path (AnswerEdit (..), AnswerPatch (..), PatchEntry (..))
import Mondo.Response.Visitor
import Mondo.Subject (Caller (..), SubjectKind (..), parseSubjectRef)
import System.Environment (setEnv)
import System.Exit (ExitCode (..))
import System.Process (readProcessWithExitCode)

publicRole, runtimeRole :: Text
publicRole = "mondo_public_test"
runtimeRole = "mondo_rate_runtime_test"

grantsFile :: FilePath
grantsFile = "../mondo-migrations/public-grants.sql"

fingerprintSecret :: Text
fingerprintSecret = "public-role-fingerprint-key-32-chars"

-- | Distinctive answers: the invited one must stay unreadable to the role.
invitedSentence, visitorSentence :: Text
invitedSentence = "The invited answer must stay private 7f3a91."
visitorSentence = "The visitor answer reaches the store once 2c88d4."

-- | Tables the role must never read.
deniedTables :: [Text]
deniedTables =
  [ "mondo.responses",
    "mondo.response_answers",
    "mondo.response_path_steps",
    "mondo.response_identity",
    "mondo.instrument_drafts",
    "mondo.instruments",
    "mondo.invitations",
    "mondo.invitation_identity",
    "mondo.invitation_links",
    "mondo.invitation_receipt_members",
    "mondo.removal_audit",
    "mondo.removal_dependencies",
    "mondo.removal_notices",
    "mondo.removal_streams",
    "mondo.removal_subjects",
    "keiro.keiro_snapshots"
  ]

main :: IO ()
main =
  withMondoMigratedDatabase $ \url -> do
    let publicUrl = withUser publicRole url
    setEnv "MONDO_RECEIPT_FINGERPRINT_KEY" (Text.unpack fingerprintSecret)
    setEnv "MONDO_VISITOR_LOOKUP_KEY" "public-role-visitor-lookup-key-32-chars"
    setEnv "OTEL_TRACES_EXPORTER" "none"
    setEnv "OTEL_METRICS_EXPORTER" "none"
    plan <- resolveMondoPlan
    settings <- settingsFor url
    publicSettings <- settingsFor publicUrl
    _ <- sql url ("DO $$ BEGIN IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname='" <> publicRole <> "') THEN CREATE ROLE " <> publicRole <> " LOGIN; END IF; END $$") >>= expectSuccess "Creating the public role failed."
    applyGrants url
    applyGrants url -- The script is idempotent.
    _ <- sql url ("DO $$ BEGIN IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname='" <> runtimeRole <> "') THEN CREATE ROLE " <> runtimeRole <> " LOGIN; END IF; END $$") >>= expectSuccess "Creating the runtime role failed."
    _ <-
      readProcessWithExitCode "psql" ["-X", "-q", "-d", Text.unpack url, "-v", "runtime_role=" <> Text.unpack runtimeRole, "-f", "../mondo-migrations/runtime-grants.sql"] ""
        >>= expectSuccess "Applying runtime-grants.sql failed."

    -- Nothing is registered yet, so the public process refuses to start.
    unregistered <- startsWith plan publicSettings
    when unregistered (fail "The public process started before the catalog was registered.")

    withAppConfig plan settings $ \config -> do
      (instrument, form) <- publicInstrument config
      privateInstrument config
      seedInvitedResponse config instrument
      registrationBefore <- registrationSnapshot url

      withVerifiedAppConfig plan publicSettings $ \public -> do
        verifyRateRoundTrip url publicUrl public
        current <- readPublicForm public instrument
        unless (current == Right form) (fail ("The public role could not read the form: " <> show current))
        let keys = makeReceiptKeyring fingerprintSecret []
            submission =
              VisitorSubmission
                instrument
                form.revision
                (AnswerPatch [PatchEntry q1 (Enter (TextAnswer visitorSentence))])
                (VisitorKey ExplicitKey "public-role-submission-1")
                ViaForm
                form.access
        first <- submitVisitorResponse public keys 3600 submission
        replay <- submitVisitorResponse public keys 3600 submission
        case (first, replay) of
          (Right accepted, Right again)
            | not accepted.replayed && again.replayed && again.responseId == accepted.responseId -> do
                visitor <- scalarAs url ("SELECT count(*) FROM mondo.response_state WHERE visitor AND response_id='" <> responseIdText accepted.responseId <> "'")
                unless (visitor == "1") (fail "The visitor response is missing from the authority rows.")
          _ -> fail ("The public role could not submit: " <> show (first, replay))

      withStore (withUser runtimeRole url) "mondo" 1 config.metrics $ \store -> do
        _ <- scalarAs url (seedOld "8" 130)
        pruned <- tryTradeRateUsage config {store} "sending-replica!" Nothing []
        left <- scalarAs url "SELECT count(*) FROM mondo.public_rate_usage"
        unless (pruned == Just [] && left == "2") (fail "Runtime cleanup did not delete the old row.")

      registrationAfter <- registrationSnapshot url
      unless (registrationBefore == registrationAfter) (fail "Starting the public process changed the registered catalog.")

      verifyDenials url publicUrl
      verifyConfinement url publicUrl
      verifyRefusedStartup plan url publicSettings

settingsFor :: Text -> IO Settings
settingsFor connection = do
  setEnv "DATABASE_URL" (Text.unpack connection)
  loadSettings "Prove the public role" settingsConfig (settingsValidators id) environmentKeys
    >>= maybe (fail "The public role test requires database settings.") pure

startsWith :: MigrationPlan -> Settings -> IO Bool
startsWith plan settings = do
  outcome <- try @SomeException (withVerifiedAppConfig plan settings (\_ -> pure ()))
  pure (either (const False) (const True) outcome)

-- Instrument setup --------------------------------------------------------

q1 :: QuestionId
q1 = either (error . Text.unpack) id (parseQuestionId "question_01h455vb4pex5vsknk084sn041")

publicInstrument :: AppConfig -> IO (InstrumentId, PublicForm)
publicInstrument config = do
  owner <- maybe (fail "Invalid fixture owner.") pure (parseSubjectRef "person:public-role-owner")
  title <- maybe (fail "Invalid fixture title.") pure (parseInstrumentTitle "Public role fixture")
  now <- getCurrentTime
  let caller = Caller owner Person Nothing False
  created <- prepareCreate caller title Attributed now >>= either (fail . Text.unpack) pure
  status <- applyCreateInstrument config created (pure (Right ()))
  unless (status == Created) (fail "Creation failed.")
  let instrument = created.instrumentId
      run request = runAuthoring config caller instrument request (\_ _ -> pure (Right ())) >>= either (fail . show) pure
  access <- either (fail . show) pure (validatePublicAccess config.settings.limits (PublicAccessInput (Just True) Nothing Nothing Nothing Nothing Nothing Nothing))
  _ <- run (SaveDraft (Definition [Question q1 "Tell us anything" (FreeText 200) True Nothing Nothing] "The owner reads this."))
  _ <- run (PublishDraft 1 0)
  _ <- run (ConfigureInstrument False 1 (Just 30))
  _ <- run (BeginInstrument (InstrumentDeadline Nothing))
  _ <- run (ConfigurePublicAccess access)
  form <- readPublicForm config instrument >>= either (fail . show) pure
  pure (instrument, form)

-- | A published instrument that is not public: the role must not see it.
privateInstrument :: AppConfig -> IO ()
privateInstrument config = do
  owner <- maybe (fail "Invalid fixture owner.") pure (parseSubjectRef "person:public-role-owner")
  title <- maybe (fail "Invalid fixture title.") pure (parseInstrumentTitle "Private role fixture")
  now <- getCurrentTime
  let caller = Caller owner Person Nothing False
  created <- prepareCreate caller title Attributed now >>= either (fail . Text.unpack) pure
  status <- applyCreateInstrument config created (pure (Right ()))
  unless (status == Created) (fail "Creation failed.")
  let run request = runAuthoring config caller created.instrumentId request (\_ _ -> pure (Right ())) >>= either (fail . show) pure
  _ <- run (SaveDraft (Definition [Question q1 "Private prompt" (FreeText 200) True Nothing Nothing] "Private consent."))
  _ <- run (PublishDraft 1 0)
  pure ()

-- | An unrelated invited response whose answer must stay unreadable.
seedInvitedResponse :: AppConfig -> InstrumentId -> IO ()
seedInvitedResponse config instrument = do
  owner <- maybe (fail "Invalid fixture owner.") pure (parseSubjectRef "person:public-role-owner")
  respondent <- maybe (fail "Invalid respondent.") pure (parseSubjectRef "person:public-role-respondent")
  invitation <- mintInvitationId >>= either (fail . Text.unpack) pure
  command <- mintCommandId >>= either (fail . Text.unpack) pure
  at <- getCurrentTime
  let payload = InviteSubjectData invitation instrument 1 Attributed False respondent Person (invitationDeadline Nothing) owner command at
      direct = Response.SubjectAccess (Caller respondent Person Nothing False) invitation
      claim _ _ = pure (Right ())
  invited <- runInvitationCommand config (InviteSubject payload) (pure (Right () :: Either () ()))
  unless (invited == InvitationAccepted) (fail "The invited fixture failed.")
  opened <- Response.openResponse config direct (Just 1) ViaApi (RunReference Nothing) claim
  case opened of
    Right (Response.Opened _) -> pure ()
    _ -> fail "The invited fixture did not open."
  saved <- Response.saveRespondentAnswers config direct 0 (AnswerPatch [PatchEntry q1 (Enter (TextAnswer invitedSentence))]) claim
  unless (saved == Right 1) (fail "The invited fixture could not save.")
  submitted <- Response.submitRespondentResponse config direct 1 claim
  unless (submitted == Right ()) (fail "The invited fixture could not submit.")

verifyRateRoundTrip :: Text -> Text -> AppConfig -> IO ()
verifyRateRoundTrip owner role public = do
  let sender = "sending-replica!"
      receiver = "receiving-peer!!"
      row = RateUsageRow "public-batch-id!" 3 [(0, 1, "sixteen-byte-key", 3), (3, 0, "", 4)]
      scalar = scalarAs owner
      insertPrefix = "INSERT INTO mondo.public_rate_usage (batch_id, replica, process_spent, scopes, classes, digests, spent"
      valid = ") VALUES (decode(repeat('3a',16),'hex'), convert_to('sending-replica!','UTF8'), "
      empty = "0, '{}', '{}', '{}', '{}'"
  sent <- tryTradeRateUsage public sender (Just row) []
  stamp <- scalar "SELECT published_at::text FROM mondo.public_rate_usage"
  duplicate <- tryTradeRateUsage public sender (Just row {processSpent = 99}) []
  sameStamp <- scalar "SELECT published_at::text FROM mondo.public_rate_usage"
  seen <- tryTradeRateUsage public receiver Nothing []
  unless (sent == Just [] && duplicate == Just [] && seen == Just [row] && stamp == sameStamp) $
    fail "The public role could not exchange or safely retry a nonempty usage batch."
  _ <- scalar (seedOld "6" 90)
  _ <- scalar (seedOld "7" 130)
  let delete = "WITH removed AS (DELETE FROM mondo.public_rate_usage WHERE "
  fresh <- scalarAs role (delete <> "published_at > statement_timestamp() - interval '2 minutes' RETURNING 1) SELECT count(*) FROM removed")
  old <- scalarAs role (delete <> "published_at <= statement_timestamp() - interval '2 minutes' RETURNING 1) SELECT count(*) FROM removed")
  surviving <- scalar "SELECT count(*) FROM mondo.public_rate_usage"
  unless (fresh == "0" && old == "1" && surviving == "2") (fail "The public role's DELETE age restriction failed.")
  forM_
    [ ("permission denied", insertPrefix <> ", published_at" <> valid <> empty <> ", now() - interval '2 minutes')"),
      ("permission denied", "UPDATE mondo.public_rate_usage SET process_spent = 0"),
      ("permission denied", "TRUNCATE mondo.public_rate_usage"),
      ("check constraint", insertPrefix <> valid <> "-1, '{}', '{}', '{}', '{}')"),
      ("check constraint", insertPrefix <> valid <> "0, '{0}', '{}', '{}', '{}')"),
      ("check constraint", insertPrefix <> valid <> "0, '{0}', '{1}', ARRAY[decode('1234','hex')], '{1}')"),
      ("check constraint", insertPrefix <> valid <> "0, '{2}', '{NULL}', ARRAY[decode('','hex')], '{1}')"),
      ("check constraint", insertPrefix <> valid <> "0, '[0:0]={2}', '{0}', ARRAY[decode('','hex')], '{1}')"),
      ("check constraint", insertPrefix <> valid <> "0, '{{2,2}}', '{0,0}', ARRAY[decode('','hex'),decode('','hex')], '{1,1}')"),
      ("check constraint", insertPrefix <> valid <> "0, '{4}', '{0}', ARRAY[decode('','hex')], '{1}')"),
      ("check constraint", insertPrefix <> valid <> "0, '{2}', '{0}', ARRAY[decode('','hex')], '{0}')")
    ]
    $ \(expected, statement) -> do
      (code, _, errors) <- sql role statement
      unless (code /= ExitSuccess && expected `isInfixOf` errors) $
        fail ("Unexpected rate usage write result: " <> Text.unpack statement <> " " <> errors)

seedOld :: Text -> Int -> Text
seedOld nibble age =
  "INSERT INTO mondo.public_rate_usage (batch_id, replica, published_at, process_spent, scopes, classes, digests, spent)"
    <> " VALUES (decode(repeat('"
    <> nibble
    <> "',32),'hex'), decode(repeat('ff',16),'hex'),"
    <> " statement_timestamp() - make_interval(secs => "
    <> Text.pack (show age)
    <> "), 7, '{}', '{}', '{}', '{}')"

-- Denials -----------------------------------------------------------------

verifyDenials :: Text -> Text -> IO ()
verifyDenials owner public = do
  refused <- forM deniedTables $ \table -> do
    (code, _, errors) <- sql public ("SELECT 1 FROM " <> table <> " LIMIT 1")
    pure (table, code /= ExitSuccess && "permission denied" `isInfixOf` errors)
  case [table | (table, False) <- refused] of
    [] -> pure ()
    readable -> fail ("The public role can read " <> show readable)
  -- Event payloads: the owner sees both answers, the role sees no event.
  ownerEvents <- scalarAs owner "SELECT count(*) FROM kiroku.events"
  ownerPayloads <- scalarAs owner ("SELECT count(*) FROM kiroku.events WHERE strpos(data::text,'" <> invitedSentence <> "')>0 OR strpos(data::text,'" <> visitorSentence <> "')>0")
  unless (ownerPayloads == "2" && ownerEvents /= "0") (fail "The fixture did not store both answers in events.")
  forM_ ["SELECT count(*) FROM kiroku.events", "SELECT count(*) FROM kiroku.events WHERE data IS NOT NULL"] $ \query -> do
    (code, out, errors) <- sql public query
    unless ((code == ExitSuccess && trim out == "0") || "permission denied" `isInfixOf` errors) $
      fail ("The public role can read event payloads: " <> Text.unpack query <> " -> " <> out <> errors)
  -- Receipts of people and link holders stay out of reach.
  (code, out, errors) <- sql public "SELECT count(*) FROM mondo.command_receipts WHERE actor_kind <> 'visitor'"
  unless ((code == ExitSuccess && trim out == "0") || "permission denied" `isInfixOf` errors) $
    fail ("The public role can read another actor's receipt: " <> out <> errors)
  -- The role counts admissions and nothing else: it cannot remove a count
  -- or move one to another instrument, hour or outcome.
  forM_
    [ "DELETE FROM mondo.public_intake_counts",
      "UPDATE mondo.public_intake_counts SET outcome = 'read'",
      "UPDATE mondo.public_intake_counts SET instrument_id = 'other'",
      "UPDATE mondo.public_intake_counts SET hour = hour - interval '1 day'",
      "TRUNCATE mondo.public_intake_counts"
    ]
    $ \statement -> do
      (refusedCode, _, refusal) <- sql public statement
      unless (refusedCode /= ExitSuccess && "permission denied" `isInfixOf` refusal) $
        fail ("The public role may change intake counts: " <> Text.unpack statement)
  (counted, admissions, countErrors) <- sql public "SELECT coalesce(sum(count), 0) FROM mondo.public_intake_counts WHERE outcome = 'accepted'"
  unless (counted == ExitSuccess && trim admissions == "1") (fail ("The visitor's admission was not counted: " <> admissions <> countErrors))

-- | What REV-1 found the role could change beyond one submission: each
-- write is refused or reaches no row, and only public instruments are
-- visible.
verifyConfinement :: Text -> Text -> IO ()
verifyConfinement owner public = do
  forM_
    [ ("UPDATE kiroku.streams SET deleted_at = now()", "permission denied"),
      ("UPDATE kiroku.streams SET stream_version = stream_version + 2 WHERE stream_id = 0", "advance $all by one"),
      ("INSERT INTO kiroku.streams (stream_name) VALUES ('instrument-forged')", "row-level security"),
      ("INSERT INTO kiroku.events (event_type, data) VALUES ('InstrumentClosed', '{}')", "row-level security"),
      ( "INSERT INTO kiroku.streams (stream_name) VALUES ('response-forged'); "
          <> "INSERT INTO kiroku.events (event_id, event_type, data) VALUES ('22222222-2222-7222-8222-222222222222', 'VisitorResponseSubmitted', '{}'); "
          <> "INSERT INTO kiroku.stream_events (event_id, stream_id, stream_version, original_stream_id, original_stream_version) "
          <> "SELECT '22222222-2222-7222-8222-222222222222', stream_id, stream_version + 1, stream_id, stream_version + 1 FROM kiroku.streams "
          <> "WHERE category = 'response' AND stream_name <> 'response-forged' ORDER BY stream_id LIMIT 1",
        "row-level security"
      ),
      ("UPDATE keiro.keiro_timers SET fire_at = 'infinity'", "permission denied"),
      ("UPDATE keiro.keiro_outbox SET status = 'published'", "permission denied")
    ]
    $ \(statement, expected) -> do
      (code, _, refusal) <- sql public statement
      unless (code /= ExitSuccess && expected `isInfixOf` refusal) $
        fail ("The public role was not refused: " <> Text.unpack statement <> " -> " <> refusal)
  forM_
    [ "WITH changed AS (UPDATE kiroku.streams SET stream_version = stream_version + 1 WHERE stream_id <> 0 RETURNING 1) SELECT count(*) FROM changed",
      "WITH removed AS (DELETE FROM mondo.command_receipts RETURNING 1) SELECT count(*) FROM removed"
    ]
    $ \statement -> do
      (code, out, errors) <- sql public statement
      unless (code == ExitSuccess && trim out == "0") $
        fail ("The public role reached rows it must not: " <> Text.unpack statement <> " -> " <> out <> errors)
  -- The owner sees both instruments and their revisions; the role sees the
  -- public one alone.
  forM_ ["mondo.instrument_state", "mondo.revisions", "mondo.question_domains"] $ \table -> do
    everything <- scalarAs owner ("SELECT count(DISTINCT instrument_id) FROM " <> table)
    visible <- scalarAs public ("SELECT count(DISTINCT instrument_id) FROM " <> table)
    unless (everything == "2" && visible == "1") $
      fail ("The public role sees instruments that are not public in " <> Text.unpack table <> ": " <> Text.unpack visible <> " of " <> Text.unpack everything)

-- | Missing or mismatched registration, pending migrations and outstanding
-- response replay each prevent the public process from starting.
verifyRefusedStartup :: MigrationPlan -> Text -> Settings -> IO ()
verifyRefusedStartup plan owner settings = do
  healthy <- startsWith plan settings
  unless healthy (fail "The public process did not start against the adopted catalog.")
  check "a drifted catalog" $
    ( "UPDATE keiro.keiro_projection_rebuild_groups g SET slice_fingerprint='slice-v6:drifted' FROM (SELECT slice_fingerprint AS previous FROM keiro.keiro_projection_rebuild_groups WHERE group_id='response_views') old WHERE g.group_id='response_views' RETURNING old.previous",
      \previous -> "UPDATE keiro.keiro_projection_rebuild_groups SET slice_fingerprint='" <> previous <> "' WHERE group_id='response_views' RETURNING 1"
    )
  check "a response view that needs replay" $
    ( "INSERT INTO mondo.responses (response_id,instrument_id,revision,identity_policy,respondent_kind,collection_mode,state,opened_at,projected_save_count) VALUES ('response_01h455vb4pex5vsknk084sn0zz','instrument_01h455vb4pex5vsknk084sn0zz',1,'attributed','link-holder','form','in_progress',now(),NULL) RETURNING response_id",
      \response -> "DELETE FROM mondo.responses WHERE response_id='" <> response <> "' RETURNING 1"
    )
  check "a pending migration" $
    ( "DELETE FROM pgmigrate.migrations WHERE ctid=(SELECT ctid FROM pgmigrate.migrations ORDER BY 1 DESC LIMIT 1) RETURNING row_to_json(migrations)::text",
      \row -> "INSERT INTO pgmigrate.migrations SELECT * FROM json_populate_record(NULL::pgmigrate.migrations,$json$" <> row <> "$json$) RETURNING 1"
    )
  where
    check label (breakIt, restore) = do
      saved <- scalarAs owner breakIt
      started <- startsWith plan settings
      _ <- scalarAs owner (restore saved)
      when started (fail ("The public process started with " <> label <> "."))
      again <- try @SomeException (withVerifiedAppConfig plan settings (\_ -> pure ()))
      either (\problem -> fail ("The public process did not start after restoring " <> label <> ": " <> show problem <> " saved=" <> show saved)) pure again

-- Helpers -----------------------------------------------------------------

applyGrants :: Text -> IO ()
applyGrants owner = do
  result <- readProcessWithExitCode "psql" ["-X", "-q", "-d", Text.unpack owner, "-v", "public_role=" <> Text.unpack publicRole, "-f", grantsFile] ""
  _ <- expectSuccess "Applying public-grants.sql failed." result
  pure ()

registrationSnapshot :: Text -> IO Text
registrationSnapshot owner =
  scalarAs owner "SELECT md5(coalesce((SELECT jsonb_agg(to_jsonb(g) ORDER BY group_id)::text FROM keiro.keiro_projection_rebuild_groups g),'') || coalesce((SELECT jsonb_agg(to_jsonb(r) ORDER BY 1)::text FROM keiro.keiro_read_models r),''))"

sql :: Text -> Text -> IO (ExitCode, String, String)
sql connection statement =
  readProcessWithExitCode "psql" ["-X", "-q", "-A", "-t", "-v", "ON_ERROR_STOP=1", "-d", Text.unpack connection, "-c", Text.unpack statement] ""

scalarAs :: Text -> Text -> IO Text
scalarAs connection statement = Text.pack <$> (sql connection statement >>= expectSuccess ("Query failed: " <> Text.unpack statement))

expectSuccess :: String -> (ExitCode, String, String) -> IO String
expectSuccess message (code, out, errors) = case code of
  ExitSuccess -> pure (trim out)
  _ -> fail (message <> " " <> errors)

trim :: String -> String
trim = Text.unpack . Text.strip . Text.pack

-- | Replace the user of a key/value connection string.
withUser :: Text -> Text -> Text
withUser user connection =
  Text.unwords ([part | part <- Text.words connection, not ("user=" `Text.isPrefixOf` part)] <> ["user=" <> user])
