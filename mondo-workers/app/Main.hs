module Main (main) where

import Mondo.Migrations (resolveMondoPlan)
import Mondo.Workers.Boot (runWorker)

main :: IO ()
main = resolveMondoPlan >>= runWorker
