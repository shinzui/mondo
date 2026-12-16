{-# LANGUAGE TemplateHaskell #-}
{-# OPTIONS_GHC -fplugin=Database.PostgreSQL.Migrate.Embed.RecompilePlugin #-}

module Mondo.Migrations
  ( mondoMigrations,
    mondoPlan,
    resolveMondoPlan,
    embeddedMigrationEntries,
  )
where

import Data.ByteString (ByteString)
import Data.List.NonEmpty (NonEmpty (..))
import Data.Set qualified as Set
import Database.PostgreSQL.Migrate
  ( DefinitionError,
    MigrationComponent,
    MigrationPlan,
    PlanError,
    migrationComponentFromEmbeddedSql,
    migrationPlan,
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
resolveMondoPlan = either (fail . show) (either (fail . show) pure) mondoPlan
