module Main (main) where

import Data.Text.IO qualified as Text
import Mondo.Diagrams (lifecycleDocument, lifecyclePath)
import System.Exit (die)

main :: IO ()
main = do
  actual <- lifecyclePath >>= Text.readFile
  if actual == lifecycleDocument
    then pure ()
    else die "Domain lifecycle diagrams are stale. Run just diagrams."
