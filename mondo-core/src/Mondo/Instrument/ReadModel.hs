module Mondo.Instrument.ReadModel (InstrumentViewRow (..), queryInstrument) where

import Effectful (Eff)
import Keiro.ReadModel
  ( PositionWaitOptions (..),
    QueryFreshness (..),
    ReadModelError,
    runQueryWithFreshness,
  )
import Kiroku.Store.Types (GlobalPosition)
import Mondo.App.Config (AppConfig (..))
import Mondo.App.Settings (Settings (..))
import Mondo.Instrument.Identity (InstrumentId)
import Mondo.InstrumentView.Generated.ReadModel (instrumentViewReadModel)
import Mondo.InstrumentView.ReadModelHoles (InstrumentViewRow (..))
import Mondo.Postgres.Runner (StoreEffects)
import Mondo.Subject (SubjectRef)

queryInstrument ::
  AppConfig ->
  SubjectRef ->
  InstrumentId ->
  Maybe GlobalPosition ->
  Eff StoreEffects (Either ReadModelError (Maybe InstrumentViewRow))
queryInstrument config owner instrument position =
  runQueryWithFreshness (Just config.metrics) freshness instrumentViewReadModel (owner, instrument)
  where
    freshness = case position of
      Nothing -> Immediate
      Just target ->
        WaitForPosition
          PositionWaitOptions
            { target = Just target,
              timeoutMicros = config.settings.viewWaitMillis * 1000,
              pollMicros = 10000
            }
