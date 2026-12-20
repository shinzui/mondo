{-# LANGUAGE PackageImports #-}

-- | The public application in process against an isolated store: the form
-- read, a visitor's submission and its refusals in their contract order,
-- the response headers, and the routes the process does not have.
module Main (main) where

import Control.Concurrent (forkFinally, newEmptyMVar, putMVar, takeMVar, threadDelay)
import Control.Exception (bracket_, finally, throwIO, try)
import Control.Monad (forM, forM_, replicateM, unless, when)
import Crypto.Hash (Digest, SHA256, hash)
import Crypto.Random (getRandomBytes)
import Data.Aeson (Value (..), decode, encode, object, (.=))
import Data.Aeson.KeyMap qualified as KeyMap
import Data.ByteString (ByteString)
import Data.ByteString qualified as Bytes
import Data.ByteString.Char8 qualified as Char8
import Data.ByteString.Lazy qualified as Lazy
import Data.CaseInsensitive (CI)
import Data.Char (toUpper)
import Data.IORef (IORef, modifyIORef', newIORef, readIORef, writeIORef)
import Data.Map.Strict qualified as Map
import Data.Maybe (isJust, isNothing)
import Data.Text (Text)
import Data.Text qualified as Text
import Data.Text.Encoding qualified as Text
import Data.Time (UTCTime (..), addUTCTime, getCurrentTime)
import Data.Time.Clock.POSIX (posixSecondsToUTCTime)
import Data.Time.Format.ISO8601 (iso8601Show)
import Effectful (UnliftStrategy (SeqUnlift), runEff, withEffToIO)
import Mondo.Api.Problem (ProblemCode (FormChanged, FormExpired))
import Mondo.App.Config (AppConfig (..), withAppConfig)
import Mondo.App.Settings (environmentKeys, loadSettings, settingsConfig, settingsValidators)
import Mondo.Instrument.Authoring
import Mondo.Instrument.Command (CreateDecision (..), applyCreateInstrument, prepareCreate)
import Mondo.Instrument.Definition
import Mondo.Instrument.Event (CreateInstrumentData (..))
import Mondo.Instrument.Identity (IdentityPolicy (..), InstrumentId, instrumentIdText)
import Mondo.Instrument.Locale (Locale (..), localeTag)
import Mondo.Instrument.PublicAccess (Origin, parseOrigin)
import Mondo.Instrument.Schedule (InstrumentDeadline (..))
import Mondo.Instrument.Title (parseInstrumentTitle)
import Mondo.Migrations.TestSupport (resolveMondoPlan, withMondoMigratedDatabase)
import Mondo.Public.App (mkPublicAppWith)
import Mondo.Public.App qualified as Public
import Mondo.Public.Automation (AutomationSettings (..), DropReason (..), Encoding (..), Presented (..), Verdict (..), checkSubmission, validWork)
import Mondo.Public.Boot (withRateExchange)
import Mondo.Public.ClientKey (ClientKey (..), clientKey, noTrustedProxies, parseTrustedProxies)
import Mondo.Public.Config (PublicSettings (..), loadPublicSettings)
import Mondo.Public.Counters (Counters, bufferedInstruments, countRequests, flushCounters, newCounters, newOutcomeKey, reportFound)
import Mondo.Public.FormBody (renderFormPairs)
import Mondo.Public.FormToken (TokenKeys (..), TokenPayload (..), encodeToken, epochMilliseconds)
import Mondo.Public.RateExchange (ExchangeBackend (..), ExchangeHub, ExchangeSettings (..), ExchangeUnavailable, Exchanger, MemoryFailure (..), Publication (..), ReplicaId (..), exchangeOnce, exchangeUsage, failNextRound, newExchangeHub, newExchanger, runRateExchangeLocal, runRateExchangeMemory)
import Mondo.Public.RateExchange.Postgres (runRateExchangePostgres)
import Mondo.Public.RateLimit (BucketKey (..), Limiter, RateSettings (..), RequestClass (..), Scope (..), Usage (..), applyUsage, drainUsage, monotonicSeconds, newLimiter, newSharingLimiter, rateLimit, takeRequest, trackedBuckets)
import Mondo.Public.RateUsage (RateUsageRow (..), tryTradeRateUsage)
import Mondo.Response.Visitor (readPublicForm)
import Mondo.Results.Intake (IntakeHour (..), IntakeReport (..), discloseIntake, instrumentIntake)
import Mondo.Results.Policy (ProgressTotals (..), disclosurePolicy)
import Mondo.Results.Progress (instrumentProgress)
import Mondo.Results.Reader (ResultsError (MissingInstrument))
import Mondo.Subject (Caller (..), SubjectKind (..), parseSubjectRef)
import Network.HTTP.Types (Method, methodGet, methodOptions, methodPost, methodPut, status200, statusCode)
import Network.HTTP.Types.Header (HeaderName, hContentType)
import Network.Socket (SockAddr (..), tupleToHostAddress, tupleToHostAddress6)
import Network.Wai (Application, RequestBodyLength (..), defaultRequest, remoteHost, requestBodyLength, requestHeaders, requestMethod, responseLBS, vault)
import Network.Wai.Test (SRequest (..), SResponse (..), runSession, setPath, srequest)
import ResponseHttpFixture (fixtureSubject, sendJson, withFixtureApp)
import Servant.Health.Check (boolCheck)
import System.Environment (setEnv, unsetEnv)
import System.Exit (ExitCode (..))
import System.Process (readProcessWithExitCode)
import Text.Read (readMaybe)
import "ram" Data.ByteArray qualified as Ram
import "ram" Data.ByteArray.Encoding qualified as Ram

allowed, other :: ByteString
allowed = "https://www.example.com"
other = "https://elsewhere.example.net"

-- | An answer the suite looks for in every body it receives.
secretSentence :: Text
secretSentence = "A distinctive visitor sentence 51e0c7."

main :: IO ()
main =
  withMondoMigratedDatabase $ \url -> do
    setEnv "DATABASE_URL" (Text.unpack url)
    setEnv "MONDO_RECEIPT_FINGERPRINT_KEY" "public-endpoint-fingerprint-key-32-chars"
    setEnv "MONDO_VISITOR_LOOKUP_KEY" "public-endpoint-visitor-lookup-key-32"
    setEnv "OTEL_TRACES_EXPORTER" "none"
    setEnv "OTEL_METRICS_EXPORTER" "none"
    settings <-
      loadSettings "Exercise the public endpoint" settingsConfig (settingsValidators id) environmentKeys
        >>= maybe (fail "The public test requires database settings.") pure
    setEnv "MONDO_PUBLIC_BASE_URL" (Char8.unpack self)
    setEnv "MONDO_PUBLIC_FORM_TOKEN_KEY" "public-locale-test-form-token-key-32"
    setEnv "MONDO_PUBLIC_LOCALE" "ja"
    japaneseSettings <- loadPublicSettings >>= maybe (fail "The public locale settings were not loaded.") pure
    unsetEnv "MONDO_PUBLIC_LOCALE"
    verifyExchangeSettings
    unless (japaneseSettings.locale == Japanese) (fail "MONDO_PUBLIC_LOCALE did not select Japanese.")
    plan <- resolveMondoPlan
    withAppConfig plan settings $ \config -> withFixtureApp config $ \owner -> do
      let healthy = boolCheck "all" (pure True)
          -- No minimum fill time, so the functional checks need not wait;
          -- the automation checks build their own applications.
          public = PublicSettings {app = settings, port = 0, host = Nothing, requestBytes = 65536, fields = 200, trustedProxies = noTrustedProxies, rate = defaultRates, exchange = ExchangeSettings ExchangeNone 2 20000, automation = automationWith 0 [] tokenKey, baseOrigin = selfOrigin, locale = English}
      -- The functional checks send many requests from one peer; the rate
      -- checks below use their own limiter and clock.
      unlimited <- newLimiter (RateSettings 100000 100000 100000 100000) monotonicSeconds
      counters <- newCounters config.meter
      app <- mkPublicAppWith unlimited counters config public healthy healthy
      clock <- newIORef 1000
      limiter <- newLimiter defaultRates (readIORef clock)
      limited <- mkPublicAppWith limiter counters config public healthy healthy
      ownerRef <- maybe (fail "Invalid fixture owner.") pure (parseSubjectRef fixtureSubject)
      let caller = Caller ownerRef Person Nothing False

      instrument <- openInstrument config owner caller "Public form"
      let path = "/f/" <> Text.encodeUtf8 (instrumentIdText instrument)

      verifyRead app path
      verifySubmission config app caller instrument path
      verifyIsolation app
      verifyUniformMissing config owner caller app instrument
      verifyBounds app path
      verifyRateLimits clock limited path
      verifyAutomation config owner caller public unlimited instrument path
      verifyCap url config owner caller app
      verifyCounters url config owner caller counters app limited
      verifyCounterBounds config
      verifyDisclosure
      verifyFormPage config owner caller app limited
      verifyServedPosts url config owner caller public unlimited app
      verifyPlainPosts url config owner caller app
      verifyAccessOff owner app instrument path
      verifyLimiterUnits
      verifySharingLimiter
      verifyExchangeApps config public counters
      verifyExchangeRecovery
      verifyFleetRates
      verifyPostgresExchange url config
      localized <- Public.mkPublicAppWith unlimited counters config public {locale = japaneseSettings.locale} healthy healthy
      (jaPath, enPath) <- verifyLocalizedPages config owner caller public app localized
      verifyDisconnected url config app limited path [(English, app, jaPath), (Japanese, localized, enPath)]

-- The form read --------------------------------------------------------------

verifyRead :: Application -> ByteString -> IO ()
verifyRead app path = do
  withOrigin <- send app methodGet path [("Origin", allowed)] Nothing
  expectStatus 200 withOrigin
  expectSafeHeaders withOrigin
  unless (header "Access-Control-Allow-Origin" withOrigin == Just allowed) (fail "An allowed origin was not named on the form read.")
  case decode withOrigin.simpleBody of
    Just (Object document)
      | KeyMap.lookup "revision" document == Just (Number 1),
        KeyMap.lookup "retentionDays" document == Just (Number 30),
        KeyMap.lookup "consentText" document == Just (String "The team reads these answers."),
        Just (Array questions) <- KeyMap.lookup "questions" document,
        length questions == 3,
        isJust (KeyMap.lookup "attribution" document),
        not (any (`KeyMap.member` document) ["title", "owner", "deadline", "count"]) ->
          pure ()
    _ -> fail ("The form document is not as specified: " <> show withOrigin.simpleBody)
  forM_ [[("Origin", other)], [], [("Origin", "null")]] $ \headers -> do
    response <- send app methodGet path headers Nothing
    expectStatus 200 response
    when (isJust (header "Access-Control-Allow-Origin" response)) (fail "A form read named an origin it does not allow.")
  preflight <- send app methodOptions path [("Origin", allowed), ("Access-Control-Request-Method", "POST")] Nothing
  expectStatus 204 preflight
  unless
    ( header "Access-Control-Allow-Origin" preflight == Just allowed
        && header "Access-Control-Allow-Methods" preflight == Just "GET, POST"
        && header "Access-Control-Allow-Headers" preflight == Just "Content-Type, Idempotency-Key"
        && header "Access-Control-Max-Age" preflight == Just "600"
    )
    (fail ("The preflight did not allow the origin: " <> show preflight.simpleHeaders))
  refused <- send app methodOptions path [("Origin", other)] Nothing
  expectStatus 204 refused
  when (any ((`elem` corsHeaders) . fst) refused.simpleHeaders) (fail "A preflight from another origin carried CORS headers.")

-- Submission -----------------------------------------------------------------

verifySubmission :: AppConfig -> Application -> Caller -> InstrumentId -> ByteString -> IO ()
verifySubmission config app caller instrument path = do
  token <- formToken app path
  let body = withToken token (submissionBody 1 [(q1, boolean True), (q2, text "ada@example.com"), (q3, text secretSentence)])
      post key origin value = send app methodPost path ([("Idempotency-Key", key) | not (Bytes.null key)] <> origin <> json) (Just (encode value))
  -- A disallowed origin is refused before anything is created.
  refused <- post "public-submission-0001" [("Origin", other)] body
  expectProblem 403 "origin_not_allowed" refused
  when (isJust (header "Access-Control-Allow-Origin" refused)) (fail "A refused origin was named.")
  -- The token's nonce is the key: a supplied key is ignored.
  first <- post "public-submission-0001" [("Origin", allowed)] body
  expectStatus 200 first
  unless (decode first.simpleBody == Just (object ["status" .= ("received" :: Text)])) (fail "The submission did not answer received.")
  unless (header "Access-Control-Allow-Origin" first == Just allowed) (fail "The submission did not name the allowed origin.")
  -- The grant names the allowed origin, not the request's spelling of it.
  shouted <- send app methodGet path [("Origin", Char8.map toUpper allowed <> ":443")] Nothing
  unless (header "Access-Control-Allow-Origin" shouted == Just allowed) (fail ("The grant echoed the request's spelling: " <> show (header "Access-Control-Allow-Origin" shouted)))
  replay <- post "public-submission-0099" [("Origin", allowed)] body
  unless (replay.simpleStatus == first.simpleStatus && replay.simpleBody == first.simpleBody) (fail "A replay answered differently.")
  conflict <- post "" [] (withToken token (submissionBody 1 [(q1, boolean False), (q2, text "ada@example.com")]))
  expectProblem 409 "request_key_conflict" conflict
  -- A caller with no origin, such as a server, may submit.
  serverToken <- formToken app path
  serverSide <- post "" [] (withToken serverToken (submissionBody 1 [(q1, boolean False), (q2, text "bob@example.com")]))
  expectStatus 200 serverSide
  progress <- instrumentProgress config caller instrument
  unless (fmap (.visitorSubmissions) progress == Right (Just 2)) (fail ("The owner's progress did not count both visitors: " <> show progress))
  -- Every problem in one answer, naming questions and never the answer.
  invalidToken <- formToken app path
  invalid <- post "" [("Origin", allowed)] (withToken invalidToken (submissionBody 1 [(q2, text secretSentence)]))
  expectProblem 422 "answer_invalid" invalid
  unless (header "Access-Control-Allow-Origin" invalid == Just allowed) (fail "A validation problem did not name the allowed origin.")
  case decode invalid.simpleBody of
    Just (Object problem)
      | Just (Array items) <- KeyMap.lookup "errors" problem,
        [Just (String one), Just (String two)] <- [itemQuestion item | item <- foldr (:) [] items],
        (one, two) == (questionIdText q1, questionIdText q2) || (one, two) == (questionIdText q2, questionIdText q1) ->
          pure ()
    _ -> fail ("The answer problems did not name both questions once: " <> show invalid.simpleBody)
  when (Text.encodeUtf8 secretSentence `Bytes.isInfixOf` Lazy.toStrict invalid.simpleBody) (fail "A problem repeated an answer.")
  staleToken <- formToken app path
  stale <- post "" [] (withToken staleToken (submissionBody 2 [(q1, boolean True), (q2, text "ada@example.com")]))
  expectProblem 409 "form_changed" stale
  -- The envelope and token are checked after the form and the origin.
  missingToken <- post "public-submission-0005" [] (submissionBody 1 [(q1, boolean True)])
  expectProblem 400 "form_token_required" missingToken
  forged <- post "" [] (withToken "bm90LWEtdG9rZW4.c2lnbmF0dXJl" (submissionBody 1 [(q1, boolean True)]))
  expectProblem 409 "form_expired" forged
  noRevision <- post "" [] (object ["token" .= token, "answers" .= ([] :: [Value])])
  expectProblem 400 "invalid_request" noRevision
  blankToken <- formToken app path
  blank <- post "" [] (withToken blankToken (object ["revision" .= (1 :: Int), "answers" .= [object ["question" .= questionIdText q3, "blank" .= True]]]))
  expectProblem 400 "invalid_request" blank
  malformedFromOther <- post "public-submission-0006" [("Origin", other)] (object ["answers" .= ("none" :: Text)])
  expectProblem 403 "origin_not_allowed" malformedFromOther
  where
    itemQuestion = \case
      Object item -> KeyMap.lookup "questionId" item
      _ -> Nothing

-- Isolation ------------------------------------------------------------------

verifyIsolation :: Application -> IO ()
verifyIsolation app = do
  forM_ ["/instruments", "/my/invitations", "/results", "/responses/response_01h455vb4pex5vsknk084sn041", "/operator", "/operator/erasures"] $ \path ->
    forM_ [[], [("Authorization", "Bearer mondo-test-response-bearer")]] $ \credential -> do
      response <- send app methodGet path credential Nothing
      expectProblem 404 "route_not_found" response
  plain <- send app methodGet "/health/ready" [] Nothing
  expectStatus 200 plain
  expectSafeHeaders plain
  withCredentials <- send app methodGet "/f/instrument_00000000000000000000000000" [("Cookie", "session=1"), ("Authorization", "Bearer mondo-test-response-bearer")] Nothing
  without <- send app methodGet "/f/instrument_00000000000000000000000000" [] Nothing
  unless
    (withCredentials.simpleStatus == without.simpleStatus && withCredentials.simpleBody == without.simpleBody && withCredentials.simpleHeaders == without.simpleHeaders)
    (fail "Credentials changed the public answer.")

-- | An unknown identifier, a malformed one, a draft, a closed instrument and
-- one with public access off are the same refusal on every method.
verifyUniformMissing :: AppConfig -> Application -> Caller -> Application -> InstrumentId -> IO ()
verifyUniformMissing config owner caller app _ = do
  draft <- createInstrument config caller "Draft form"
  closed <- openInstrument config owner caller "Closed form"
  ended <- author config caller closed EndInstrument
  unless (ended == AcceptedInstrument) (fail "Closing failed.")
  off <- openInstrument config owner caller "Withdrawn form"
  setAccess owner off "public-access-off-0001" (object ["enabled" .= False, "allowedOrigins" .= ([] :: [Text])])
  let paths =
        [ "/f/instrument_00000000000000000000000000",
          "/f/not-an-identifier",
          "/f/" <> Text.encodeUtf8 (instrumentIdText draft),
          "/f/" <> Text.encodeUtf8 (instrumentIdText closed),
          "/f/" <> Text.encodeUtf8 (instrumentIdText off)
        ]
  responses <- concat <$> traverse (\path -> traverse (\method -> send app method path ([("Origin", allowed), ("Idempotency-Key", "public-missing-0001")] <> json) (body method)) [methodGet, methodPost, methodOptions]) paths
  forM_ responses (expectProblem 404 "form_not_found")
  case responses of
    first : rest | all (\response -> response.simpleBody == first.simpleBody && response.simpleHeaders == first.simpleHeaders) rest -> pure ()
    _ -> fail "The refusals of unavailable forms differ."
  where
    body method = if method == methodPost then Just (encode (submissionBody 1 [(q1, boolean True)])) else Nothing

-- | The size and entry bounds come before any lookup: they hold for an
-- unknown form, and a chunked body is bounded too.
verifyBounds :: Application -> ByteString -> IO ()
verifyBounds app path = forM_ [path, wellFormedUnknown, "/f/instrument_00000000000000000000000000"] $ \target -> do
  large <- send app methodPost target (("Idempotency-Key", "public-bounds-0001") : json) (Just (oversized 65537))
  expectProblem 413 "request_too_large" large
  chunked <- sendChunked app target (oversized 65537)
  expectProblem 413 "request_too_large" chunked
  many <- send app methodPost target (("Idempotency-Key", "public-bounds-0002") : json) (Just (encode (submissionBody 1 (replicate 201 (q1, boolean True)))))
  expectProblem 400 "invalid_request" many
  notJson <- send app methodPost target (("Idempotency-Key", "public-bounds-0003") : json) (Just "{")
  expectProblem 400 "invalid_request" notJson

verifyAccessOff :: Application -> Application -> InstrumentId -> ByteString -> IO ()
verifyAccessOff owner app instrument path = do
  setAccess owner instrument "public-access-off-0002" (object ["enabled" .= False, "allowedOrigins" .= ([] :: [Text])])
  readAfter <- send app methodGet path [] Nothing
  expectProblem 404 "form_not_found" readAfter
  postAfter <- send app methodPost path (("Idempotency-Key", "public-after-off-0001") : json) (Just (encode (submissionBody 1 [(q1, boolean True), (q2, text "ada@example.com")])))
  expectProblem 404 "form_not_found" postAfter

-- | With the database refusing connections, a lookup is unavailable, while
-- the bounds still answer: they perform no lookup.
verifyDisconnected :: Text -> AppConfig -> Application -> Application -> ByteString -> [(Locale, Application, ByteString)] -> IO ()
verifyDisconnected url config app limited path localized = do
  database <- case [Text.drop 7 part | part <- Text.words url, "dbname=" `Text.isPrefixOf` part] of
    name : _ -> pure name
    [] -> fail "The test database URL names no database."
  let maintenance = Text.unwords ([part | part <- Text.words url, not ("dbname=" `Text.isPrefixOf` part)] <> ["dbname=postgres"])
      admin statement = do
        (code, _, errors) <- readProcessWithExitCode "psql" ["-X", "-q", "-v", "ON_ERROR_STOP=1", "-d", Text.unpack maintenance, "-c", statement] ""
        unless (code == ExitSuccess) (fail ("Administering the test database failed: " <> errors))
  let settings = ExchangeSettings ExchangePostgres 2 20000
      sharing = newSharingLimiter defaultRates (pure 0) (pure (posixSecondsToUTCTime 0)) tokenKey
      client = ClientV4 0xc0000209
  sender <- sharing
  receiver <- sharing
  metrics <- newIORef []
  outbound <- newExchanger sender settings (pure 0) (\ok -> modifyIORef' metrics (ok :))
  inbound <- newExchanger receiver settings (pure 0) (const (pure ()))
  expectAdmissions "Outage fixture spends a batch" 6 (replicateM 6 (takeRequest sender client SubmitRequest))
  started <- monotonicSeconds
  (lookup', html, large, many, drained) <- withPostgresRound config (ReplicaId "outage-sender!!!") outbound $ \roundA -> do
    results <- bracket_
      (admin ("ALTER DATABASE \"" <> Text.unpack database <> "\" ALLOW_CONNECTIONS false"))
      (admin ("ALTER DATABASE \"" <> Text.unpack database <> "\" ALLOW_CONNECTIONS true"))
      $ do
        admin ("SELECT pg_terminate_backend(pid) FROM pg_stat_activity WHERE datname = '" <> Text.unpack database <> "' AND pid <> pg_backend_pid()")
        lookup' <- send app methodGet path [] Nothing
        html <- forM localized $ \(locale, targetApp, target) -> do
          found <- send targetApp methodGet target [] Nothing
          missing <- send targetApp methodGet (wellFormedUnknown <> "/form") [] Nothing
          pure (locale, found, missing)
        large <- send app methodPost wellFormedUnknown (("Idempotency-Key", "public-bounds-0004") : json) (Just (oversized 65537))
        many <- send app methodPost wellFormedUnknown (("Idempotency-Key", "public-bounds-0005") : json) (Just (encode (submissionBody 1 (replicate 201 (q1, boolean True)))))
        -- The limiter needs no database: a drained client is refused during the outage.
        drained <- traverse (const (sendFrom (peer 9) limited methodPost wellFormedUnknown (("Idempotency-Key", "public-outage-0001") : json) (Just (encode (submissionBody 1 []))))) [1 .. 7 :: Int]
        assertRounds False [roundA]
        verifyAdmission "Outage exchange leaves local spending intact" (Left 10) (takeRequest sender client SubmitRequest)
        pure (lookup', html, large, many, drained)
    let reconnect remaining = do
          ok <- roundA
          unless ok $
            if remaining <= (0 :: Int)
              then fail "The pending rate exchange did not recover after reopening the database."
              else threadDelay 100000 >> reconnect (remaining - 1)
    reconnect 10
    pure results
  ended <- monotonicSeconds
  unless (ended - started < 60) (fail "The test database did not reopen within the publication's lifetime.")
  withPostgresRound config (ReplicaId "outage-receiver!") inbound $ \roundB -> do
    assertRounds True [roundB, roundB]
    verifyAdmission "Recovery delivered the pending batch once" (Left 10) (takeRequest receiver client SubmitRequest)
  outcomes <- readIORef metrics
  case outcomes of
    True : False : previous | all not previous -> pure ()
    _ -> fail "The real outage rounds did not record failure and recovery."
  forM_ (take 6 drained) (expectProblem 503 "dependency_unavailable")
  forM_ (drop 6 drained) (expectProblem 429 "rate_limited")
  forM_ html $ \(locale, found, missing) -> do
    let sentence = case locale of
          English -> "Your answers could not be sent right now. Try again later."
          Japanese -> "現在、回答を送信できません。時間をおいて、もう一度お試しください。"
    forM_ [found, missing] $ \response -> do
      expectStatus 503 response
      expectPageHeaders False response
      expectLocalized locale sentence response
    expectSamePage found missing
  expectProblem 503 "dependency_unavailable" lookup'
  expectProblem 413 "request_too_large" large
  expectProblem 400 "invalid_request" many

-- The automation check ------------------------------------------------------

verifyAutomation :: AppConfig -> Application -> Caller -> PublicSettings -> Limiter -> InstrumentId -> ByteString -> IO ()
verifyAutomation config owner caller public unlimited instrument path = do
  counters <- newCounters config.meter
  let healthy = boolCheck "all" (pure True)
      withCounters limiter = Public.mkPublicAppWith limiter counters
      answers = submissionBody 1 [(q1, boolean True), (q2, text "carol@example.com")]
      post app target value = send app methodPost target json (Just (encode value))
      visitors = either (const Nothing) (.visitorSubmissions) <$> instrumentProgress config caller instrument
  app <- withCounters unlimited config public healthy healthy
  before <- visitors
  -- The form document carries the token, its window and the decoy name.
  document <- send app methodGet path [] Nothing
  case decode document.simpleBody of
    Just (Object fields)
      | Just (String _) <- KeyMap.lookup "token" fields,
        KeyMap.lookup "minimumFillSeconds" fields == Just (Number 0),
        Just (String _) <- KeyMap.lookup "expiresAt" fields,
        KeyMap.lookup "decoyField" fields == Just (String "website"),
        not (KeyMap.member "work" fields) ->
          pure ()
    _ -> fail ("The form document lacks its token fields: " <> show document.simpleBody)
  -- Too soon after the read: answered as received, and nothing is created.
  patient <- withCounters unlimited config public {automation = automationWith 60 [] tokenKey} healthy healthy
  early <- formToken patient path
  tooFast <- post patient path (withToken early answers)
  expectReceived tooFast
  -- A filled decoy is dropped the same way.
  decoyToken <- formToken app path
  decoy <- post app path (withDecoy (withToken decoyToken answers))
  expectReceived decoy
  unless (decoy.simpleBody == tooFast.simpleBody) (fail "Two drops answered differently.")
  -- A dropped token is answered from memory as an accepted one would be:
  -- the same answers again as received, other answers as a key conflict.
  -- Answers that do not validate are refused before anything is dropped.
  post app path (withToken decoyToken answers) >>= expectReceived
  post app path (withToken decoyToken (submissionBody 1 [(q1, boolean False), (q2, text "dave@example.com")])) >>= expectProblem 409 "request_key_conflict"
  invalidDecoy <- formToken app path
  post app path (withDecoy (withToken invalidDecoy (submissionBody 1 [(q1, boolean True), (q2, text "not an address")]))) >>= expectProblem 422 "answer_invalid"
  after <- visitors
  unless (after == before) (fail ("A dropped submission was stored: " <> show (before, after)))
  -- A token of another form, an old token and a future token have expired.
  issued <- formToken app path
  elsewhere <- post app "/f/instrument_01h455vb4pex5vsknk084sn0zz" (withToken issued answers)
  expectProblem 404 "form_not_found" elsewhere
  nonce <- getRandomBytes 16
  now <- epochMilliseconds <$> getCurrentTime
  let crafted issuedAt = encodeToken (TokenKeys tokenKey []) (TokenPayload instrument 1 issuedAt nonce)
  forM_ [now - 7201000, now + 60000] $ \issuedAt -> do
    aged <- post app path (withToken (crafted issuedAt) answers)
    expectProblem 409 "form_expired" aged
  -- The window's edges, to the millisecond: before the minimum fill time
  -- is a drop, a token up to five seconds in the future is tolerated, and
  -- the maximum age is inclusive.
  current <- readPublicForm config instrument >>= either (fail . show) pure
  let base = 1800000000000
      at' offset = posixSecondsToUTCTime (fromIntegral (base + offset) / 1000)
      presentedAt revision = Presented {encoding = JsonBody, revision, token = Just (crafted base), decoy = Nothing, work = Nothing, origin = Nothing, explicitKey = Nothing}
      verdict offset = checkSubmission (automationWith 2 [] tokenKey) (at' offset) current (presentedAt 1)
      passes = \case
        Pass _ -> True
        _ -> False
      -- A drop keeps the token's key, so a retry can be answered alike.
      droppedAs reason = \case
        Drop found (Just _) -> found == reason
        _ -> False
  unless (droppedAs DropTooFast (verdict 1999) && passes (verdict 2000)) (fail "The minimum fill time was not exact.")
  unless (droppedAs DropTooFast (verdict (-5000)) && verdict (-5001) == Refuse FormExpired) (fail "A future token was not bounded.")
  unless (passes (verdict 7200000) && verdict 7200001 == Refuse FormExpired) (fail "The maximum age was not exact.")
  unless (checkSubmission (automationWith 2 [] tokenKey) (at' 3000) current (presentedAt 2) == Refuse FormChanged) (fail "A revision unlike the token's was not form_changed.")
  otherForm <- openInstrument config owner caller "Second public form"
  let otherPath = "/f/" <> Text.encodeUtf8 (instrumentIdText otherForm)
  crossToken <- formToken app otherPath
  crossed <- post app path (withToken crossToken answers)
  expectProblem 409 "form_expired" crossed
  -- After a key rotation, a token signed with the previous key still works.
  rotated <- withCounters unlimited config public {automation = automationWith 0 [tokenKey] "public-endpoint-rotated-form-token-key-32"} healthy healthy
  beforeRotation <- formToken app path
  rotatedAnswer <- post rotated path (withToken beforeRotation answers)
  expectReceived rotatedAnswer
  afterRotation <- visitors
  unless (afterRotation == fmap (+ 1) before) (fail ("A token from before the rotation was not accepted: " <> show (before, afterRotation)))
  -- Proof of work: the form names it; without a counter, a submission is dropped.
  setAccess owner otherForm "public-access-work-0001" (object ["enabled" .= True, "allowedOrigins" .= [Text.decodeUtf8 allowed], "proofOfWork" .= True])
  workDocument <- send app methodGet otherPath [] Nothing
  case decode workDocument.simpleBody of
    Just (Object fields) | KeyMap.lookup "work" fields == Just (object ["algorithm" .= ("sha256-leading-zero-bits" :: Text), "bits" .= (8 :: Int)]) -> pure ()
    _ -> fail ("The form did not ask for proof of work: " <> show workDocument.simpleBody)
  let otherVisitors = either (const Nothing) (.visitorSubmissions) <$> instrumentProgress config caller otherForm
  lazy <- formToken app otherPath
  expectReceived =<< post app otherPath (withToken lazy answers)
  wrong <- formToken app otherPath
  expectReceived =<< post app otherPath (withWork "x" (withToken wrong answers))
  unworked <- otherVisitors
  unless (unworked `elem` [Nothing, Just 0]) (fail ("A submission without proof of work was stored: " <> show unworked))
  worker <- formToken app otherPath
  let counter = head' [candidate | index <- [0 :: Int ..], let candidate = Text.pack (show index), validWork 8 worker candidate]
  expectReceived =<< post app otherPath (withWork counter (withToken worker answers))
  worked <- otherVisitors
  unless (worked == Just 1) (fail ("A submission with proof of work was not stored: " <> show worked))
  -- Plain posts: without a token, only from an allowed origin with a key.
  setAccess owner otherForm "public-access-plain-0001" (object ["enabled" .= True, "allowedOrigins" .= [Text.decodeUtf8 allowed], "plainPost" .= True])
  let plain headers = send app methodPost otherPath (headers <> json) (Just (encode answers))
  noOrigin <- plain [("Idempotency-Key", "public-plain-0001")]
  expectProblem 400 "form_token_required" noOrigin
  noKey <- plain [("Origin", allowed)]
  expectProblem 400 "invalid_request" noKey
  keyed <- plain [("Origin", allowed), ("Idempotency-Key", "public-plain-0001")]
  expectReceived keyed
  plainCount <- otherVisitors
  unless (plainCount == Just 2) (fail ("A plain post was not stored: " <> show plainCount))
  where
    expectReceived response = do
      expectStatus 200 response
      unless (decode response.simpleBody == Just (object ["status" .= ("received" :: Text)])) (fail ("Not answered as received: " <> show response.simpleBody))
    withDecoy = \case
      Object fields -> Object (KeyMap.insert "website" (String "https://spam.example") fields)
      other' -> other'
    withWork counter = \case
      Object fields -> Object (KeyMap.insert "work" (String counter) fields)
      other' -> other'
    head' = \case
      found : _ -> found
      [] -> error "No counter found."

-- The daily cap ---------------------------------------------------------------

-- | A full cap is the limiter's refusal with the seconds until the next UTC
-- midnight; identical retries racing for the last slot are one admission.
verifyCap :: Text -> AppConfig -> Application -> Caller -> Application -> IO ()
verifyCap url config owner caller app = do
  instrument <- openInstrument config owner caller "Capped public form"
  setAccess owner instrument "public-access-cap-0001" (object ["enabled" .= True, "allowedOrigins" .= [Text.decodeUtf8 allowed], "dailyCap" .= (2 :: Int)])
  let path = "/f/" <> Text.encodeUtf8 (instrumentIdText instrument)
      answers value = submissionBody 1 [(q1, boolean value), (q2, text "dana@example.com")]
      post token value = send app methodPost path json (Just (encode (withToken token (answers value))))
      scalar sql = do
        (code, out, errors) <- readProcessWithExitCode "psql" ["-X", "-q", "-A", "-t", "-d", Text.unpack url, "-c", sql] ""
        unless (code == ExitSuccess) (fail ("Reading the test database failed: " <> errors))
        pure (filter (/= '\n') out)
      admitted = scalar ("SELECT coalesce(sum(count),0) FROM mondo.public_intake_counts WHERE outcome='accepted' AND instrument_id='" <> Text.unpack (instrumentIdText instrument) <> "'")
  first <- formToken app path
  post first True >>= expectStatus 200
  -- Ten identical retries race for the last slot: one admission, all received.
  last' <- formToken app path
  waits <- forM [1 .. 10 :: Int] $ \_ -> do
    done <- newEmptyMVar
    _ <- forkFinally (post last' True) (putMVar done)
    pure done
  raced <- traverse (\done -> takeMVar done >>= either throwIO pure) waits
  forM_ raced (expectStatus 200)
  unless (all ((== (head' raced).simpleBody) . (.simpleBody)) raced) (fail "Racing retries answered differently.")
  count <- admitted
  unless (count == "2") (fail ("Racing retries were not one admission: " <> count))
  conflict <- post last' False
  expectProblem 409 "request_key_conflict" conflict
  -- The cap is full: the limiter's refusal, with the seconds to midnight.
  late <- formToken app path
  full <- post late True
  expectProblem 429 "rate_limited" full
  case header "Retry-After" full >>= readMaybe . Char8.unpack of
    Just (seconds :: Int) | seconds >= 1 && seconds <= 86400 -> pure ()
    _ -> fail ("A full cap did not say when to retry: " <> show full.simpleHeaders)
  after <- admitted
  unless (after == "2") (fail ("A refusal at the cap was counted: " <> after))
  where
    head' = \case
      found : _ -> found
      [] -> error "No response."

-- Counts and the owner's report ------------------------------------------------

-- | Each request is counted once by instrument, hour and outcome, a first
-- acceptance by the guard, and an unknown identifier stores nothing. The
-- owner reads the counts; another person cannot.
verifyCounters :: Text -> AppConfig -> Application -> Caller -> Counters -> Application -> Application -> IO ()
verifyCounters url config owner caller counters app limited = do
  flushCounters config counters
  instrument <- openInstrument config owner caller "Counted public form"
  let identifier = instrumentIdText instrument
      path = "/f/" <> Text.encodeUtf8 identifier
      answers = submissionBody 1 [(q1, boolean True), (q2, text "erin@example.com")]
      post headers value = send app methodPost path (headers <> json) (Just (encode value))
      counted = psqlScalar url ("SELECT string_agg(outcome || '=' || total, ',' ORDER BY outcome) FROM (SELECT outcome, sum(count) AS total FROM mondo.public_intake_counts WHERE instrument_id='" <> Text.unpack identifier <> "' GROUP BY outcome) totals")
  send app methodGet path [] Nothing >>= expectStatus 200
  send app methodOptions path [("Origin", allowed)] Nothing >>= expectStatus 204
  token <- formToken app path
  post [] (withToken token answers) >>= expectStatus 200
  post [] (withToken token answers) >>= expectStatus 200
  decoyToken <- formToken app path
  post [] (Object (KeyMap.insert "website" (String "filled") (case withToken decoyToken answers of Object fields -> fields; _ -> mempty))) >>= expectStatus 200
  post [] answers >>= expectProblem 400 "form_token_required"
  post [("Origin", other)] answers >>= expectProblem 403 "origin_not_allowed"
  invalidToken <- formToken app path
  post [] (withToken invalidToken (submissionBody 1 [(q2, text "erin@example.com")])) >>= expectProblem 422 "answer_invalid"
  limitedAnswers <- traverse (const (sendFrom (peer 77) limited methodPost path json (Just (encode answers)))) [1 .. 7 :: Int]
  forM_ (take 6 limitedAnswers) (expectProblem 400 "form_token_required")
  forM_ (drop 6 limitedAnswers) (expectProblem 429 "rate_limited")
  send app methodPost wellFormedUnknown json (Just (encode answers)) >>= expectProblem 404 "form_not_found"
  flushCounters config counters
  first <- counted
  let expected = "accepted=1,dropped_decoy=1,invalid_answers=1,read=5,refused_origin=1,refused_rate=1,refused_token=7,replayed=1"
  unless (first == expected) (fail ("The counts were not one per request: " <> first))
  -- More requests add to the same rows.
  forM_ [1 .. 3 :: Int] (const (send app methodGet path [] Nothing >>= expectStatus 200))
  flushCounters config counters
  again <- counted
  unless (again == "accepted=1,dropped_decoy=1,invalid_answers=1,read=8,refused_origin=1,refused_rate=1,refused_token=7,replayed=1") (fail ("Later counts were not merged: " <> again))
  rows <- psqlScalar url ("SELECT count(*) - count(DISTINCT (hour, outcome)) FROM mondo.public_intake_counts WHERE instrument_id='" <> Text.unpack identifier <> "'")
  unless (rows == "0") (fail "An hour and outcome has more than one row.")
  unknown <- psqlScalar url "SELECT count(*) FROM mondo.public_intake_counts WHERE instrument_id='instrument_01h455vb4pex5vsknk084sn0zz'"
  unless (unknown == "0") (fail "An unknown identifier was stored.")
  -- The owner's report, over the authenticated API.
  now <- getCurrentTime
  let hourStart = now {utctDayTime = fromIntegral (floor (utctDayTime now / 3600) * 3600 :: Integer)}
      from = addUTCTime (-3600) hourStart
      to = addUTCTime 7200 hourStart
      stamp = Text.encodeUtf8 . Text.pack . iso8601Show
      reportPath start end = "/instruments/" <> Text.encodeUtf8 identifier <> "/intake?from=" <> stamp start <> "&to=" <> stamp end
  report <- sendJson owner methodGet (reportPath from to) Nothing Nothing
  expectStatus 200 report
  case decode report.simpleBody of
    Just (Object fields)
      | KeyMap.lookup "accepted" fields == Just (Number 1),
        Just (Array hours) <- KeyMap.lookup "hours" fields,
        sum [count | Object hour <- foldr (:) [] hours, Just (Object outcomes) <- [KeyMap.lookup "outcomes" hour], Just (Number count) <- [KeyMap.lookup "read" outcomes]] == 8,
        all (\case Object hour -> maybe False (\case Object outcomes -> not (KeyMap.member "accepted" outcomes); _ -> False) (KeyMap.lookup "outcomes" hour); _ -> False) hours ->
          pure ()
    _ -> fail ("The owner's report is not as counted: " <> show report.simpleBody)
  forM_ [reportPath from (addUTCTime (32 * 86400) from), reportPath to from] $ \badRange -> do
    refusedRange <- sendJson owner methodGet badRange Nothing Nothing
    unless
      (statusCode refusedRange.simpleStatus == 400 && "invalid_request" `Bytes.isInfixOf` Lazy.toStrict refusedRange.simpleBody)
      (fail ("A range over 31 days or ending before it starts was not refused: " <> show refusedRange.simpleBody))
  stranger <- maybe (fail "Invalid stranger.") pure (parseSubjectRef "person:public-intake-stranger")
  refused <- instrumentIntake config (Caller stranger Person Nothing False) instrument from to
  unless (refused == Left MissingInstrument) (fail ("Another person read the intake report: " <> show refused))

-- | One interval holds at most a thousand instruments.
verifyCounterBounds :: AppConfig -> IO ()
verifyCounterBounds config = do
  counters <- newCounters config.meter
  key <- newOutcomeKey
  let stub _ reply = reply (responseLBS status200 [] "")
      counting = countRequests counters key stub
      identifier index = "instrument_01h455vb4pex5vsknk08" <> Text.justifyRight 6 '0' (Text.pack (show (index :: Int)))
  forM_ [1 .. 1001] $ \index -> send counting methodGet ("/f/" <> Text.encodeUtf8 (identifier index)) [] Nothing
  held <- bufferedInstruments counters
  unless (held == 1000) (fail ("The counters held " <> show held <> " instruments."))
  -- A form the handler found has a budget of its own, so invented
  -- identifiers counted before any lookup cannot displace its counts.
  let found request reply = reportFound key (vault request) >> reply (responseLBS status200 [] "")
  forM_ [1 .. 10 :: Int] $ \_ -> send (countRequests counters key found) methodGet ("/f/" <> Text.encodeUtf8 (identifier 5000)) [] Nothing
  kept <- bufferedInstruments counters
  unless (kept == 1001) (fail ("A found form was displaced by invented identifiers: " <> show kept))

-- | Accepted totals follow the disclosure policy, and no breakdown reveals a
-- suppressed count.
verifyDisclosure :: IO ()
verifyDisclosure = do
  disclosure <- maybe (fail "No disclosure.") pure (disclosurePolicy Attributed 5)
  let first = read "2026-12-17 01:00:00 UTC"
      second = read "2026-12-17 02:00:00 UTC"
      report = discloseIntake disclosure [(first, "accepted", 2), (first, "replayed", 1), (first, "dropped_decoy", 4), (second, "accepted", 6)]
  case report of
    IntakeReport (Just 8) [IntakeHour _ Nothing early, IntakeHour _ Nothing _]
      | early == Map.fromList [("dropped_decoy", 4)] -> pure ()
    _ -> fail ("A small hourly count was disclosed: " <> show report)
  case discloseIntake disclosure [(first, "accepted", 2), (first, "read", 9)] of
    IntakeReport Nothing [IntakeHour _ Nothing outcomes] | outcomes == Map.fromList [("read", 9)] -> pure ()
    unexpected -> fail ("A small total was disclosed: " <> show unexpected)
  case discloseIntake disclosure [(first, "accepted", 5), (second, "accepted", 0), (second, "replayed", 2)] of
    IntakeReport (Just 5) [IntakeHour _ (Just 5) _, IntakeHour _ (Just 0) later] | later == Map.fromList [("replayed", 2)] -> pure ()
    unexpected -> fail ("A disclosable breakdown was hidden: " <> show unexpected)

psqlScalar :: Text -> String -> IO String
psqlScalar url sql = do
  (code, out, errors) <- readProcessWithExitCode "psql" ["-X", "-q", "-A", "-t", "-d", Text.unpack url, "-c", sql] ""
  unless (code == ExitSuccess) (fail ("Reading the test database failed: " <> errors))
  pure (filter (/= '\n') out)

-- The served form ----------------------------------------------------------------

-- | The HTML form: what comes before the first control, one control per
-- question, the hidden fields, the framing policy, escaping, and fixed pages
-- for every refusal.
verifyFormPage :: AppConfig -> Application -> Caller -> Application -> Application -> IO ()
verifyFormPage config owner caller app limited = do
  instrument <- openInstrument config owner caller "Distinct landing title 7f3a"
  let pagePath identifier = "/f/" <> Text.encodeUtf8 (instrumentIdText identifier) <> "/form"
      ids = map questionIdText [q1, q2, q3]
  -- A browser that asks for JSON still gets the page.
  page <- send app methodGet (pagePath instrument) [("Accept", "application/json")] Nothing
  expectStatus 200 page
  expectPageHeaders True page
  let body = Text.decodeUtf8 (Lazy.toStrict page.simpleBody)
      at needle = Text.length (fst (Text.breakOn needle body))
      firstControl = minimum [at ("name=\"" <> identifier <> "\"") | identifier <- ids]
  policy <- maybe (fail "The form has no content security policy.") pure (header "Content-Security-Policy" page)
  unless
    ( "default-src 'none'; base-uri 'none'; style-src 'sha256-" `Bytes.isPrefixOf` policy
        && "; form-action 'self'; frame-ancestors https://www.example.com" `Bytes.isSuffixOf` policy
        && isNothing (header "X-Frame-Options" page)
        && header "Referrer-Policy" page == Just "same-origin"
    )
    (fail ("The form's policy is not as specified: " <> show page.simpleHeaders))
  let scripts = [fst (Text.breakOn "</script>" rest) | rest <- drop 1 (Text.splitOn "<script>" body)]
      hashScript script =
        "'sha256-" <> Ram.convertToBase Ram.Base64 (Ram.convert (hash (Text.encodeUtf8 script) :: Digest SHA256) :: ByteString) <> "'"
      declared = [drop 1 (Char8.words directive) | directive <- Char8.split ';' policy, take 1 (Char8.words directive) == ["script-src"]]
  unless (length scripts == 2 && declared == [map hashScript scripts]) $
    fail "Only the two rendered inline scripts should be allowed."
  unless
    ( all (\needle -> at needle < firstControl) ["The team reads these answers.", "read by the owner of this form", "kept for 30 days"]
        && not ("Distinct landing title" `Text.isInfixOf` body)
        && "<title>Form</title>" `Text.isInfixOf` body
        && Text.count ("name=\"" <> questionIdText q1 <> "\"") body == 2
        && Text.count ("name=\"" <> questionIdText q2 <> "\"") body == 1
        && Text.count ("name=\"" <> questionIdText q3 <> "\"") body == 1
        && Text.count "name=\"mondo_token\"" body == 1
        && "name=\"mondo_revision\" value=\"1\"" `Text.isInfixOf` body
        && "name=\"website\" tabindex=\"-1\" autocomplete=\"off\"" `Text.isInfixOf` body
        && "class=\"decoy\" aria-hidden=\"true\"" `Text.isInfixOf` body
        && "action=\"/f/" `Text.isInfixOf` body
        && "novalidate" `Text.isInfixOf` body
        && Text.count "<script" body == 2
        && Text.count "<section class=\"page\">" body == 1
        && "class=\"back\" hidden=\"hidden\"" `Text.isInfixOf` body
        && not ("data-work-bits=" `Text.isInfixOf` body)
    )
    (fail ("The served form is not as specified: " <> Text.unpack body))
  -- With no allowed origin, no page may frame the form.
  hidden <- openInstrument config owner caller "Unframed form"
  setAccess owner hidden "public-access-unframed-01" (object ["enabled" .= True, "allowedOrigins" .= ([] :: [Text]), "proofOfWork" .= True])
  unframed <- send app methodGet (pagePath hidden) [] Nothing
  expectStatus 200 unframed
  unless
    ( maybe False ("; frame-ancestors 'none'" `Bytes.isSuffixOf`) (header "Content-Security-Policy" unframed)
        && header "X-Frame-Options" unframed == Just "DENY"
        && bodyHas "data-work-bits=\"8\"" unframed
        && bodyHas "<button type=\"submit\" disabled=\"disabled\">" unframed
        && bodyHas "<noscript><p class=\"notice\">This form needs JavaScript to be sent." unframed
    )
    (fail ("An unframed form is not as specified: " <> show unframed.simpleHeaders))
  -- No value of a definition becomes markup.
  let hostile = "<script>alert(1)</script>\"></textarea><img src=x>"
  escaped <-
    openInstrumentWith config owner caller "Hostile form" $
      Definition
        [ Question q1 hostile (SingleChoice [Option "first" hostile, Option "second" "Second"]) True Nothing Nothing,
          Question q3 hostile (FreeText 200) False Nothing Nothing
        ]
        hostile
  hostilePage <- send app methodGet (pagePath escaped) [] Nothing
  expectStatus 200 hostilePage
  let hostileBody = Lazy.toStrict hostilePage.simpleBody
  unless
    (countInfix "<script" hostileBody == 2 && countInfix "<img" hostileBody == 0 && countInfix "</textarea>" hostileBody == 1)
    (fail ("A definition's text became markup: " <> show hostileBody))
  -- Every unavailable form is the same fixed page.
  draft <- createInstrument config caller "Draft page"
  closed <- openInstrument config owner caller "Closed page"
  ended <- author config caller closed EndInstrument
  unless (ended == AcceptedInstrument) (fail "Closing failed.")
  off <- openInstrument config owner caller "Withdrawn page"
  setAccess owner off "public-access-page-off-01" (object ["enabled" .= False, "allowedOrigins" .= ([] :: [Text])])
  let unavailable = [wellFormedUnknown <> "/form", "/f/not-an-identifier/form", pagePath draft, pagePath closed, pagePath off]
  pageReads <- traverse (\target -> send app methodGet target [("Origin", allowed)] Nothing) unavailable
  posts <- traverse (\target -> formPost app target [("Origin", self)] [("mondo_revision", "1"), (questionIdText q1, "yes")]) unavailable
  let missing = pageReads <> posts
  forM_ missing $ \response -> do
    expectStatus 404 response
    expectPageHeaders False response
  case missing of
    first : rest | all (\response -> response.simpleBody == first.simpleBody && response.simpleHeaders == first.simpleHeaders) rest -> pure ()
    _ -> fail "The pages of unavailable forms differ."
  unless (all (bodyHas "This form is not available.") missing) (fail "The missing page does not say so.")
  -- A client over its rate gets the same fixed page for any form.
  existing <- traverse (const (sendFrom (peer 31) limited methodGet (pagePath instrument) [] Nothing)) [1 .. 61 :: Int]
  unknown <- traverse (const (sendFrom (peer 32) limited methodGet (wellFormedUnknown <> "/form") [] Nothing)) [1 .. 61 :: Int]
  case (last existing, last unknown) of
    (left, right) -> do
      forM_ [left, right] $ \response -> do
        expectStatus 429 response
        expectPageHeaders False response
        when (isNothing (header "Retry-After" response)) (fail "The rate page has no Retry-After.")
      unless (left.simpleBody == right.simpleBody && bodyHas "Too many submissions" left) (fail "The rate pages differ.")
  where
    countInfix needle haystack = length (splitOn needle haystack) - 1
    splitOn needle haystack = case Bytes.breakSubstring needle haystack of
      (before, after)
        | Bytes.null after -> [before]
        | otherwise -> before : splitOn needle (Bytes.drop (Bytes.length needle) after)

-- Check opposite form and process locales so each page reveals its source.
verifyLocalizedPages :: AppConfig -> Application -> Caller -> PublicSettings -> Application -> Application -> IO (ByteString, ByteString)
verifyLocalizedPages config owner caller settings english japanese = do
  ja <- openInstrument config owner caller "日本語フォーム"
  en <- openInstrument config owner caller "Default English wording"
  setAccess owner ja "public-access-localized-ja" (object ["enabled" .= True, "locale" .= ("ja" :: Text), "dailyCap" .= (1 :: Int)])
  setAccess owner en "public-access-localized-en" (object ["enabled" .= True, "dailyCap" .= (1 :: Int)])
  offEn <- openInstrument config owner caller "Private English wording"
  offJa <- openInstrument config owner caller "Private Japanese wording"
  closed <- openInstrument config owner caller "Closed Japanese wording"
  draft <- createInstrument config caller "Unpublished wording"
  setAccess owner offEn "public-access-localized-off-en" (object ["enabled" .= False])
  setAccess owner offJa "public-access-localized-off-ja" (object ["enabled" .= False, "locale" .= ("ja" :: Text)])
  setAccess owner closed "public-access-localized-closed" (object ["enabled" .= True, "locale" .= ("ja" :: Text)])
  ended <- author config caller closed EndInstrument
  unless (ended == AcceptedInstrument) (fail "Closing the Japanese fixture failed.")

  let jaPath = pagePathOf ja
      enPath = pagePathOf en
      unknown = wellFormedUnknown <> "/form"
      missing = unknown : "/f/not-an-identifier/form" : map pagePathOf [offEn, offJa, closed, draft]
      processCases =
        [ (English, english, jaPath, "This form is not available.", "Too many submissions were sent.", "The form could not be read.", "The form sent more than it may.", "This form cannot be sent from this page."),
          (Japanese, japanese, enPath, "このフォームは利用できません。", "送信回数が上限に達しました。", "フォームを読み取れませんでした。", "送信内容が上限を超えています。", "このページからこのフォームを送信することはできません。")
        ]
      required = [(questionIdText q1, "yes"), (questionIdText q2, "locale@example.com")]
      answers token = [("mondo_token", token), ("mondo_revision", "1")]
      languageWords =
        [ (Japanese, english, jaPath, "送信", "（必須）", "回答は送信後30日間保存され、その後削除されます。", "回答を受け付けました。"),
          (English, japanese, enPath, "Send", "(required)", "kept for 30 days", "Your answers were received.")
        ]

  forM_ languageWords $ \(locale, app, path, label, requiredMarker, retention, confirmation) -> do
    page <- send app methodGet path [] Nothing
    expectStatus 200 page
    forM_ [label, requiredMarker, retention, "The team reads these answers."] $ \sentence ->
      expectLocalized locale sentence page
    when (locale == Japanese) $ do
      expectLocalized locale "フォームの所有者が閲覧します。" page
      document <- send app methodGet (Bytes.take (Bytes.length path - Bytes.length "/form") path) [] Nothing
      expectStatus 200 document
      case decode document.simpleBody of
        Just (Object fields)
          | KeyMap.lookup "locale" fields == Just (String "ja"),
            Just (String attribution) <- KeyMap.lookup "attribution" fields,
            "フォームの所有者が閲覧します。" `Text.isInfixOf` attribution ->
              pure ()
        _ -> fail "The JSON form did not use Japanese attribution."
    token <- tokenIn page
    when (locale == Japanese) $ do
      invalid <- formPost app path [("Origin", self)] (answers token)
      expectStatus 422 invalid
      expectLocalized locale "この質問には回答が必要です。" invalid
    accepted <- formPost app path [("Origin", self)] (answers token <> required)
    expectStatus 200 accepted
    expectLocalized locale confirmation accepted

  forM_ processCases $ \(locale, app, path, unavailable, tooMany, badRequest, tooLarge, notAllowed) -> do
    reference <- send app methodGet unknown [] Nothing
    forM_ missing $ \target -> do
      readPage <- send app methodGet target [] Nothing
      postPage <- formPost app target [("Origin", self)] [("mondo_revision", "1")]
      forM_ [readPage, postPage] $ \response -> do
        expectStatus 404 response
        expectPageHeaders False response
        expectLocalized locale unavailable response
        expectSamePage reference response
    limiter <- newLimiter defaultRates (pure 5000)
    counters <- newCounters config.meter
    let healthy = boolCheck "all" (pure True)
    limited <- Public.mkPublicAppWith limiter counters config settings {locale} healthy healthy
    let encoded = (hContentType, "application/x-www-form-urlencoded")
        post from target = sendFrom (peer from) limited methodPost target [encoded, ("Origin", self)] (Just "mondo_revision=1")
    present <- last <$> replicateM 7 (post 51 path)
    absent <- last <$> replicateM 7 (post 52 unknown)
    expectSamePage present absent
    forM_ [present, absent] $ \response -> do
      expectStatus 429 response
      expectPageHeaders False response
      expectLocalized locale tooMany response
      unless (header "Retry-After" response == Just "10") (fail "Localized rate limit lacks Retry-After.")
    overflowToken <- pageToken app path
    cap <- formPost app path [("Origin", self)] (answers overflowToken <> required)
    malformed <- send app methodPost path [encoded, ("Origin", self)] (Just "field=%FF")
    oversizedPost <- send app methodPost path [encoded, ("Origin", self)] (Just (oversized 65537))
    refused <- formPost app path [("Origin", other)] (answers overflowToken <> required)
    forM_ [(429, tooMany, cap), (400, badRequest, malformed), (413, tooLarge, oversizedPost), (403, notAllowed, refused)] $ \(status, sentence, response) -> do
      expectStatus status response
      expectPageHeaders False response
      expectLocalized locale sentence response

  forM_
    [ (ja, Japanese, english, "このフォームを送信するにはJavaScriptが必要です。"),
      (en, English, japanese, "This form needs JavaScript to be sent.")
    ]
    $ \(instrument, locale, app, explanation) -> do
      setAccess owner instrument ("public-access-work-" <> Text.encodeUtf8 (localeTag locale)) $
        object ["enabled" .= True, "locale" .= localeTag locale, "proofOfWork" .= True]
      page <- send app methodGet (pagePathOf instrument) [] Nothing
      expectStatus 200 page
      expectLocalized locale explanation page
      unless (bodyHas "<noscript>" page && bodyHas "<button type=\"submit\" disabled=\"disabled\">" page) $
        fail "A localized proof-of-work form did not disable script-free submission."
  pure (jaPath, enPath)

expectLocalized :: Locale -> Text -> SResponse -> IO ()
expectLocalized locale sentence response =
  unless
    (bodyHas (Text.encodeUtf8 ("<html lang=\"" <> localeTag locale <> "\">")) response && bodyHas (Text.encodeUtf8 sentence) response)
    (fail ("Expected " <> Text.unpack (localeTag locale) <> " wording: " <> Text.unpack sentence <> " in " <> show response.simpleBody))

expectSamePage :: SResponse -> SResponse -> IO ()
expectSamePage left right =
  unless (left.simpleStatus == right.simpleStatus && left.simpleHeaders == right.simpleHeaders && left.simpleBody == right.simpleBody) $
    fail "Fixed pages differed by instrument."

-- Posting the served form -------------------------------------------------------

-- | The served form's post: acceptance and replay, a message per failing
-- question with the entered values, silent drops, a fresh form for an
-- expired token or a changed revision, the owner's success page, and pages
-- for every refusal.
verifyServedPosts :: Text -> AppConfig -> Application -> Caller -> PublicSettings -> Limiter -> Application -> IO ()
verifyServedPosts url config owner caller public unlimited app = do
  let healthy = boolCheck "all" (pure True)
      qn = question "question_01h455vb4pex5vsknk084sn0nn"
      qs = question "question_01h455vb4pex5vsknk084sn0ss"
  instrument <-
    openInstrumentWith config owner caller "Served posts" $
      Definition
        [ Question q1 "Did you visit before?" YesNo True Nothing Nothing,
          Question qn "How many times?" (NumberRange 0 100) True Nothing (Just (Section (Just "Your visits"))),
          Question qs "Why not?" (FreeText 200) True (Just (Conditional (Equals q1 (Bool False)))) (Just (Section Nothing)),
          Question q3 "Anything else?" (FreeText 200) False Nothing Nothing
        ]
        "The team reads these answers."
  let path = pagePathOf instrument
      responses = visitorResponses url instrument
      post = formPost app path [("Origin", self)]
      answers token values = ("mondo_token", token) : ("mondo_revision", "1") : values
      valid = [(questionIdText q1, "yes"), (questionIdText qn, "3"), (questionIdText qs, "skipped because the visitor came before"), (questionIdText q3, "Kept answer 41a7")]
  sectioned <- send app methodGet path [] Nothing
  unless
    ( countBody "<section class=\"page\">" sectioned == 3
        && bodyHas "<h2 tabindex=\"-1\">Your visits</h2>" sectioned
        && bodyHas "class=\"next\" hidden=\"hidden\"" sectioned
    )
    (fail "The script-free form did not expose all sections with navigation hidden.")
  setAccess owner instrument "sectioned-proof-of-work" (object ["enabled" .= True, "proofOfWork" .= True])
  withWork <- send app methodGet path [] Nothing
  unless
    ( countBody "<section class=\"page\">" withWork == 3
        && bodyHas "<button type=\"submit\" disabled=\"disabled\">" withWork
        && bodyHas "<noscript><p class=\"notice\">This form needs JavaScript to be sent." withWork
    )
    (fail "The sectioned form did not preserve the script requirement for proof of work.")
  setAccess owner instrument "sectioned-without-proof-of-work" (object ["enabled" .= True, "allowedOrigins" .= [Text.decodeUtf8 allowed]])
  token <- pageToken app path
  accepted <- post (answers token valid)
  expectConfirmation accepted
  (`expectCount` "1") =<< responses
  -- The appended event holds the kept answers and not the skipped one.
  kept <- psqlScalar url "SELECT count(*) FROM kiroku.events WHERE data::text LIKE '%Kept answer 41a7%'"
  skipped <- psqlScalar url "SELECT count(*) FROM kiroku.events WHERE data::text LIKE '%skipped because the visitor came before%'"
  unless (kept == "1" && skipped == "0") (fail ("A skipped answer was stored, or a kept one lost: " <> kept <> " " <> skipped))
  replayed <- post (answers token valid)
  expectConfirmation replayed
  (`expectCount` "1") =<< responses
  -- A required answer missing and text in a number field: both messages,
  -- the other values kept and escaped.
  second <- pageToken app path
  invalid <- post (answers second [(questionIdText qn, "ten"), (questionIdText q3, "\"><script>alert(1)</script>")])
  expectStatus 422 invalid
  expectPageHeaders True invalid
  unless
    ( bodyHas "This question needs an answer." invalid
        && bodyHas "This answer is not in the expected form." invalid
        && bodyHas ("aria-describedby=\"" <> Text.encodeUtf8 (questionIdText qn) <> "-problem\"") invalid
        && bodyHas "value=\"ten\"" invalid
        && bodyHas "&quot;&gt;&lt;script&gt;alert(1)&lt;/script&gt;</textarea>" invalid
        && countBody "<script" invalid == 2
        && bodyHas (Text.encodeUtf8 second) invalid
    )
    (fail ("The invalid form is not as specified: " <> show invalid.simpleBody))
  (`expectCount` "1") =<< responses
  -- After correcting it, the same token is accepted.
  let asksFollowUp = [(questionIdText q1, "no"), (questionIdText qn, "0")]
  missingFollowUp <- post (answers second asksFollowUp)
  expectStatus 422 missingFollowUp
  unless (bodyHas ("id=\"" <> Text.encodeUtf8 (questionIdText qs) <> "-problem\">This question needs an answer.") missingFollowUp) $
    fail "A required question on the active path did not get a problem."
  corrected <- post (answers second (asksFollowUp <> [(questionIdText qs, "First visit")]))
  expectConfirmation corrected
  (`expectCount` "2") =<< responses
  -- Drops: too soon, or the decoy filled, answered as received.
  counted <- newCounters config.meter
  patient <- Public.mkPublicAppWith unlimited counted config public {automation = automationWith 60 [] tokenKey} healthy healthy
  early <- pageToken patient path
  formPost patient path [("Origin", self)] (answers early valid) >>= expectConfirmation
  decoyToken <- pageToken app path
  post (("website", "https://spam.example") : answers decoyToken valid) >>= expectConfirmation
  (`expectCount` "2") =<< responses
  -- The dropped token again: its answers are confirmed, other answers meet
  -- the conflict page, and nothing is stored.
  post (answers decoyToken valid) >>= expectConfirmation
  post (answers decoyToken [(questionIdText q1, "no"), (questionIdText qn, "4"), (questionIdText qs, "First visit")]) >>= expectStatus 409
  (`expectCount` "2") =<< responses
  -- A forged or expired token: the form again with a new token, the values
  -- and the notice; sending it again is accepted.
  expired <- post (answers (Text.dropEnd 2 decoyToken <> "zz") [(questionIdText q1, "yes"), (questionIdText qn, "7")])
  expectStatus 409 expired
  fresh <- tokenIn expired
  unless
    (bodyHas "This form expired before it was sent." expired && bodyHas "value=\"7\"" expired && fresh /= decoyToken)
    (fail ("The expired form is not as specified: " <> show expired.simpleBody))
  post (answers fresh [(questionIdText q1, "yes"), (questionIdText qn, "7")]) >>= expectConfirmation
  (`expectCount` "3") =<< responses
  -- No origin, a null origin and another origin are refused.
  forM_ [[], [("Origin", "null")], [("Origin", other)]] $ \headers -> do
    refusedToken <- pageToken app path
    refused <- formPost app path headers (answers refusedToken valid)
    expectStatus 403 refused
    expectPageHeaders False refused
  -- Unexpected fields cannot choose a target and are never echoed.
  forM_ ["next", "redirect", "successUrl"] $ \field -> do
    fieldToken <- pageToken app path
    unexpected <- post ((field, "https://evil.example") : answers fieldToken valid)
    expectStatus 422 unexpected
    unless (bodyHas "The form sent a field it does not have." unexpected && not (bodyHas "evil.example" unexpected)) (fail "An unknown field was reflected.")
  -- The owner's success page, which no request can change.
  setAccess owner instrument "public-access-served-success" (object ["enabled" .= True, "allowedOrigins" .= [Text.decodeUtf8 allowed], "successUrl" .= ("https://www.example.com/thanks" :: Text)])
  successToken <- pageToken app path
  redirected <- formPost app (path <> "?next=https://evil.example") [("Origin", self)] (answers successToken [(questionIdText q1, "yes"), (questionIdText qn, "9")])
  expectStatus 303 redirected
  unless (header "Location" redirected == Just "https://www.example.com/thanks") (fail ("The redirect is not the owner's page: " <> show redirected.simpleHeaders))
  -- A success URL that spells its origin another way, accepted when it was
  -- set, is read the same way when it is used.
  setAccess owner instrument "public-access-served-success-port" (object ["enabled" .= True, "allowedOrigins" .= [Text.decodeUtf8 allowed], "successUrl" .= ("https://WWW.example.com:443/thanks" :: Text)])
  spelledToken <- pageToken app path
  spelled <- formPost app path [("Origin", self)] (answers spelledToken [(questionIdText q1, "yes"), (questionIdText qn, "8")])
  expectStatus 303 spelled
  unless (header "Location" spelled == Just "https://WWW.example.com:443/thanks") (fail ("A success URL with its default port was not used: " <> show spelled.simpleHeaders))
  -- A new revision: the old page gets the new consent and no old values.
  saved <- author config caller instrument (SaveDraft (Definition [Question q1 "Did you visit before?" YesNo True Nothing Nothing] "Revised consent 2c9e."))
  unless (saved == AcceptedDraft 2) (fail ("The second draft failed: " <> show saved))
  republished <- author config caller instrument (PublishDraft 2 1)
  unless (republished == AcceptedRevision 2) (fail "Republication failed.")
  staleToken <- pure successToken
  changed <- post (answers staleToken [(questionIdText q1, "yes"), (questionIdText qn, "4")])
  expectStatus 409 changed
  newToken <- tokenIn changed
  unless
    (bodyHas "Revised consent 2c9e." changed && bodyHas "This form has changed" changed && not (bodyHas "value=\"4\"" changed) && bodyHas "name=\"mondo_revision\" value=\"2\"" changed)
    (fail ("The changed form is not as specified: " <> show changed.simpleBody))
  resent <- formPost app path [("Origin", self)] [("mondo_token", newToken), ("mondo_revision", "2"), (questionIdText q1, "no")]
  expectStatus 303 resent
  (`expectCount` "6") =<< responses
  -- A full daily cap is the rate page with the delay until midnight.
  capped <- openInstrument config owner caller "Capped served form"
  setAccess owner capped "public-access-served-cap" (object ["enabled" .= True, "allowedOrigins" .= [Text.decodeUtf8 allowed], "dailyCap" .= (1 :: Int)])
  firstToken <- pageToken app (pagePathOf capped)
  formPost app (pagePathOf capped) [("Origin", self)] [("mondo_token", firstToken), ("mondo_revision", "1"), (questionIdText q1, "yes"), (questionIdText q2, "cap@example.com")] >>= expectConfirmation
  lateToken <- pageToken app (pagePathOf capped)
  full <- formPost app (pagePathOf capped) [("Origin", self)] [("mondo_token", lateToken), ("mondo_revision", "1"), (questionIdText q1, "no"), (questionIdText q2, "late@example.com")]
  expectStatus 429 full
  expectPageHeaders False full
  unless
    (maybe False (\delay -> maybe False (> 0) (readMaybe (Char8.unpack delay) :: Maybe Int)) (header "Retry-After" full) && bodyHas "Too many submissions" full)
    (fail ("The full cap page is not as specified: " <> show full.simpleHeaders))
  -- Malformed bodies are fixed pages before any lookup.
  forM_ [path, wellFormedUnknown <> "/form"] $ \target -> do
    repeated <- formPost app target [("Origin", self)] [("mondo_revision", "1"), ("mondo_revision", "1")]
    expectStatus 400 repeated
    expectPageHeaders False repeated
    many <- formPost app target [("Origin", self)] (replicate 201 ("mondo_revision", "1"))
    expectStatus 400 many
  noRevision <- formPost app path [("Origin", self)] [("mondo_token", newToken)]
  expectStatus 400 noRevision
  notForm <- send app methodPost path (("Origin", self) : json) (Just "{}")
  expectStatus 415 notForm
  expectPageHeaders False notForm
  -- A client over its rate gets the same fixed page for any form. This
  -- limiter's clock stands still, so it has its own.
  frozen <- newLimiter defaultRates (pure 5000)
  limited <- Public.mkPublicAppWith frozen counted config public healthy healthy
  drained <- traverse (const (formPost' limited (peer 41) path [])) [1 .. 7 :: Int]
  unknown <- traverse (const (formPost' limited (peer 42) (wellFormedUnknown <> "/form") [])) [1 .. 7 :: Int]
  case (last drained, last unknown) of
    (left, right) -> do
      forM_ [left, right] (expectStatus 429)
      unless (left.simpleBody == right.simpleBody && left.simpleHeaders == right.simpleHeaders) (fail "The rate pages of a form post differ.")
  where
    formPost' application from target pairs =
      sendFrom from application methodPost target ((hContentType, "application/x-www-form-urlencoded") : [("Origin", self)]) (Just (Lazy.fromStrict (renderFormPairs pairs)))

-- Plain posts ---------------------------------------------------------------------

-- | A static page's own form, with no token: accepted only with plain posts
-- on and an allowed origin, recorded once per identical content in an hour,
-- and answered with pages that show no entered value.
verifyPlainPosts :: Text -> AppConfig -> Application -> Caller -> Application -> IO ()
verifyPlainPosts url config owner caller app = do
  instrument <- openInstrument config owner caller "Plain posts"
  setAccess owner instrument "public-access-plain-on" (object ["enabled" .= True, "allowedOrigins" .= [Text.decodeUtf8 allowed], "plainPost" .= True])
  let path = pagePathOf instrument
      responses = visitorResponses url instrument
      post headers values = formPost app path headers (("mondo_revision", "1") : values)
      content email = [(questionIdText q1, "yes"), (questionIdText q2, email)]
  post [("Origin", allowed)] (content "plain@example.com") >>= expectConfirmation
  (`expectCount` "1") =<< responses
  post [("Origin", allowed)] (content "plain@example.com") >>= expectConfirmation
  (`expectCount` "1") =<< responses
  post [("Origin", allowed)] (content "other@example.com") >>= expectConfirmation
  (`expectCount` "2") =<< responses
  -- An explicit key is the key; a short one is refused.
  post [("Origin", allowed)] (("mondo_key", "plain-explicit-key-0001") : content "keyed@example.com") >>= expectConfirmation
  post [("Origin", allowed)] (("mondo_key", "plain-explicit-key-0001") : content "keyed@example.com") >>= expectConfirmation
  (`expectCount` "3") =<< responses
  short <- post [("Origin", allowed)] (("mondo_key", "short") : content "short@example.com")
  expectStatus 400 short
  -- No origin, a null origin, another origin and the endpoint's own create
  -- nothing.
  forM_ [[], [("Origin", "null")], [("Origin", other)], [("Origin", self)]] $ \headers -> do
    refused <- post headers (content "refused@example.com")
    unless (statusCode refused.simpleStatus `elem` [400, 403]) (fail ("A plain post was not refused: " <> show refused.simpleStatus))
  -- Invalid answers: the failing questions by prompt, and no value.
  invalid <- post [("Origin", allowed)] [(questionIdText q2, "not-an-address<b>")]
  expectStatus 422 invalid
  unless
    ( bodyHas "Did you visit before?" invalid
        && bodyHas "This question needs an answer." invalid
        && bodyHas "Your email" invalid
        && bodyHas "This answer is not in the expected format." invalid
        && not (bodyHas "not-an-address" invalid)
    )
    (fail ("The plain error page is not as specified: " <> show invalid.simpleBody))
  unknownField <- post [("Origin", allowed)] (("redirect", "https://evil.example") : content "unknown@example.com")
  expectStatus 422 unknownField
  unless (not (bodyHas "redirect" unknownField) && bodyHas "The form sent a field it does not have." unknownField) (fail "A plain post reflected a field name.")
  -- The revision is required, and a stale one is refused.
  missing <- formPost app path [("Origin", allowed)] (content "norevision@example.com")
  expectStatus 400 missing
  saved <- author config caller instrument (SaveDraft (Definition [Question q1 "Did you visit before?" YesNo True Nothing Nothing, Question q2 "Your email" (FormattedText Email) True Nothing Nothing] "Revised plain consent."))
  unless (saved == AcceptedDraft 2) (fail "The plain draft failed.")
  republished <- author config caller instrument (PublishDraft 2 1)
  unless (republished == AcceptedRevision 2) (fail "Plain republication failed.")
  stale <- post [("Origin", allowed)] (content "stale@example.com")
  expectStatus 409 stale
  unless (bodyHas "This form is out of date." stale) (fail "The stale page does not say so.")
  (`expectCount` "3") =<< responses
  receipts <- psqlScalar url ("SELECT count(*) FROM mondo.command_receipts receipt JOIN mondo.response_state state ON state.response_id = receipt.resource_id WHERE receipt.actor_kind = 'visitor' AND state.instrument_id = '" <> Text.unpack (instrumentIdText instrument) <> "'")
  unless (receipts == "3") (fail ("Refused plain posts left receipts: " <> receipts))
  -- With plain posts off, the same post needs a token.
  setAccess owner instrument "public-access-plain-off" (object ["enabled" .= True, "allowedOrigins" .= [Text.decodeUtf8 allowed]])
  off <- formPost app path [("Origin", allowed)] (("mondo_revision", "2") : content "off@example.com")
  expectStatus 400 off
  unless (bodyHas "This form can only be sent from its own page." off) (fail "The plain-off page does not say so.")
  (`expectCount` "3") =<< responses

self :: ByteString
self = "https://forms.example.org"

selfOrigin :: Origin
selfOrigin = maybe (error "Invalid test origin.") id (parseOrigin (Text.decodeUtf8 self))

pagePathOf :: InstrumentId -> ByteString
pagePathOf instrument = "/f/" <> Text.encodeUtf8 (instrumentIdText instrument) <> "/form"

formPost :: Application -> ByteString -> [(HeaderName, ByteString)] -> [(Text, Text)] -> IO SResponse
formPost app path headers pairs =
  send app methodPost path ((hContentType, "application/x-www-form-urlencoded") : headers) (Just (Lazy.fromStrict (renderFormPairs pairs)))

-- | Read the served form and return its token.
pageToken :: Application -> ByteString -> IO Text
pageToken app path = send app methodGet path [] Nothing >>= tokenIn

tokenIn :: SResponse -> IO Text
tokenIn response =
  case Bytes.breakSubstring prefix (Lazy.toStrict response.simpleBody) of
    (_, rest)
      | not (Bytes.null rest) -> pure (Text.decodeUtf8 (Bytes.takeWhile (/= 34) (Bytes.drop (Bytes.length prefix) rest)))
    _ -> fail ("The page carries no token: " <> show response.simpleBody)
  where
    prefix = "name=\"mondo_token\" value=\""

visitorResponses :: Text -> InstrumentId -> IO String
visitorResponses url instrument = psqlScalar url ("SELECT count(*) FROM mondo.response_state WHERE visitor AND instrument_id = '" <> Text.unpack (instrumentIdText instrument) <> "'")

expectCount :: String -> String -> IO ()
expectCount actual expected = unless (actual == expected) (fail ("Expected " <> expected <> " visitor responses, found " <> actual))

-- | The confirmation, which holds no form and may be framed where the form
-- was.
expectConfirmation :: SResponse -> IO ()
expectConfirmation response = do
  expectStatus 200 response
  unless
    ( header "Content-Type" response == Just "text/html;charset=utf-8"
        && header "Referrer-Policy" response == Just "no-referrer"
        && maybe False ("; frame-ancestors https://www.example.com" `Bytes.isSuffixOf`) (header "Content-Security-Policy" response)
        && isNothing (header "Set-Cookie" response)
        && bodyHas "Your answers were received." response
    )
    (fail ("Not the confirmation: " <> show response.simpleHeaders <> " " <> show response.simpleBody))

countBody :: ByteString -> SResponse -> Int
countBody needle response = go (Lazy.toStrict response.simpleBody)
  where
    go haystack = case Bytes.breakSubstring needle haystack of
      (_, rest)
        | Bytes.null rest -> 0
        | otherwise -> 1 + go (Bytes.drop (Bytes.length needle) rest)

bodyHas :: ByteString -> SResponse -> Bool
bodyHas needle response = needle `Bytes.isInfixOf` Lazy.toStrict response.simpleBody

-- | An HTML response's headers: the public ones, the page's policy, and for
-- a fixed page no form or script.
expectPageHeaders :: Bool -> SResponse -> IO ()
expectPageHeaders holdsForm response =
  unless
    ( header "Content-Type" response == Just "text/html;charset=utf-8"
        && header "Cache-Control" response == Just "no-store"
        && header "X-Content-Type-Options" response == Just "nosniff"
        && header "Referrer-Policy" response == Just (if holdsForm then "same-origin" else "no-referrer")
        && isNothing (header "Set-Cookie" response)
        && isNothing (header "Access-Control-Allow-Origin" response)
        && (holdsForm || header "Content-Security-Policy" response == Just ("default-src 'none'; base-uri 'none'; style-src " <> styleHash <> "; form-action 'none'; frame-ancestors *"))
    )
    (fail ("An HTML response lacks its headers: " <> show response.simpleHeaders))
  where
    styleHash = maybe "" (fst . Bytes.breakSubstring "; " . snd . Bytes.breakSubstring "'sha256-") (header "Content-Security-Policy" response)

-- Rate limits -----------------------------------------------------------------

defaultRates :: RateSettings
defaultRates = RateSettings {clientSubmissionsPerMinute = 6, clientReadsPerMinute = 60, globalSubmissionsPerSecond = 20, trackedClients = 100000}

-- | The seventh immediate submission is refused the same way for a form that
-- exists and one that does not, and a refill admits one more.
verifyRateLimits :: IORef Double -> Application -> ByteString -> IO ()
verifyRateLimits clock limited path = do
  let unknown = wellFormedUnknown
      post from target = sendFrom from limited methodPost target (("Idempotency-Key", "public-rate-0001") : json) (Just (encode (submissionBody 1 [])))
  missing <- traverse (const (post (peer 1) unknown)) [1 .. 7 :: Int]
  present <- traverse (const (post (peer 2) path)) [1 .. 7 :: Int]
  forM_ (take 6 missing) (expectProblem 404 "form_not_found")
  forM_ (take 6 present) (expectProblem 400 "form_token_required")
  case (drop 6 missing, drop 6 present) of
    ([one], [existing]) -> do
      expectProblem 429 "rate_limited" one
      unless (header "Retry-After" one == Just "10") (fail ("The refusal did not say when to retry: " <> show one.simpleHeaders))
      unless
        (one.simpleStatus == existing.simpleStatus && one.simpleHeaders == existing.simpleHeaders && one.simpleBody == existing.simpleBody)
        (fail "A rate refusal differed between a form that exists and one that does not.")
    _ -> fail "Unexpected rate responses."
  -- Reads have their own bucket.
  readAfter <- sendFrom (peer 1) limited methodGet path [] Nothing
  expectStatus 200 readAfter
  -- Ten seconds refill one submission.
  modifyIORef' clock (+ 10)
  refilled <- post (peer 1) unknown
  expectProblem 404 "form_not_found" refilled
  again <- post (peer 1) unknown
  expectProblem 429 "rate_limited" again
  -- Probes are never limited.
  probes <- traverse (const (sendFrom (peer 1) limited methodGet "/health/ready" [] Nothing)) [1 .. 100 :: Int]
  forM_ probes (expectStatus 200)

verifyLimiterUnits :: IO ()
verifyLimiterUnits = do
  -- A refusal never reaches the application.
  calls <- newIORef (0 :: Int)
  stubLimiter <- newLimiter defaultRates (pure 0)
  let stub _ reply = modifyIORef' calls (+ 1) >> reply (responseLBS status200 [] "")
      guarded = rateLimit noTrustedProxies stubLimiter stub
  answers <- traverse (const (sendFrom (peer 3) guarded methodPost "/f/anything" [] Nothing)) [1 .. 7 :: Int]
  count <- readIORef calls
  unless (count == 6 && map (statusCode . (.simpleStatus)) answers == replicate 6 200 <> [429]) (fail ("The limiter let a refused request through: " <> show count))
  -- The client key follows the trusted-proxy rule.
  proxies <- either (fail . Text.unpack) pure (parseTrustedProxies "127.0.0.1/32, 10.0.0.0/8")
  let proxy = SockAddrInet 0 (tupleToHostAddress (127, 0, 0, 1))
      direct = SockAddrInet 0 (tupleToHostAddress (192, 0, 2, 50))
      forwarded value = [("X-Forwarded-For", value)]
      v4 :: Int -> Int -> Int -> Int -> ClientKey
      v4 a b c d = ClientV4 (fromIntegral (a * 16777216 + b * 65536 + c * 256 + d))
  unless (clientKey noTrustedProxies direct (forwarded "198.51.100.7") == v4 192 0 2 50) (fail "An untrusted peer chose its key through X-Forwarded-For.")
  unless (clientKey proxies proxy (forwarded "198.51.100.7, 10.1.2.3") == v4 198 51 100 7) (fail "The rightmost untrusted hop was not the client.")
  unless (clientKey proxies proxy (forwarded "10.1.2.3") == v4 127 0 0 1) (fail "A header naming only proxies did not fall back to the peer.")
  -- The hop the trusted proxy wrote is the client, whatever the client wrote
  -- to its left, and a hop the proxy could not name is never the proxy.
  unless (clientKey proxies proxy (forwarded "unknown, 192.0.2.5") == v4 192 0 2 5) (fail "An unparsable hop on the left changed the client.")
  unless (clientKey proxies proxy (forwarded "not-an-address") == ClientUnknown) (fail "An unparsable client hop was keyed as the proxy.")
  unless (clientKey proxies proxy (forwarded "192.0.2.5, unknown, 10.1.2.3") == ClientUnknown) (fail "An unparsable hop right of the client was passed over.")
  unless (clientKey proxies proxy [] == v4 127 0 0 1) (fail "A missing header did not fall back to the peer.")
  unless (clientKey proxies proxy (forwarded "[2001:db8::1]:443, 198.51.100.9:8080") == v4 198 51 100 9) (fail "A hop with a port was not read.")
  unless (clientKey proxies proxy [("Forwarded", "for=198.51.100.7"), ("X-Real-IP", "198.51.100.7")] == v4 127 0 0 1) (fail "Forwarded or X-Real-IP was believed.")
  let six a = SockAddrInet6 0 0 (tupleToHostAddress6 (0x2001, 0xdb8, 1, 2, a, 0, 0, 1)) 0
      mapped = SockAddrInet6 0 0 (tupleToHostAddress6 (0, 0, 0, 0, 0, 0xffff, 0xc000, 0x0232)) 0
  unless (clientKey noTrustedProxies (six 1) [] == clientKey noTrustedProxies (six 0xffff) []) (fail "Two addresses in one /64 had different keys.")
  unless (clientKey noTrustedProxies mapped [] == v4 192 0 2 50) (fail "An IPv4-mapped address was not keyed as IPv4.")
  -- The map stays bounded, and new clients share an overflow bucket.
  bounded <- newLimiter defaultRates (pure 0)
  forM_ [1 .. 200000 :: Int] $ \index -> takeRequest bounded (ClientV4 (fromIntegral index)) ReadRequest
  tracked <- trackedBuckets bounded
  unless (tracked <= 100000) (fail ("The limiter tracked " <> show tracked <> " clients."))
  newcomers <- traverse (\index -> takeRequest bounded (ClientV4 (fromIntegral (300000 + index))) SubmitRequest) [1 .. 7 :: Int]
  unless (length [() | Right () <- newcomers] == 6) (fail ("New clients did not share one overflow bucket: " <> show newcomers))
  -- The /64s of one /48 share their network's allowance of four clients,
  -- and another /48 keeps its own.
  networks <- newLimiter defaultRates (pure 0)
  let slash64 site index = ClientV6 (0x20010db800000000 + site * 0x10000 + index)
  site <- traverse (\index -> takeRequest networks (slash64 1 index) ReadRequest) [0 .. 255]
  unless (length [() | Right () <- site] == 240) (fail ("One /48 took more than four clients' reads: " <> show (length [() | Right () <- site])))
  neighbour <- takeRequest networks (slash64 2 0) ReadRequest
  unless (neighbour == Right ()) (fail "Another /48 was refused with the first.")
  -- The process-wide submission limit applies across clients.
  everyone <- newLimiter defaultRates (pure 0)
  outcomes <- traverse (\index -> takeRequest everyone (ClientV4 (fromIntegral index)) SubmitRequest) [1 .. 21 :: Int]
  unless (outcomes == replicate 20 (Right ()) <> [Left 1]) (fail ("The global limit did not hold: " <> show outcomes))

verifySharingLimiter :: IO ()
verifySharingLimiter = do
  clockA <- newIORef 0
  clockB <- newIORef 0
  utc <- newIORef (posixSecondsToUTCTime 0)
  let sharing clock rates = newSharingLimiter rates (readIORef clock) (readIORef utc) tokenKey
      client = ClientV4 0xc0000201
      otherClient = ClientV4 0xc0000202
      slash64 index = ClientV6 (0x20010db800000000 + index)
  a <- sharing clockA defaultRates
  b <- sharing clockB defaultRates
  expectAdmissions "A's client submissions" 6 (replicateM 7 (takeRequest a client SubmitRequest))
  (oldest, first) <- requireUsage a 1
  unless (oldest == 0 && first.process == 6 && Map.size first.buckets == 1) (fail "A's publication included a refusal.")
  applyUsage b 2 first
  verifyAdmission "Peer submission debit" (Left 10) (takeRequest b client SubmitRequest)
  empty <- drainUsage b 100
  unless (isNothing empty) (fail "B republished imported or refused usage.")
  writeIORef clockB 10
  verifyAdmission "Peer refill" (Right ()) (takeRequest b client SubmitRequest)
  expectAdmissions "A's client reads" 60 (replicateM 61 (takeRequest a client ReadRequest))
  (_, readsBatch) <- requireUsage a 100
  applyUsage b 2 readsBatch
  verifyAdmission "Peer read debit" (Left 1) (takeRequest b client ReadRequest)
  verifyAdmission "Unrelated read" (Right ()) (takeRequest b otherClient ReadRequest)

  networkA <- sharing clockA defaultRates
  networkB <- sharing clockB defaultRates
  expectAdmissions "A's network" 240 (traverse (\index -> takeRequest networkA (slash64 index) ReadRequest) [1 .. 241])
  (_, networkBatch) <- requireUsage networkA 1000
  applyUsage networkB 2 networkBatch
  verifyAdmission "Shared /48" (Left 1) (takeRequest networkB (slash64 250) ReadRequest)
  verifyAdmission "Different /48" (Right ()) (takeRequest networkB (slash64 0x10000) ReadRequest)

  globalA <- sharing clockA defaultRates
  globalB <- sharing clockB defaultRates
  expectAdmissions "A's global budget" 20 (traverse (\i -> takeRequest globalA (ClientV4 i) SubmitRequest) [1 .. 20])
  (_, globalBatch) <- requireUsage globalA 0
  unless (globalBatch == Usage Map.empty 20) (fail "A global-only drain lost usage.")
  applyUsage globalB 2 globalBatch
  verifyAdmission "Shared global budget" (Left 1) (takeRequest globalB otherClient SubmitRequest)
  (_, partial) <- requireUsage globalA 1
  (_, rest) <- requireUsage globalA 100
  unless (partial.process == 0 && rest.process == 0 && Map.size partial.buckets == 1 && Map.size rest.buckets == 19) $
    fail "A limited drain lost entries or repeated the global count."

  bounded <- sharing clockA defaultRates {trackedClients = 1}
  verifyAdmission "IPv6 with one available slot" (Right ()) (takeRequest bounded (slash64 1) ReadRequest)
  tracked <- trackedBuckets bounded
  unless (tracked == 1) (fail "IPv6 inserted two buckets into one slot.")
  verifyAdmission "Use both overflow scopes" (Right ()) (takeRequest bounded (slash64 2) SubmitRequest)
  (_, overflowBatch) <- requireUsage bounded 100
  let overflowKeys =
        [ (scope, Bytes.length digest, kind)
        | (BucketKey scope digest, kind) <- Map.keys overflowBatch.buckets
        ]
      overflowReads = Usage (Map.fromList [((BucketKey ClientOverflow "", ReadRequest), 60), ((BucketKey NetworkOverflow "", ReadRequest), 240)]) 0
  unless (overflowKeys == [(ClientScope, 16, ReadRequest), (ClientOverflow, 0, SubmitRequest), (NetworkOverflow, 0, ReadRequest), (NetworkOverflow, 0, SubmitRequest)]) $
    fail "The tracked or overflow scopes were encoded incorrectly."
  applyUsage bounded 2 overflowReads
  verifyAdmission "Explicit client overflow" (Left 1) (takeRequest bounded otherClient ReadRequest)
  verifyAdmission "Explicit network overflow" (Left 1) (takeRequest bounded (slash64 1) ReadRequest)

  expiry <- sharing clockA defaultRates {trackedClients = 1, clientReadsPerMinute = 120}
  verifyAdmission "First pending read" (Right ()) (takeRequest expiry client ReadRequest)
  writeIORef clockA 59
  verifyAdmission "A newer read joins its original count" (Right ()) (takeRequest expiry client ReadRequest)
  writeIORef clockA 91
  verifyAdmission "Sweep frees the bucket independently of pending usage" (Right ()) (takeRequest expiry otherClient ReadRequest)
  expired <- drainUsage expiry 100
  unless (isNothing expired) (fail "Expired or excess named entries were drained.")
  verifyAdmission "Renewed pending read" (Right ()) (takeRequest expiry otherClient ReadRequest)
  (freshStamp, freshBatch) <- requireUsage expiry 100
  unless (freshStamp == 91 && Map.elems freshBatch.buckets == [1]) (fail "A reused pending key kept expired counts.")

  debt <- sharing clockB defaultRates
  let huge = first {buckets = Map.map (const maxBound) first.buckets}
  applyUsage debt 2 huge
  verifyAdmission "Per-publication clamp" (Left 20) (takeRequest debt client SubmitRequest)
  forM_ [1 .. 12 :: Int] (const (applyUsage debt 2 huge))
  verifyAdmission "Debt floor" (Left 490) (takeRequest debt client SubmitRequest)
  writeIORef clockB 500
  verifyAdmission "Debt recovery" (Right ()) (takeRequest debt client SubmitRequest)

  writeIORef clockA 0
  writeIORef utc (posixSecondsToUTCTime 3599)
  local <- newLimiter defaultRates (readIORef clockA)
  rotating <- sharing clockA defaultRates
  forM_ [local, rotating] $ \limiter ->
    expectAdmissions "Exhaust a client before the hour" 6 (replicateM 6 (takeRequest limiter client SubmitRequest))
  (_, beforeHour) <- requireUsage rotating 100
  writeIORef utc (posixSecondsToUTCTime 3600)
  writeIORef clockA 1
  verifyAdmission "Local allowance survives the hour" (Left 9) (takeRequest local client SubmitRequest)
  verifyAdmission "Sharing rotates the client identity" (Right ()) (takeRequest rotating client SubmitRequest)
  (_, afterHour) <- requireUsage rotating 100
  unless (Map.keys beforeHour.buckets /= Map.keys afterHour.buckets) (fail "The hourly digests matched.")

verifyAdmission :: String -> Either Int () -> IO (Either Int ()) -> IO ()
verifyAdmission label expected action = do
  actual <- action
  unless (actual == expected) (fail (label <> " yielded " <> show actual <> ", expected " <> show expected))

expectAdmissions :: String -> Int -> IO [Either Int ()] -> IO ()
expectAdmissions label expected action = do
  actual <- length . filter (== Right ()) <$> action
  unless (actual == expected) (fail (label <> " admitted " <> show actual <> ", expected " <> show expected))

requireUsage :: Limiter -> Int -> IO (Double, Usage)
requireUsage limiter limit = drainUsage limiter limit >>= maybe (fail "No fresh usage was drained.") pure

verifyExchangeSettings :: IO ()
verifyExchangeSettings = do
  let checkSettings expected = do
        settings <- loadPublicSettings >>= maybe (fail "No settings were loaded.") pure
        unless (settings.exchange == expected) (fail "Incorrect exchange settings.")
        withRateExchange settings.exchange.backend (pure ()) (fail "Local mode started an exchanger.")
      backend = "MONDO_PUBLIC_RATE_EXCHANGE"
      seconds = "MONDO_PUBLIC_RATE_EXCHANGE_SECONDS"
      entries = "MONDO_PUBLIC_RATE_EXCHANGE_ENTRIES"
      invalid name value = do
        setEnv name value
        result <- try @ExitCode loadPublicSettings
        unsetEnv name
        case result of
          Left (ExitFailure 4) -> pure ()
          _ -> fail ("Accepted invalid exchange setting " <> name)
  mapM_ unsetEnv [backend, seconds, entries]
  checkSettings (ExchangeSettings ExchangeNone 2 20000)
  setEnv backend "none"
  checkSettings (ExchangeSettings ExchangeNone 2 20000)
  setEnv backend "postgres"
  forM_ [(1, 100), (30, 100000)] $ \(period, limit) -> do
    setEnv seconds (show period)
    setEnv entries (show limit)
    settings <- loadPublicSettings >>= maybe (fail "No settings were loaded.") pure
    unless (settings.exchange == ExchangeSettings ExchangePostgres period limit) (fail "Exchange setting endpoint changed.")
  mapM_ unsetEnv [backend, seconds, entries]
  forM_ [(seconds, "0"), (seconds, "31"), (entries, "99"), (entries, "100001"), (backend, "redis")] (uncurry invalid)

memoryRound :: ExchangeHub -> ReplicaId -> Exchanger -> (IO Bool -> IO a) -> IO a
memoryRound hub replica exchanger action =
  runEff $ runRateExchangeMemory hub replica $ withEffToIO SeqUnlift $ \run ->
    action (run (exchangeOnce exchanger))

verifyExchangeApps :: AppConfig -> PublicSettings -> Counters -> IO ()
verifyExchangeApps config public counters = do
  let clock = pure 0
      healthy = boolCheck "all" (pure True)
      settings = ExchangeSettings ExchangePostgres 2 20000
      new = newSharingLimiter defaultRates clock (pure (posixSecondsToUTCTime 0)) tokenKey
      app limiter = mkPublicAppWith limiter counters config public healthy healthy
      post index target = sendFrom (peer index) target methodPost wellFormedUnknown json (Just (encode (submissionBody 1 [])))
  a <- new
  b <- new
  appA <- app a
  appB <- app b
  hub <- newExchangeHub clock
  xA <- newExchanger a settings clock (const (pure ()))
  xB <- newExchanger b settings clock (const (pure ()))
  withRateExchange settings.backend (fail "The sharing selection started local mode.") $
    memoryRound hub (ReplicaId "a") xA $ \roundA ->
      memoryRound hub (ReplicaId "b") xB $ \roundB -> do
        replicateM 6 (post 1 appA >>= expectProblem 404 "form_not_found") >> pure ()
        post 1 appB >>= expectProblem 404 "form_not_found"
        assertRounds True [roundA, roundB]
        post 1 appB >>= expectProblem 429 "rate_limited"
        post 2 appB >>= expectProblem 404 "form_not_found"
  localA <- newLimiter defaultRates clock
  localB <- newLimiter defaultRates clock
  appLocalA <- app localA
  appLocalB <- app localB
  _ <- replicateM 6 (post 1 appLocalA >>= expectProblem 404 "form_not_found")
  localExchanger <- newExchanger localA settings clock (const (pure ()))
  True <- runEff (runRateExchangeLocal (exchangeOnce localExchanger))
  post 1 appLocalB >>= expectProblem 404 "form_not_found"

assertRounds :: Bool -> [IO Bool] -> IO ()
assertRounds expected rounds = forM_ rounds $ \roundAction -> do
  result <- roundAction
  unless (result == expected) (fail "Unexpected rate exchange outcome.")

verifyExchangeRecovery :: IO ()
verifyExchangeRecovery = do
  forM_ [FailedWrite, LostReply] $ \failure -> recovery failure False
  recovery FailedWrite True
  where
    recovery failure expire = do
      clock <- newIORef 0
      let settings = ExchangeSettings ExchangePostgres 2 20000
          new = newSharingLimiter defaultRates (readIORef clock) (pure (posixSecondsToUTCTime 0)) tokenKey
          submit limiter client = takeRequest limiter (ClientV4 client) SubmitRequest
      a <- new
      b <- new
      hub <- newExchangeHub (readIORef clock)
      metrics <- newIORef []
      xA <- newExchanger a settings (readIORef clock) (\ok -> modifyIORef' metrics (ok :))
      xB <- newExchanger b settings (readIORef clock) (const (pure ()))
      memoryRound hub (ReplicaId "a") xA $ \roundA ->
        memoryRound hub (ReplicaId "b") xB $ \roundB -> do
          expectAdmissions "A spent the first batch" 6 (replicateM 6 (submit a 1))
          failNextRound hub failure
          assertRounds False [roundA]
          verifyAdmission "Local enforcement after exchange failure" (Left 10) (submit a 1)
          case failure of
            LostReply -> assertRounds True [roundB]
            FailedWrite -> pure ()
          when expire (writeIORef clock 60)
          expectAdmissions "A spent the next batch" 2 (replicateM 2 (submit a 2))
          assertRounds True [roundA, roundB]
          unless expire (verifyAdmission "Retry applied once" (Left 10) (submit b 1))
          when expire (verifyAdmission "Expired retry was discarded" (Right ()) (submit b 1))
          unless expire (expectAdmissions "New spends waited behind retry" 6 (replicateM 6 (submit b 2)))
          assertRounds True [roundA, roundB, roundB]
          if expire
            then do
              expectAdmissions "Fresh client after retry expiry" 4 (replicateM 4 (submit b 2))
              verifyAdmission "New work was delivered" (Left 10) (submit b 2)
            else do
              verifyAdmission "Old batch was not replayed" (Left 10) (submit b 1)
              verifyAdmission "New batch was separately charged" (Left 30) (submit b 2)
          outcomes <- reverse <$> readIORef metrics
          unless (outcomes == [False, True, True]) (fail "Exchange metric did not count every attempt.")

verifyFleetRates :: IO ()
verifyFleetRates = do
  clientLocal <- simulate Nothing False
  globalLocal <- simulate Nothing True
  clientShared <- simulate (Just 2) False
  globalShared <- simulate (Just 2) True
  globalSlow <- simulate (Just 30) True
  putStrLn ("Ten-minute rate admissions (client/global local, client/global shared, global at 30s): " <> show [clientLocal, globalLocal, clientShared, globalShared, globalSlow])
  unless (clientLocal == 195 && globalLocal == 36000 && clientShared >= 60 && clientShared <= 78 && globalShared >= 12000 && globalShared <= 12100) $
    fail "Fleet rates fell outside the controlled schedule's acceptance bounds."
  where
    simulate period global = do
      clock <- newIORef 0
      admitted <- newIORef (0 :: Int)
      hub <- newExchangeHub (readIORef clock)
      let new = case period of
            Nothing -> newLimiter defaultRates (readIORef clock)
            Just _ -> newSharingLimiter defaultRates (readIORef clock) (pure (posixSecondsToUTCTime 0)) tokenKey
          settings = ExchangeSettings ExchangePostgres (maybe 2 id period) 20000
          withReplica replica action = do
            limiter <- new
            exchanger <- newExchanger limiter settings (readIORef clock) (const (pure ()))
            memoryRound hub replica exchanger (action limiter)
          requests = if global then 20 else 6
      withReplica (ReplicaId "a") $ \a roundA ->
        withReplica (ReplicaId "b") $ \b roundB ->
          withReplica (ReplicaId "c") $ \c roundC ->
            forM_ [0 .. 599 :: Int] $ \second -> do
              writeIORef clock (fromIntegral second)
              forM_ (zip [0 ..] [(a, roundA), (b, roundB), (c, roundC)]) $ \(replica, (limiter, roundAction)) -> do
                when (second > 0 && maybe False (\n -> second `mod` n == 0) period) (assertRounds True [roundAction])
                forM_ [1 .. requests] $ \request -> do
                  let client = if global then ClientV4 (fromIntegral ((second * 3 + replica) * requests + request)) else ClientV4 1
                  decision <- takeRequest limiter client SubmitRequest
                  when (decision == Right ()) (modifyIORef' admitted (+ 1))
      readIORef admitted

withPostgresRound :: AppConfig -> ReplicaId -> Exchanger -> (IO Bool -> IO a) -> IO a
withPostgresRound config replica exchanger action =
  runEff $ runRateExchangePostgres config replica $ withEffToIO SeqUnlift $ \run ->
    action (run (exchangeOnce exchanger))

withPostgresExchange :: AppConfig -> ReplicaId -> ((Maybe Publication -> IO (Either ExchangeUnavailable [Usage])) -> IO a) -> IO a
withPostgresExchange config replica action =
  runEff $ runRateExchangePostgres config replica $ withEffToIO SeqUnlift $ \run ->
    action (run . exchangeUsage)

verifyPostgresExchange :: Text -> AppConfig -> IO ()
verifyPostgresExchange url config = flip finally (psqlScalar url "DELETE FROM mondo.public_rate_usage" >> pure ()) $ do
  let clock = pure 0
      settings = ExchangeSettings ExchangePostgres 2 20000
      sender = ReplicaId "sending-replica!"
      receiver = ReplicaId "receiving-peer!!"
      senderBytes = "sending-replica!"
      client = ClientV4 0xc0000201
      scalar = psqlScalar url
      submit limiter = takeRequest limiter client SubmitRequest
      checkReply expected = \case
        Right usage | usage == expected -> pure ()
        _ -> fail "Unexpected PostgreSQL rate usage reply."
  utc <- newIORef (posixSecondsToUTCTime 0)
  a <- newSharingLimiter defaultRates clock (readIORef utc) tokenKey
  b <- newSharingLimiter defaultRates clock (readIORef utc) tokenKey
  xB <- newExchanger b settings clock (const (pure ()))
  expectAdmissions "Real exchange publication" 6 (replicateM 6 (submit a))
  (_, usage) <- requireUsage a 100
  withPostgresExchange config sender $ \publish ->
    withPostgresRound config receiver xB $ \roundB -> do
      let batch = Publication "postgres-batch!!" usage
      _ <- publish (Just batch) -- Absence of a usable reply must leave the same batch ID on retry.
      original <- scalar "SELECT published_at::text FROM mondo.public_rate_usage"
      assertRounds True [roundB]
      publish (Just batch) >>= checkReply []
      assertRounds True [roundB, roundB]
      afterRetry <- scalar "SELECT published_at::text FROM mondo.public_rate_usage"
      count <- scalar "SELECT count(*) FROM mondo.public_rate_usage WHERE process_spent = 6"
      unless (count == "1" && original == afterRetry && not (null original)) (fail "Retry changed or duplicated the publication.")
      verifyAdmission "PostgreSQL peer debit applied once" (Left 10) (submit b)
      stored <- scalar "SELECT encode(digests[1], 'hex') FROM mondo.public_rate_usage"
      unless (stored == "54ce07ca67972f416171984c37480f89") (fail "The fixed-hour digest encoding changed.")
      writeIORef utc (posixSecondsToUTCTime 3600)
      verifyAdmission "A tracked client in its next hour" (Right ()) (submit a)
      (_, nextUsage) <- requireUsage a 100
      publish (Just (Publication "next-hour-batch!" nextUsage)) >>= checkReply []
      rotated <- scalar "SELECT encode(digests[1], 'hex') FROM mondo.public_rate_usage WHERE process_spent = 1"
      unless (rotated == "ee936c27512634b38d1c2c183655e0c3") (fail "The next-hour digest encoding changed.")
  _ <- scalar "DELETE FROM mondo.public_rate_usage"
  -- Expired rows cannot be collected. Only the older one is eligible for deletion.
  _ <-
    scalar $
      "INSERT INTO mondo.public_rate_usage (batch_id, replica, published_at, process_spent, scopes, classes, digests, spent)"
        <> " SELECT decode(lpad(to_hex(age),32,'0'),'hex'), decode(repeat('ff',16),'hex'),"
        <> " statement_timestamp() - make_interval(secs=>age), 7, '{}', '{}', '{}', '{}' FROM (VALUES (90),(130)) AS ages(age)"
  withPostgresExchange config receiver $ \poll -> poll Nothing >>= checkReply []
  ages <- scalar "SELECT encode(batch_id, 'hex') FROM mondo.public_rate_usage"
  unless (ages == "0000000000000000000000000000005a") (fail "The exchange pruned the wrong age of publication.")

  let globalOnly = Usage Map.empty 3
      overflow = Usage (Map.singleton (BucketKey NetworkOverflow "", ReadRequest) 2) 0
      publishRow batch = do
        sent <- tryTradeRateUsage config senderBytes (Just (RateUsageRow batch 3 [])) []
        unless (sent == Just []) (fail "A valid global-only row was not published.")
  forM_ [1 .. 16] (\index -> publishRow (Bytes.replicate 16 index))
  withPostgresExchange config sender $ \publish ->
    publish (Just (Publication "overflow-batch!!" overflow)) >>= checkReply []
  withPostgresExchange config receiver $ \poll -> do
    poll Nothing >>= checkReply (replicate 16 globalOnly)
    poll Nothing >>= checkReply [overflow]
    poll Nothing >>= checkReply []
  let fullSeen = [Char8.pack (show index) | index <- [1 .. 2048 :: Int]]
  bounded <- tryTradeRateUsage config "receiving-peer!!" (Just (RateUsageRow "seen-set-full!!!" 2 [])) fullSeen
  keptPublishing <- scalar "SELECT count(*) FROM mondo.public_rate_usage WHERE process_spent = 2"
  unless (bounded == Just [] && keptPublishing == "1") (fail "A full seen set did not preserve publication or stop collection.")

-- | An identifier that parses and names no instrument, so a request for it
-- reaches the store.
wellFormedUnknown :: ByteString
wellFormedUnknown = "/f/instrument_01h455vb4pex5vsknk084sn0zz"

peer :: Int -> SockAddr
peer index = SockAddrInet 0 (tupleToHostAddress (192, 0, 2, fromIntegral index))

-- Fixtures -------------------------------------------------------------------

q1, q2, q3 :: QuestionId
q1 = question "question_01h455vb4pex5vsknk084sn051"
q2 = question "question_01h455vb4pex5vsknk084sn052"
q3 = question "question_01h455vb4pex5vsknk084sn053"

question :: Text -> QuestionId
question = either (error . Text.unpack) id . parseQuestionId

createInstrument :: AppConfig -> Caller -> Text -> IO InstrumentId
createInstrument config caller name =
  createInstrumentWith config caller name $
    Definition
      [ Question q1 "Did you visit before?" YesNo True Nothing Nothing,
        Question q2 "Your email" (FormattedText Email) True Nothing Nothing,
        Question q3 "Anything else?" (FreeText 200) False Nothing Nothing
      ]
      "The team reads these answers."

createInstrumentWith :: AppConfig -> Caller -> Text -> Definition -> IO InstrumentId
createInstrumentWith config caller name definition = do
  title <- maybe (fail "Invalid fixture title.") pure (parseInstrumentTitle name)
  now <- getCurrentTime
  created <- prepareCreate caller title Attributed now >>= either (fail . Text.unpack) pure
  status <- applyCreateInstrument config created (pure (Right ()))
  unless (status == Created) (fail "Creation failed.")
  let instrument = created.instrumentId
  draft <- author config caller instrument (SaveDraft definition)
  unless (draft == AcceptedDraft 1) (fail "Draft save failed.")
  published <- author config caller instrument (PublishDraft 1 0)
  unless (published == AcceptedRevision 1) (fail "Publication failed.")
  configured <- author config caller instrument (ConfigureInstrument False 1 (Just 30))
  unless (configured == AcceptedInstrument) (fail "Instrument settings failed.")
  pure instrument

openInstrument :: AppConfig -> Application -> Caller -> Text -> IO InstrumentId
openInstrument config owner caller name = createInstrument config caller name >>= opened config owner caller

openInstrumentWith :: AppConfig -> Application -> Caller -> Text -> Definition -> IO InstrumentId
openInstrumentWith config owner caller name definition = createInstrumentWith config caller name definition >>= opened config owner caller

opened :: AppConfig -> Application -> Caller -> InstrumentId -> IO InstrumentId
opened config owner caller instrument = do
  begun <- author config caller instrument (BeginInstrument (InstrumentDeadline Nothing))
  unless (begun == AcceptedInstrument) (fail "Opening failed.")
  setAccess owner instrument ("public-access-on-" <> Text.encodeUtf8 (Text.takeEnd 12 (instrumentIdText instrument))) (object ["enabled" .= True, "allowedOrigins" .= [Text.decodeUtf8 allowed]])
  pure instrument

author :: AppConfig -> Caller -> InstrumentId -> AuthoringRequest -> IO AcceptedResource
author config caller instrument command =
  runAuthoring config caller instrument command (\_ _ -> pure (Right ())) >>= either (fail . show) pure

setAccess :: Application -> InstrumentId -> ByteString -> Value -> IO ()
setAccess owner instrument key body = do
  response <- sendJson owner methodPut ("/instruments/" <> Text.encodeUtf8 (instrumentIdText instrument) <> "/public-access") (Just key) (Just body)
  unless (response.simpleStatus == status200) (fail ("Setting public access failed: " <> show response.simpleBody))

-- | Read the form and return its token.
formToken :: Application -> ByteString -> IO Text
formToken app path = do
  response <- send app methodGet path [] Nothing
  case decode response.simpleBody of
    Just (Object document) | Just (String token) <- KeyMap.lookup "token" document -> pure token
    _ -> fail ("The form read carried no token: " <> show response.simpleBody)

withToken :: Text -> Value -> Value
withToken token = \case
  Object fields -> Object (KeyMap.insert "token" (String token) fields)
  other' -> other'

tokenKey :: ByteString
tokenKey = "public-endpoint-form-token-key-of-32-bytes"

automationWith :: Int -> [ByteString] -> ByteString -> AutomationSettings
automationWith minimumSeconds previous current =
  AutomationSettings {keys = TokenKeys current previous, minimumSeconds, maximumSeconds = 7200, workBits = 8}

submissionBody :: Int -> [(QuestionId, Value)] -> Value
submissionBody revision answers =
  object
    [ "revision" .= revision,
      "answers" .= [object ["question" .= questionIdText identifier, "answer" .= answer] | (identifier, answer) <- answers]
    ]

boolean :: Bool -> Value
boolean value = object ["kind" .= ("boolean" :: Text), "value" .= value]

text :: Text -> Value
text value = object ["kind" .= ("text" :: Text), "value" .= value]

oversized :: Int -> Lazy.ByteString
oversized size = Lazy.take (fromIntegral size) ("{\"revision\":1,\"answers\":[],\"padding\":\"" <> Lazy.replicate (fromIntegral size) 120)

-- HTTP helpers ---------------------------------------------------------------

json :: [(HeaderName, ByteString)]
json = [(hContentType, "application/json")]

send :: Application -> Method -> ByteString -> [(HeaderName, ByteString)] -> Maybe Lazy.ByteString -> IO SResponse
send = sendFrom (SockAddrInet 0 (tupleToHostAddress (127, 0, 0, 1)))

sendFrom :: SockAddr -> Application -> Method -> ByteString -> [(HeaderName, ByteString)] -> Maybe Lazy.ByteString -> IO SResponse
sendFrom from app method path headers body =
  runSession
    ( srequest
        ( SRequest
            ( (setPath defaultRequest path)
                { requestMethod = method,
                  remoteHost = from,
                  requestHeaders = headers,
                  requestBodyLength = KnownLength (maybe 0 (fromIntegral . Lazy.length) body)
                }
            )
            (maybe "" id body)
        )
    )
    app

sendChunked :: Application -> ByteString -> Lazy.ByteString -> IO SResponse
sendChunked app path body =
  runSession
    ( srequest
        ( SRequest
            ((setPath defaultRequest path) {requestMethod = methodPost, requestHeaders = ("Idempotency-Key", "public-chunked-0001") : json, requestBodyLength = ChunkedBody})
            (Lazy.fromChunks (map Bytes.singleton (Lazy.unpack (Lazy.take 1 body)) <> Lazy.toChunks (Lazy.drop 1 body)))
        )
    )
    app

header :: CI ByteString -> SResponse -> Maybe ByteString
header name response = lookup name response.simpleHeaders

corsHeaders :: [CI ByteString]
corsHeaders = ["Access-Control-Allow-Origin", "Access-Control-Allow-Methods", "Access-Control-Allow-Headers", "Access-Control-Max-Age", "Access-Control-Allow-Credentials"]

expectStatus :: Int -> SResponse -> IO ()
expectStatus expected response =
  unless (statusCode response.simpleStatus == expected) (fail ("Expected " <> show expected <> ", got " <> show response.simpleStatus <> " " <> show response.simpleBody))

expectProblem :: Int -> Text -> SResponse -> IO ()
expectProblem status code response = do
  expectStatus status response
  expectSafeHeaders response
  case decode response.simpleBody of
    Just (Object problem) | KeyMap.lookup "code" problem == Just (String code) -> pure ()
    _ -> fail ("Expected the problem " <> Text.unpack code <> ", got " <> show response.simpleBody)

expectSafeHeaders :: SResponse -> IO ()
expectSafeHeaders response = do
  unless
    ( header "Cache-Control" response == Just "no-store"
        && header "X-Content-Type-Options" response == Just "nosniff"
        && header "Referrer-Policy" response == Just "no-referrer"
        && header "Vary" response == Just "Origin"
        && isNothing (header "Set-Cookie" response)
        && isNothing (header "Access-Control-Allow-Credentials" response)
        && header "Access-Control-Allow-Origin" response /= Just "*"
    )
    (fail ("A public response lacks its fixed headers: " <> show response.simpleHeaders))
