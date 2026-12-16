module Mondo.App.Config (AppConfig (..), withAppConfig) where

import Control.Exception (evaluate)
import Control.Monad (forM_)
import Data.Text qualified as Text
import Database.PostgreSQL.Migrate (MigrationPlan)
import Keiro.Projection.Catalog (ValidatedProjectionCatalog)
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
        Right (Left problem) -> fail ("Mondo projection catalog refused registration: " <> show problem)
        Right (Right _) ->
          action AppConfig {settings, store, catalog = checkedCatalog, instrumentStream = checkedStream, tracer, metrics}
