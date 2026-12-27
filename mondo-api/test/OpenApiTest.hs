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
          let discards = at "paths" doc
              discardOperation route method = at method (at route discards)
              discardStatuses operation = case at "responses" operation of Object fields -> sort (KM.keys fields); _ -> []
          at "operationId" (discardOperation "/instruments/{instrumentId}/visitor-responses/discards/preview" "get") @?= String "previewVisitorDiscard"
          at "operationId" (discardOperation "/instruments/{instrumentId}/visitor-responses/discards" "post") @?= String "discardVisitorWindow"
          at "operationId" (discardOperation "/instruments/{instrumentId}/visitor-responses/{responseId}/discard" "post") @?= String "discardVisitorResponse"
          at "operationId" (discardOperation "/instruments/{instrumentId}/visitor-responses/discards/{removalId}" "get") @?= String "getVisitorDiscard"
          assertBool "a window discard answers 200 for nothing and 202 for a removal" $
            all (`elem` discardStatuses (discardOperation "/instruments/{instrumentId}/visitor-responses/discards" "post")) ["200", "202", "409", "422"]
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
        testCase "the owner response recipient reference permits null" $ do
          let response = at "OwnerResponse" (at "schemas" (at "components" doc))
          assertBool "recipientReference is nullable" (containsNull (at "recipientReference" (at "properties" response))),
        testCase "only the service document serves an uncredentialed invitation form" $ do
          let form = at "get" (at "/link/form" (at "paths" doc))
              content = at "content" (at "200" (at "responses" form))
          at "operationId" form @?= String "getInvitationForm"
          at "security" form @?= Null
          at "parameters" form @?= Null
          assertBool "the form is HTML" (at "text/html;charset=utf-8" content /= Null || at "text/html" content /= Null)
          at "/link/form" (at "paths" public) @?= Null,
        testCase "the public document has only the probes and the form, with no credential" $ do
          let routes = case at "paths" public of Object fields -> sort (KM.keys fields); _ -> []
              form = at "/f/{instrumentId}" (at "paths" public)
              post = at "post" form
              statuses operation = case at "responses" operation of Object fields -> sort (KM.keys fields); _ -> []
          routes @?= ["/f/{instrumentId}", "/f/{instrumentId}/form", "/health/live", "/health/ready"]
          at "securitySchemes" (at "components" public) @?= Null
          -- The HTML form answers every status with a page.
          let page = at "/f/{instrumentId}/form" (at "paths" public)
              pageTypes operation = case at "responses" operation of
                Object fields -> [sort (case at "content" response of Object types -> KM.keys types; _ -> []) | response <- KM.elems fields]
                _ -> []
          statuses (at "get" page) @?= ["200", "404", "429", "503"]
          assertBool "every page response is HTML" (all (== ["text/html;charset=utf-8"]) (pageTypes (at "get" page)))
          at "operationId" (at "get" page) @?= String "readPublicFormPage"
          statuses (at "post" page) @?= ["200", "303", "400", "403", "404", "409", "413", "415", "422", "429", "503"]
          assertBool "every form post response but the redirect is HTML" (all (== ["text/html;charset=utf-8"]) (filter (not . null) (pageTypes (at "post" page))))
          at "operationId" (at "post" page) @?= String "submitPublicFormPage"
          statuses (at "get" form) @?= ["200", "404", "429", "500", "503"]
          statuses (at "options" form) @?= ["204", "404", "429", "503"]
          statuses post @?= ["200", "400", "403", "404", "409", "413", "422", "429", "500", "503"]
          assertBool "429 names Retry-After" (at "Retry-After" (at "headers" (at "429" (at "responses" post))) /= Null)
          at "operationId" post @?= String "submitPublicForm"
          -- A token's nonce is the key, so the header is needed only without one.
          assertBool "optional idempotency key" $
            case at "parameters" post of
              Array parameters -> any (\value -> at "name" value == String "Idempotency-Key" && at "required" value /= Bool True) parameters
              _ -> False
          let schemas = at "schemas" (at "components" public)
              properties name = case at "properties" (at name schemas) of Object fields -> fields; _ -> mempty
              requiredOf name = case at "required" (at name schemas) of Array names -> foldr (:) [] names; _ -> []
          assertBool "the form document names no title, owner or deadline" $
            not (any (`KM.member` properties "PublicFormDocument") ["title", "owner", "deadline"]) && KM.member "questions" (properties "PublicFormDocument")
          assertBool "the form document carries its token" $
            all (`elem` requiredOf "PublicFormDocument") ["token", "minimumFillSeconds", "expiresAt", "decoyField"]
              && KM.member "work" (properties "PublicFormDocument")
              && notElem (String "work") (requiredOf "PublicFormDocument")
          assertBool "a submission may carry a token, a decoy and work" $
            all (`KM.member` properties "PublicSubmission") ["token", "website", "work"]
              && all (`notElem` requiredOf "PublicSubmission") ["token", "website", "work"]
      ]
  where
    doc = toJSON openApi
    public = toJSON publicOpenApi

containsNull :: Value -> Bool
containsNull (String "null") = True
containsNull (Object fields) = any containsNull fields
containsNull (Array values) = any containsNull values
containsNull _ = False
