module Main (main) where

import Data.Aeson qualified as Aeson
import Data.ByteString.Lazy.Char8 qualified as LazyBytes
import Data.Maybe (isJust)
import Data.Text qualified as Text
import Data.Text.IO qualified as Text
import Database.PostgreSQL.Migrate (defaultRunOptions)
import Database.PostgreSQL.Migrate.CLI
import Hasql.Connection.Settings qualified as Settings
import Mondo.Migrations (resolveFrameworkPlan, resolveMondoPlan)
import Options.Applicative (execParser, fullDesc, helper, info, progDesc, (<**>))
import System.Environment (lookupEnv)
import System.Exit (die, exitFailure)

main :: IO ()
main = do
  -- Parse before reading Mondo's own SQL: `new` only edits files and the parser
  -- ignores its plan, so an unfinished migration must not break either of them
  -- or `--help`.
  frameworkPlan <- resolveFrameworkPlan
  command <- execParser (info (migrationCommandParser frameworkPlan <**> helper) (fullDesc <> progDesc "Manage Mondo database migrations"))
  plan <- case command of
    New {} -> pure frameworkPlan
    _ -> resolveMondoPlan
  settings <- case commandConnection command of
    Just options | not (isJust options.databaseSettings) -> do
      configured <- maybe "" Text.pack <$> lookupEnv "DATABASE_URL"
      if Text.null (Text.strip configured)
        then die "Set DATABASE_URL or pass --database-url for this command."
        else pure (Settings.connectionString configured)
    _ -> pure (Settings.connectionString "")
  let environment = cliEnvironment settings plan defaultRunOptions
  outcome <- runMigrationCommand environment command
  case formatForCommand command of
    TextOutput -> Text.putStrLn (renderMigrationCommandText outcome)
    JsonOutput -> LazyBytes.putStrLn (Aeson.encode (renderMigrationCommandJson outcome))
  case exitClass outcome of
    ExitSucceeded -> pure ()
    _ -> exitFailure

formatForCommand :: MigrationCommand -> OutputFormat
formatForCommand command = case command of
  Plan PlanOptions {output = OutputOptions format} -> format
  List ListOptions {output = OutputOptions format} -> format
  Check CheckOptions {output = OutputOptions format} -> format
  Status StatusOptions {output = OutputOptions format} -> format
  Verify VerifyOptions {output = OutputOptions format} -> format
  Up UpOptions {output = OutputOptions format} -> format
  Repair RepairOptions {output = OutputOptions format} -> format
  New NewOptions {output = OutputOptions format} -> format

commandConnection :: MigrationCommand -> Maybe ConnectionOptions
commandConnection command = case command of
  Status StatusOptions {connection} -> Just connection
  Verify VerifyOptions {connection} -> Just connection
  Up UpOptions {connection} -> Just connection
  Repair RepairOptions {connection} -> Just connection
  _ -> Nothing
