module Mondo.Postgres.Runner
  ( StoreEffects,
    withStore,
    runStore,
    requireMigrations,
  )
where

import Data.Text (Text)
import Database.PostgreSQL.Migrate
  ( MigrationPlan,
    connectionProviderFromSettings,
    defaultRunOptions,
  )
import Effectful (Eff, IOE, liftIO, runEff)
import Effectful.Error.Static (Error, runErrorNoCallStack)
import Hasql.Connection.Settings qualified as Connection
import Keiro.Connection (keiroConnectionSettings)
import Keiro.Migrations (StartupHandshake (..), handshakePassed, missingMigrations)
import Keiro.Telemetry (KeiroMetrics, kirokuEventBridge)
import Kiroku.Store (KirokuStore)
import Kiroku.Store.Connection (ConnectionSettingsM (..))
import Kiroku.Store.Effect (Store, runStoreResource)
import Kiroku.Store.Effect.Resource
  ( KirokuStoreResource,
    getKirokuStore,
    runKirokuStoreWith,
    withKirokuStore,
  )
import Kiroku.Store.Error (StoreError)

type StoreEffects = '[Store, KirokuStoreResource, Error StoreError, IOE]

withStore :: Text -> Text -> Int -> KeiroMetrics -> (KirokuStore -> IO a) -> IO a
withStore connectionString applicationSchema connections metrics action =
  runEff . withKirokuStore connection $ getKirokuStore >>= liftIO . action
  where
    connection =
      (keiroConnectionSettings connectionString applicationSchema)
        { poolSize = connections,
          statementTimeout = Just 10,
          eventHandler = Just (kirokuEventBridge (Just metrics) (const (pure ())))
        }

runStore :: KirokuStore -> Eff StoreEffects a -> IO (Either StoreError a)
runStore store =
  runEff . runErrorNoCallStack @StoreError . runKirokuStoreWith store . runStoreResource

requireMigrations :: Text -> MigrationPlan -> IO ()
requireMigrations connectionString plan = do
  let provider = connectionProviderFromSettings (Connection.connectionString connectionString)
  outcome <- missingMigrations defaultRunOptions provider plan
  case outcome of
    Left _ -> fail "Mondo migration handshake could not read PostgreSQL."
    Right handshake
      | handshakePassed handshake -> pure ()
      | otherwise ->
          fail $
            "Mondo cannot start. Pending migrations: "
              <> show handshake.pendingMigrations
              <> ". Ledger issues: "
              <> show handshake.ledgerIssues
