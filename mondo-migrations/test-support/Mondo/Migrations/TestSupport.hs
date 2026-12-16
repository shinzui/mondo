module Mondo.Migrations.TestSupport
  ( Fixture,
    withMondoSuite,
    withFreshMondoDatabase,
    withMondoMigratedDatabase,
    resolveMondoPlan,
  )
where

import Data.Text (Text)
import Keiro.Test.Postgres (Fixture, withFreshDatabase, withMigratedSuiteWith)
import Mondo.Migrations (mondoMigrations, resolveMondoPlan)

withMondoSuite :: (Fixture -> IO a) -> IO a
withMondoSuite action = do
  component <- either (fail . show) pure mondoMigrations
  withMigratedSuiteWith [component] action

withFreshMondoDatabase :: Fixture -> (Text -> IO a) -> IO a
withFreshMondoDatabase = withFreshDatabase

withMondoMigratedDatabase :: (Text -> IO a) -> IO a
withMondoMigratedDatabase action =
  withMondoSuite (\fixture -> withFreshMondoDatabase fixture action)
