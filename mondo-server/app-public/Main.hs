module Main (main) where

import Mondo.Migrations (resolveMondoPlan)
import Mondo.Public.Boot (runPublic)

main :: IO ()
main = resolveMondoPlan >>= runPublic
