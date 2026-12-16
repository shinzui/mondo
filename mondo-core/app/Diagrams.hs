module Main (main) where

import Data.Text.IO qualified as Text
import Mondo.Diagrams (lifecycleDocument, lifecyclePath)
import System.Environment (getArgs)
import System.Exit (die)

main :: IO ()
main = do
  path <- lifecyclePath
  getArgs >>= \case
    ["--write"] -> Text.writeFile path lifecycleDocument
    ["--check"] -> do
      actual <- Text.readFile path
      if actual == lifecycleDocument
        then putStrLn "Domain lifecycle diagrams are current."
        else die "Domain lifecycle diagrams are stale. Run just diagrams."
    _ -> die "Usage: mondo-diagrams --check | --write"
