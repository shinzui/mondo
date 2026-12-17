module Main (main) where

import Data.Aeson (Value (..), eitherDecode, encode, toJSON)
import Data.Aeson.Key (Key)
import Data.Aeson.KeyMap qualified as KM
import Data.List (sort)
import Data.OpenApi (OpenApi)
import Mondo.Api.OpenApi (openApi, publicOpenApi)
import Test.Tasty (defaultMain, testGroup)
import Test.Tasty.HUnit (assertBool, testCase, (@?=))

at :: Key -> Value -> Value
at key (Object fields) = maybe Null id (KM.lookup key fields)
at _ _ = Null

main :: IO ()
main =
  defaultMain $
    testGroup
      "derived schema"
      [ testCase "OpenAPI 3.1 roundtrip" $ do
          at "openapi" doc @?= String "3.1.0"
          assertBool "schema decodes as OpenApi" (case eitherDecode @OpenApi (encode openApi) of Right _ -> True; Left _ -> False),
        testCase "live and ready both describe 200 and 503" $
          mapM_
            ( \path -> do
                let responses = at "responses" (at "get" (at path (at "paths" doc)))
                mapM_ (\status -> assertBool "missing probe response" (at status responses /= Null)) ["200", "503"]
            )
            ["/health/live", "/health/ready"],
        testCase "Instrument routes describe authentication, idempotency, and typed errors" $ do
          let bearer = at "mondoToken" (at "securitySchemes" (at "components" doc))
              post = at "post" (at "/instruments" (at "paths" doc))
              get = at "get" (at "/instruments/{instrumentId}" (at "paths" doc))
              problem = at "application/problem+json" (at "content" (at "409" (at "responses" post)))
          at "scheme" bearer @?= String "bearer"
          at "operationId" post @?= String "createInstrument"
          at "operationId" get @?= String "getInstrument"
          at "$ref" (at "schema" problem) @?= String "#/components/schemas/Problem"
          assertBool "required idempotency key" $
            case at "parameters" post of
              Array parameters -> any (\value -> at "name" value == String "Idempotency-Key" && at "required" value == Bool True) parameters
              _ -> False,
        testCase "revision list describes both Relay directions and its JSON error" $ do
          let operation = at "get" (at "/instruments/{instrumentId}/revisions" (at "paths" doc))
              errorContent = at "content" (at "400" (at "responses" operation))
          case at "parameters" operation of
            Array parameters -> do
              let queryNames = [name | parameter <- foldr (:) [] parameters, at "in" parameter == String "query", String name <- [at "name" parameter]]
              sort queryNames @?= ["after", "before", "first", "last"]
            _ -> assertBool "missing revision list parameters" False
          assertBool "Relay pagination declares JSON" (at "application/json" errorContent /= Null),
        testCase "library probe properties and nullable timestamp" $ do
          let schema = at "ProbeStatus" (at "schemas" (at "components" doc))
              props = at "properties" schema
          (case props of Object fields -> sort (KM.keys fields); _ -> []) @?= ["check", "failingSince", "status"]
          assertBool "fixed key is required" (case at "required" schema of Array keys -> String "failingSince" `elem` keys; _ -> False)
          assertBool "timestamp permits null" (containsNull (at "failingSince" props)),
        testCase "the public document has only the probes and the form, with no credential" $ do
          let routes = case at "paths" public of Object fields -> sort (KM.keys fields); _ -> []
              form = at "/f/{instrumentId}" (at "paths" public)
              post = at "post" form
              statuses operation = case at "responses" operation of Object fields -> sort (KM.keys fields); _ -> []
          routes @?= ["/f/{instrumentId}", "/health/live", "/health/ready"]
          at "securitySchemes" (at "components" public) @?= Null
          statuses (at "get" form) @?= ["200", "404", "429", "500", "503"]
          statuses (at "options" form) @?= ["204", "404", "429", "503"]
          statuses post @?= ["200", "400", "403", "404", "409", "413", "422", "429", "500", "503"]
          assertBool "429 names Retry-After" (at "Retry-After" (at "headers" (at "429" (at "responses" post))) /= Null)
          at "operationId" post @?= String "submitPublicForm"
          assertBool "required idempotency key" $
            case at "parameters" post of
              Array parameters -> any (\value -> at "name" value == String "Idempotency-Key" && at "required" value == Bool True) parameters
              _ -> False
          assertBool "the form document names no title, owner or deadline" $
            case at "properties" (at "PublicFormDocument" (at "schemas" (at "components" public))) of
              Object fields -> not (any (`KM.member` fields) ["title", "owner", "deadline"]) && KM.member "questions" fields
              _ -> False
      ]
  where
    doc = toJSON openApi
    public = toJSON publicOpenApi

containsNull :: Value -> Bool
containsNull (String "null") = True
containsNull (Object fields) = any containsNull fields
containsNull (Array values) = any containsNull values
containsNull _ = False
