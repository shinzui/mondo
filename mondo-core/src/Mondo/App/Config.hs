module Mondo.App.Config (AppConfig (..), withAppConfig, withVerifiedAppConfig, adoptProjections) where

import Control.Exception (evaluate)
import Control.Monad (forM_)
import Data.List.NonEmpty (NonEmpty (..))
import Data.Set qualified as Set
import Data.Text (Text)
import Data.Text qualified as Text
import Database.PostgreSQL.Migrate (MigrationPlan)
import Hasql.Decoders qualified as Decode
import Hasql.Encoders qualified as Encode
import Hasql.Statement (preparable)
import Hasql.Transaction qualified as Tx
import Keiro.Projection.Catalog (ValidatedProjectionCatalog)
import Keiro.ReadModel.Rebuild qualified as Rebuild
import Keiro.Telemetry (KeiroMetrics, newKeiroMetrics)
import Kiroku.Store (KirokuStore)
import Kiroku.Store.Transaction (runTransaction)
import Kiroku.Store.Types (GlobalPosition (..))
import Mondo.App.Settings (Settings (..), revealSecret)
import Mondo.Generated.ProjectionCatalog (registerProjectionCatalog, responseViewsRebuildGroupId, validatedProjectionCatalog)
import Mondo.Instrument.Event (InstrumentEventStream, instrumentEventStream)
import Mondo.Postgres.Runner (requireMigrations, runStore, withStore)
import Mondo.ResponseView.ReadModelHoles (responseViewNeedsReplay)
import OpenTelemetry.Metric.Core (Meter, getMeter)
import OpenTelemetry.SDK (OTelSignals (..), withOpenTelemetry)
import OpenTelemetry.Trace.Core (Tracer, makeTracer, tracerOptions)
import System.Environment (setEnv)

data AppConfig = AppConfig
  { settings :: !Settings,
    store :: !KirokuStore,
    catalog :: !ValidatedProjectionCatalog,
    instrumentStream :: !InstrumentEventStream,
    tracer :: !Tracer,
    metrics :: !KeiroMetrics,
    -- | The meter Keiro's metrics come from, for Mondo's own instruments.
    meter :: !Meter
  }

-- | Start a process that owns the projection catalog: it registers the
-- compiled catalog, then refuses to serve while the response views need
-- replay.
withAppConfig :: MigrationPlan -> Settings -> (AppConfig -> IO a) -> IO a
withAppConfig plan settings = bootstrap plan settings $ \store -> do
  registration <- runStore store registerProjectionCatalog
  case registration of
    Left _ -> fail "Mondo could not register its projection catalog in PostgreSQL."
    Right (Left Rebuild.RegisteredGroupSliceDrift {}) ->
      fail "Mondo projection catalog changed. Apply the migrations and run mondo-server adopt-projections with the migration role before starting the service."
    Right (Left problem) -> fail ("Mondo projection catalog refused registration: " <> show problem)
    Right (Right _) -> runStore store (runTransaction responseViewNeedsReplay) >>= requireReplayed

-- | Start a process that may not write the catalog, such as the public
-- endpoint. It reads the registered catalog and refuses to start unless it
-- matches the compiled one exactly, and asks whether the response views need
-- replay through a function that returns one boolean, so it needs no read
-- of any response.
withVerifiedAppConfig :: MigrationPlan -> Settings -> (AppConfig -> IO a) -> IO a
withVerifiedAppConfig plan settings = bootstrap plan settings $ \store -> do
  preview <- runStore store (Rebuild.previewCatalogAdoption validatedProjectionCatalog)
  case preview of
    Left _ -> fail "Mondo could not read the registered projection catalog in PostgreSQL."
    Right adoption
      | catalogMatches adoption -> runStore store (runTransaction publicReplayCheck) >>= requireReplayed
      | otherwise ->
          fail "The registered projection catalog does not match this build. Start mondo-server, or run mondo-server adopt-projections with the migration role, before starting this process."
  where
    catalogMatches adoption =
      all ((== Rebuild.AdoptionUnchanged) . snd) adoption.groupStates
        && null adoption.removedGroups
        && all ((== Rebuild.RegistrationUpdate) . (.action)) adoption.registrations
        && null adoption.orphanedRegistrations
    publicReplayCheck =
      Tx.statement () $
        preparable
          "SELECT mondo.response_view_needs_replay()"
          Encode.noParams
          (Decode.singleRow (Decode.column (Decode.nonNullable Decode.bool)))

