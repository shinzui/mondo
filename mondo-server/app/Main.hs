module Main (main) where

import Data.Text qualified as Text
import Mondo.App.Config (adoptInstrumentCatalog)
import Mondo.Migrations (resolveMondoPlan)
import Mondo.Server.Boot (runServer)
import System.Environment (getArgs, lookupEnv)
import System.Exit (die)

main :: IO ()
main = do
  plan <- resolveMondoPlan
  arguments <- getArgs
  case arguments of
    ["adopt-projections"] -> do
      configured <- maybe "" Text.pack <$> lookupEnv "DATABASE_URL"
      if Text.null (Text.strip configured)
        then die "Set DATABASE_URL to the migration connection for this command."
        else adoptInstrumentCatalog plan configured
      putStrLn "Mondo projection catalog is current."
    _ -> runServer plan
