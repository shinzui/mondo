module Mondo.Workers.Config (loadWorkerSettings) where

import Mondo.App.Settings

loadWorkerSettings :: IO (Maybe Settings)
loadWorkerSettings =
  loadSettings "Run the Mondo worker" settingsConfig (settingsValidators id) environmentKeys
