module Main (main) where

import Mondo.Server.App (mkApp)
import Servant.Health.TestKit (probeContractTests)
import Test.Tasty (defaultMain)

main :: IO ()
main = defaultMain (probeContractTests "mondo probes" mkApp)