requireReplayed :: Either e Bool -> IO ()
requireReplayed = \case
  Right False -> pure ()
  Right True -> fail "The response views need replay. Run mondo-server adopt-projections with the migration role before starting the service."
  Left _ -> fail "Mondo could not check whether the response views have been rebuilt."

-- | The startup both modes share: migrations, telemetry and the store. The
-- check runs before the action and fails the process when it fails.
bootstrap :: MigrationPlan -> Settings -> (KirokuStore -> IO ()) -> (AppConfig -> IO a) -> IO a
bootstrap plan settings check action = do
  let connection = revealSecret settings.databaseUrl
  requireMigrations connection plan
  checkedCatalog <- evaluate validatedProjectionCatalog
  checkedStream <- evaluate instrumentEventStream
  forM_ settings.telemetryEndpoint $ setEnv "OTEL_EXPORTER_OTLP_ENDPOINT" . Text.unpack
  withOpenTelemetry $ \signals -> do
    let tracer = makeTracer signals.otelTracerProvider "mondo" tracerOptions
    meter <- getMeter signals.otelMeterProvider "mondo"
    metrics <- newKeiroMetrics meter
    withStore connection settings.schema settings.poolSize metrics $ \store -> do
      check store
      action AppConfig {settings, store, catalog = checkedCatalog, instrumentStream = checkedStream, tracer, metrics, meter}

adoptProjections :: MigrationPlan -> Text -> IO ()
adoptProjections plan connection = do
  requireMigrations connection plan
  catalog <- evaluate validatedProjectionCatalog
  withOpenTelemetry $ \signals -> do
    metrics <- getMeter signals.otelMeterProvider "mondo" >>= newKeiroMetrics
    withStore connection "mondo" 2 metrics $ \store -> do
      registerGroups store catalog Set.empty
      replayResponseViews store catalog
  where
    registerGroups store catalog adopted = do
      result <- runStore store registerProjectionCatalog
      case result of
        Right (Right _) -> pure ()
        Right (Left (Rebuild.RegisteredGroupSliceDrift group _ _))
          | Set.notMember group adopted -> do
              outcome <- runStore store (Rebuild.adoptCatalogGroups catalog (group :| []))
              case outcome of
                Right (Right _) -> registerGroups store catalog (Set.insert group adopted)
                Right (Left problem) -> fail ("Mondo projection adoption was refused: " <> show problem)
                Left _ -> fail "Mondo could not adopt the projection catalog in PostgreSQL."
        Right (Left problem) -> fail ("Mondo projection catalog refused registration: " <> show problem)
        Left _ -> fail "Mondo could not read its projection catalog in PostgreSQL."

    replayResponseViews store catalog = do
      runId <- either (fail . show) pure (Rebuild.mkRebuildRunId "response-results-v1")
      let request = Rebuild.RebuildRequest runId "operator" "Populate response answers and path steps" (GlobalPosition 0)
          options = Rebuild.defaultRebuildOptions request
      previous <- runStore store (Rebuild.inspectCatalogRebuild runId)
      case previous of
        Right (Right report)
          | report.runStatus == Rebuild.RebuildRunPromoted -> pure ()
          | otherwise -> runStore store (Rebuild.resumeCatalogRebuild catalog runId options) >>= requirePromotion
        Right (Left (Rebuild.CatalogRebuildRunNotFound _)) -> do
          needsReplay <- runStore store (runTransaction responseViewNeedsReplay)
          case needsReplay of
            Right False -> pure ()
            Right True -> runStore store (Rebuild.startCatalogRebuild catalog responseViewsRebuildGroupId options) >>= requirePromotion
            Left _ -> fail "Mondo could not check whether the response views need replay."
        _ -> fail "Mondo could not inspect the response view rebuild."

    requirePromotion = \case
      Right (Right report) | report.runStatus == Rebuild.RebuildRunPromoted -> pure ()
      _ -> fail "Mondo did not finish rebuilding the response views. Retry adopt-projections after checking the catalog rebuild report."
