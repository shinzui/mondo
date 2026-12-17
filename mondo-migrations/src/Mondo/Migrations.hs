{-# LANGUAGE TemplateHaskell #-}
{-# OPTIONS_GHC -fplugin=Database.PostgreSQL.Migrate.Embed.RecompilePlugin #-}

module Mondo.Migrations
  ( mondoMigrations,
    mondoPlan,
    resolveMondoPlan,
    frameworkPlan,
    resolveFrameworkPlan,
    embeddedMigrationEntries,
  )
where

import Data.ByteString (ByteString)
import Data.List (intercalate)
import Data.List.NonEmpty (NonEmpty (..))
import Data.List.NonEmpty qualified as NonEmpty
import Data.Set qualified as Set
import Data.Text qualified as Text
import Database.PostgreSQL.Migrate
  ( DefinitionError (..),
    MigrationComponent,
    MigrationPlan,
    PlanError,
    SqlError (..),
    migrationComponentFromEmbeddedSql,
    migrationPlan,
    sqlMigration,
  )
import Database.PostgreSQL.Migrate.Embed (embedMigrationManifest)
import Keiro.Migrations (keiroMigrations)
import Kiroku.Store.Migrations (kirokuMigrations)

embeddedMigrationEntries :: NonEmpty (FilePath, ByteString)
embeddedMigrationEntries = $(embedMigrationManifest "migrations/application/manifest")

mondoMigrations :: Either DefinitionError MigrationComponent
mondoMigrations = migrationComponentFromEmbeddedSql "mondo" (Set.singleton "keiro") embeddedMigrationEntries

mondoPlan :: Either DefinitionError (Either PlanError MigrationPlan)
mondoPlan = do
  kiroku <- kirokuMigrations
  keiro <- keiroMigrations
  mondo <- mondoMigrations
  pure (migrationPlan (kiroku :| [keiro, mondo]))

resolveMondoPlan :: IO MigrationPlan
resolveMondoPlan = resolvePlan mondoPlan

-- | The Kiroku and Keiro components without Mondo's own SQL.
--
-- The migrate CLI parses its command and runs @new@ against this plan, which
-- never reads Mondo's migration files: a migration still being written cannot
-- break @--help@ or the creation of the next one.
frameworkPlan :: Either DefinitionError (Either PlanError MigrationPlan)
frameworkPlan = do
  kiroku <- kirokuMigrations
  keiro <- keiroMigrations
  pure (migrationPlan (kiroku :| [keiro]))

resolveFrameworkPlan :: IO MigrationPlan
resolveFrameworkPlan = resolvePlan frameworkPlan

resolvePlan :: Either DefinitionError (Either PlanError MigrationPlan) -> IO MigrationPlan
resolvePlan resolved = case resolved of
  Left definitionError -> fail (renderDefinitionError definitionError)
  Right (Left planError) -> fail (show planError)
  Right (Right plan) -> pure plan

-- | pg-migrate 1.2.0.0 reports invalid embedded SQL without naming the file,
-- so name each Mondo migration that fails on its own.
renderDefinitionError :: DefinitionError -> String
renderDefinitionError definitionError =
  case invalidEntries of
    [] -> show definitionError
    entries -> intercalate "\n" (renderEntry <$> entries)
  where
    invalidEntries =
      [ (file, entryError)
      | (file, sql) <- NonEmpty.toList embeddedMigrationEntries,
        Left entryError <- [entryDefinition file sql]
      ]
    entryDefinition file sql =
      maybe (Left (InvalidEmbeddedMigrationFile file)) (`sqlMigration` sql) (Text.stripSuffix ".sql" (Text.pack file))
    renderEntry (file, entryError) =
      "Mondo migration mondo-migrations/migrations/application/" <> file <> ": " <> show entryError <> hint entryError
    hint entryError = case entryError of
      InvalidSql EmptySql -> " (the file has no SQL statements yet)"
      _ -> ""
