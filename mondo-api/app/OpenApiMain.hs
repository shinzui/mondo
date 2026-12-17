module Main (main) where

import Data.Aeson (encode)
import Data.ByteString.Lazy.Char8 qualified as LBS
import Mondo.Api.OpenApi (openApi, publicOpenApi)
import System.Environment (getArgs)
import System.Exit (die)

-- | Print the authenticated API's document, or with @public@ the public
-- endpoint's.
main :: IO ()
main = do
  arguments <- getArgs
  case arguments of
    [] -> LBS.putStrLn (encode openApi)
    ["public"] -> LBS.putStrLn (encode publicOpenApi)
    _ -> die "Usage: mondo-openapi [public]"
