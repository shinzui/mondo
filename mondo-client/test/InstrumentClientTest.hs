module Main (main) where

import Data.Text qualified as Text
import Mondo.Api.Problem (Problem (..), Result (..))
import Mondo.Client (bearerToken, instrumentClient)
import Mondo.Instrument.Api (CreateInstrumentRequest (..), InstrumentApi (..), InstrumentResponse (..))
import Network.HTTP.Client (defaultManagerSettings, newManager)
import Servant.Client (mkClientEnv, parseBaseUrl, runClientM)
import System.Environment (lookupEnv)

main :: IO ()
main = do
  endpoint <- lookupEnv "MONDO_BASE_URL"
  token <- lookupEnv "MONDO_OWNER_TOKEN"
  case (endpoint, token) of
    (Nothing, Nothing) -> putStrLn "Run scripts/http-conformance to exercise the typed client."
    (Just url, Just credential) -> do
      base <- parseBaseUrl url
      manager <- newManager defaultManagerSettings
      let auth = bearerToken (Text.pack credential)
          client = instrumentClient
          environment = mkClientEnv manager base
          replay title = runClientM (client.createInstrument auth "hurl-create" (CreateInstrumentRequest title "attributed")) environment
      result <- replay "Recruiting"
      case result of
        Right (Success instrument) -> do
          readBack <- runClientM (client.getInstrument auth instrument.instrumentId) environment
          case readBack of
            Right (Success view) | view == instrument -> pure ()
            _ -> fail "The typed client could not read the same instrument."
        _ -> fail "The typed client could not recover the instrument."
      changed <- replay "Different title"
      case changed of
        Right (Conflict problem) | problem.code == "request_key_conflict" -> pure ()
        _ -> fail "The typed client did not decode the conflict problem."
    _ -> fail "Configure both the fixture URL and token."
