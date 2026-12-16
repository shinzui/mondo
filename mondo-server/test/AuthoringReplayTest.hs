module Main (main) where

import Control.Monad (unless)
import Data.Text qualified as Text
import Data.Time (getCurrentTime)
import Hasql.Decoders qualified as Decode
import Hasql.Encoders qualified as Encode
import Hasql.Statement (preparable)
import Hasql.Transaction qualified as Tx
import Keiro.Projection.Catalog (mkRebuildGroupId)
import Keiro.ReadModel.Rebuild
import Kiroku.Store.Transaction (runTransaction)
import Kiroku.Store.Types (GlobalPosition (..))
import Mondo.App.Config (AppConfig (..), adoptInstrumentCatalog, withAppConfig)
import Mondo.App.Settings (environmentKeys, loadSettings, settingsConfig, settingsValidators)
import Mondo.Instrument.Authoring
import Mondo.Instrument.Command (CreateDecision (..), applyCreateInstrument, prepareCreate)
import Mondo.Instrument.Definition (AnswerDomain (..), Definition (..), Question (..), parseQuestionId)
import Mondo.Instrument.Event (CreateInstrumentData (..))
import Mondo.Instrument.Identity (IdentityPolicy (..))
import Mondo.Instrument.Persistence (loadAuthority, loadRevision)
import Mondo.Instrument.Title (parseInstrumentTitle)
import Mondo.Migrations.TestSupport (resolveMondoPlan, withMondoMigratedDatabase)
import Mondo.Postgres.Runner (runStore)
import Mondo.Subject (Caller (..), SubjectKind (..), parseSubjectRef)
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
          definition = Definition [Question question "Repeat?" YesNo True Nothing] "The team reads this."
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
      adoptInstrumentCatalog plan url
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

countFacts :: Tx.Transaction Int
countFacts =
  Tx.statement () $
    preparable "SELECT count(*) FROM keiro.keiro_outbox" Encode.noParams $
      fromIntegral <$> Decode.singleRow (Decode.column (Decode.nonNullable Decode.int8))
