module Main (main) where

import Mondo.Migrations (resolveMondoPlan)
import Mondo.Server.Boot (runServer)

main :: IO ()
main = resolveMondoPlan >>= runServer
