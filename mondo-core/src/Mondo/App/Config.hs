module Mondo.App.Config (AppConfig (..), withAppConfig, adoptInstrumentCatalog) where

import Control.Exception (evaluate)
import Control.Monad (forM_)
import Data.List.NonEmpty (NonEmpty (..))
import Data.Text (Text)
import Data.Text qualified as Text
import Database.PostgreSQL.Migrate (MigrationPlan)
import Keiro.Projection.Catalog (ValidatedProjectionCatalog, mkRebuildGroupId)
import Keiro.ReadModel.Rebuild qualified as Rebuild
import Keiro.Telemetry (KeiroMetrics, newKeiroMetrics)
import Kiroku.Store (KirokuStore)
import Mondo.App.Settings (Settings (..), revealSecret)
import Mondo.Generated.ProjectionCatalog (registerProjectionCatalog, validatedProjectionCatalog)
import Mondo.Instrument.Event (InstrumentEventStream, instrumentEventStream)
import Mondo.Postgres.Runner (requireMigrations, runStore, withStore)
import OpenTelemetry.Metric.Core (getMeter)
import OpenTelemetry.SDK (OTelSignals (..), withOpenTelemetry)
import OpenTelemetry.Trace.Core (Tracer, makeTracer, tracerOptions)
import System.Environment (setEnv)

data AppConfig = AppConfig
  { settings :: !Settings,
    store :: !KirokuStore,
    catalog :: !ValidatedProjectionCatalog,
    instrumentStream :: !InstrumentEventStream,
    tracer :: !Tracer,
    metrics :: !KeiroMetrics
  }

withAppConfig :: MigrationPlan -> Settings -> (AppConfig -> IO a) -> IO a
withAppConfig plan settings action = do
  let connection = revealSecret settings.databaseUrl
  requireMigrations connection plan
  checkedCatalog <- evaluate validatedProjectionCatalog
  checkedStream <- evaluate instrumentEventStream
  forM_ settings.telemetryEndpoint $ setEnv "OTEL_EXPORTER_OTLP_ENDPOINT" . Text.unpack
  withOpenTelemetry $ \signals -> do
    let tracer = makeTracer signals.otelTracerProvider "mondo" tracerOptions
    metrics <- getMeter signals.otelMeterProvider "mondo" >>= newKeiroMetrics
    withStore connection settings.schema settings.poolSize metrics $ \store -> do
      registration <- runStore store registerProjectionCatalog
      case registration of
        Left _ -> fail "Mondo could not register its projection catalog in PostgreSQL."
        Right (Left Rebuild.RegisteredGroupSliceDrift {}) ->
          fail "Mondo projection catalog changed. Apply the migrations and run mondo-server adopt-projections with the migration role before starting the service."
        Right (Left problem) -> fail ("Mondo projection catalog refused registration: " <> show problem)
        Right (Right _) ->
          action AppConfig {settings, store, catalog = checkedCatalog, instrumentStream = checkedStream, tracer, metrics}

adoptInstrumentCatalog :: MigrationPlan -> Text -> IO ()
adoptInstrumentCatalog plan connection = do
  requireMigrations connection plan
  catalog <- evaluate validatedProjectionCatalog
  authority <- either (fail . show) pure (mkRebuildGroupId "instrument_authority")
  view <- either (fail . show) pure (mkRebuildGroupId "instrument_views")
  withOpenTelemetry $ \signals -> do
    metrics <- getMeter signals.otelMeterProvider "mondo" >>= newKeiroMetrics
    withStore connection "mondo" 2 metrics $ \store -> do
      result <- runStore store registerProjectionCatalog
      case result of
        Right (Right _) -> pure ()
        Right (Left Rebuild.RegisteredGroupSliceDrift {}) -> do
          outcome <- runStore store (Rebuild.adoptCatalogGroups catalog (authority :| [view]))
          case outcome of
            Right (Right _) -> do
              checked <- runStore store registerProjectionCatalog
              case checked of
                Right (Right _) -> pure ()
                _ -> fail "Mondo projection registration failed after adoption."
            Right (Left problem) -> fail ("Mondo projection adoption was refused: " <> show problem)
            Left _ -> fail "Mondo could not adopt the projection catalog in PostgreSQL."
        Right (Left problem) -> fail ("Mondo projection catalog refused registration: " <> show problem)
        Left _ -> fail "Mondo could not read its projection catalog in PostgreSQL."
