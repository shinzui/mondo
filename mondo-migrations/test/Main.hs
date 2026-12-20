module Main (main) where

import Control.Exception (bracket)
import Control.Monad (unless)
import Data.List.NonEmpty (NonEmpty (..))
import Data.List.NonEmpty qualified as NonEmpty
import Data.Set qualified as Set
import Data.Text (Text)
import Database.PostgreSQL.Migrate
import Hasql.Connection qualified as Connection
import Hasql.Connection.Settings qualified as Settings
import Hasql.Decoders qualified as Decode
import Hasql.Encoders qualified as Encode
import Hasql.Session qualified as Session
import Hasql.Statement (Statement, preparable)
import Keiro.Migrations (keiroMigrations)
import Kiroku.Store.Migrations (kirokuMigrations)
import Mondo.Migrations (embeddedMigrationEntries, resolveMondoPlan)
import Mondo.Migrations.TestSupport (withMondoMigratedDatabase)

main :: IO ()
main = do
  plan <- resolveMondoPlan
  withMondoMigratedDatabase $ \url -> do
    let settings = Settings.connectionString url
    bracket (checked (Connection.acquire settings)) Connection.release $ \connection -> do
      tables <- checked (Connection.use connection (Session.statement () applicationTables))
      assert "fresh Mondo database has its application tables" $
        tables == ["command_receipts", "fact_deliveries", "instrument_drafts", "instrument_state", "instruments", "invitation_identity", "invitation_links", "invitation_receipt_members", "invitations", "public_intake_counts", "public_rate_usage", "question_domains", "removal_audit", "removal_dependencies", "removal_notices", "removal_streams", "removal_subjects", "response_answers", "response_identity", "response_path_steps", "response_state", "responses", "revisions", "timer_targets"]
      schemas <- checked (Connection.use connection (Session.statement () frameworkSchemas))
      assert "Kiroku and Keiro own distinct schemas" (schemas == ["keiro", "kiroku"])
    reapplied <- checked (runMigrationPlan defaultRunOptions settings plan)
    assert "reapplying a migrated database applies no migrations" $
      all ((== AlreadyApplied) . outcome) (NonEmpty.toList reapplied.results)
    verify <- checked (verifyMigrationPlan defaultRunOptions settings plan)
    assert "the stored checksums match" (null verify.issues)
    changed <- alteredPlan
    changedReport <- checked (verifyMigrationPlan defaultRunOptions settings changed)
    assert "verification rejects changed SQL under an applied migration name" $
      any checksumMismatch changedReport.issues

applicationTables :: Statement () [Text]
applicationTables =
  preparable
    "SELECT table_name::text FROM information_schema.tables WHERE table_schema = 'mondo' ORDER BY table_name"
    Encode.noParams
    (Decode.rowList (Decode.column (Decode.nonNullable Decode.text)))

frameworkSchemas :: Statement () [Text]
frameworkSchemas =
  preparable
    "SELECT schema_name::text FROM information_schema.schemata WHERE schema_name IN ('kiroku', 'keiro') ORDER BY schema_name"
    Encode.noParams
    (Decode.rowList (Decode.column (Decode.nonNullable Decode.text)))

alteredPlan :: IO MigrationPlan
alteredPlan = do
  kiroku <- either (fail . show) pure kirokuMigrations
  keiro <- either (fail . show) pure keiroMigrations
  let change (name, sql) = (name, sql <> "\n-- test-only checksum mutation\n")
  changed <-
    either (fail . show) pure $
      migrationComponentFromEmbeddedSql "mondo" (Set.singleton "keiro") (fmap change embeddedMigrationEntries)
  either (fail . show) pure (migrationPlan (kiroku :| [keiro, changed]))

checksumMismatch :: VerificationIssue -> Bool
checksumMismatch MigrationChecksumMismatch {} = True
checksumMismatch _ = False

checked :: (Show error) => IO (Either error value) -> IO value
checked action = action >>= either (fail . show) pure

assert :: String -> Bool -> IO ()
assert label passed = do
  unless passed (fail label)
  putStrLn ("PASS " <> label)
