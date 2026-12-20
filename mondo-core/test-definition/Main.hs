module Main (main) where

import Data.Aeson (Value (..), eitherDecode, eitherDecodeFileStrict', encode, toJSON)
import Data.Aeson.KeyMap qualified as KeyMap
import Data.Either (isLeft)
import Data.Foldable (toList)
import Data.Map.Strict qualified as Map
import Data.Text qualified as Text
import Mondo.App.Settings (Limits (..))
import Mondo.Instrument.Definition
import Mondo.Instrument.Identity (IdentityPolicy (..))
import Mondo.Instrument.Locale (Locale (..))
import Mondo.Instrument.PublicAccess qualified as Access
import Mondo.Results.Policy qualified as Results
import ResponsePath (responseTests)
import Test.QuickCheck (arbitrary, chooseInt, elements, forAll, isSuccess, quickCheckResult, shuffle, (===))
import Test.Tasty (defaultMain, testGroup)
import Test.Tasty.HUnit (assertBool, assertFailure, testCase, (@?=))

main :: IO ()
main = do
  let goldenFile = "test/golden/definition/representative.json"
  decoded <- eitherDecodeFileStrict' @Definition goldenFile
  definition <- either fail pure decoded
  defaultMain $
    testGroup
      "Instrument definitions"
      [ responseTests,
        testCase "public access locale uses a fixed stored default and rejects unsupported tags" $ do
          let english = Access.defaultPublicAccess Access.storedDefaultDailyCap
              japanese = Access.PublicAccess False [] False False Access.storedDefaultDailyCap Nothing Japanese
          eitherDecode "{}" @?= Right english
          eitherDecode (encode english) @?= Right english
          eitherDecode (encode japanese) @?= Right japanese
          assertBool "unknown stored locale" (isLeft (eitherDecode @Access.PublicAccess "{\"locale\":\"fr\"}"))
          case toJSON english of
            Object fields -> KeyMap.lookup "locale" fields @?= Nothing
            _ -> assertFailure "Public access must be a JSON object."
          case toJSON japanese of
            Object fields -> KeyMap.lookup "locale" fields @?= Just (String "ja")
            _ -> assertFailure "Public access must be a JSON object."
          case Access.validatePublicAccess limits (Access.PublicAccessInput Nothing Nothing Nothing Nothing Nothing Nothing (Just "fr")) of
            Left problems -> map (.code) (toList problems) @?= ["locale_unsupported"]
            Right _ -> assertFailure "An unsupported locale was accepted.",
        testCase "results disclosure is attributed and respects the whole group and each cell" $ do
          Results.disclosurePolicy Confidential 5 @?= Nothing
          Results.disclosurePolicy Anonymous 5 @?= Nothing
          case Results.disclosurePolicy Attributed 5 of
            Nothing -> assertFailure "Attributed disclosure was denied."
            Just policy -> do
              Results.allowsGroup policy 4 @?= False
              Results.allowsGroup policy 5 @?= True
              Results.allowsBreakdown policy [0, 5] @?= True
              Results.allowsBreakdown policy [1, 4] @?= False
              Results.progressTotals policy True 6 5 5 7 @?= Results.ProgressTotals Nothing Nothing (Just 5) Nothing (Just 7)
              Results.progressTotals policy False 6 5 5 4 @?= Results.ProgressTotals Nothing Nothing Nothing Nothing Nothing
              Results.progressTotals policy False 5 5 5 0 @?= Results.ProgressTotals (Just 5) (Just 5) (Just 5) Nothing (Just 0),
        testCase "golden binds every answer domain and condition form" $ do
          expected <- eitherDecodeFileStrict' @Value goldenFile
          Right (toJSON definition) @?= expected
          fmap validatedDefinition (validateDefinition limits Attributed definition) @?= Right definition,
        testCase "random question order, subsets and variants preserve JSON" $ do
          let generate = do
                order <- shuffle definition.questions
                size <- chooseInt (0, length order)
                format <- elements [Email, Url, Telephone]
                required <- arbitrary
                consent <- Text.pack <$> arbitrary
                let amend question =
                      question
                        { required,
                          domain = case question.domain of
                            FormattedText _ -> FormattedText format
                            other -> other
                        }
                pure (Definition (map amend (take size order)) consent)
          result <- quickCheckResult (forAll generate (\value -> eitherDecode (encode value) === Right value))
          assertBool "definition JSON round-trip" (isSuccess result),
        testCase "section marks round-trip and group consecutive questions" $
          case definition.questions of
            first : second : third : _ -> do
              let titled = second {section = Just (Section (Just "Your team"))}
                  untitled = third {section = Just (Section Nothing)}
                  sectioned = Definition [first, titled, untitled] definition.consentText
                  startsMarked = Definition [titled, first, untitled] definition.consentText
              eitherDecode (encode sectioned) @?= Right sectioned
              definitionSections sectioned @?= [(Nothing, [first]), (Just "Your team", [titled]), (Nothing, [untitled])]
              definitionSections startsMarked @?= [(Just "Your team", [titled, first]), (Nothing, [untitled])]
              toJSON (Section Nothing) @?= Object KeyMap.empty
              case toJSON first of
                Object fields -> KeyMap.lookup "section" fields @?= Nothing
                _ -> assertFailure "The question must be a JSON object."
            _ -> assertFailure "The golden fixture needs three questions.",
        testCase "section titles may be omitted or contain 200 characters" $
          case definition.questions of
            first : _ -> do
              let validate title =
                    validateDefinition limits Attributed $
                      Definition [first {section = Just (Section title)}] definition.consentText
                  requireProblem title code = case validate (Just title) of
                    Right _ -> assertFailure "An invalid section title was accepted."
                    Left errors -> toList errors @?= [DefinitionProblem (Just first.questionId) code]
              assertBool "title omitted" (not (isLeft (validate Nothing)))
              assertBool "200 characters" (not (isLeft (validate (Just (Text.replicate 200 "界")))))
              requireProblem " \t" "section_title_required"
              requireProblem (Text.replicate 201 "界") "section_title_too_long"
            _ -> assertFailure "The golden fixture needs a question.",
        testCase "conditions can only refer to previous closed questions" $
          case definition.questions of
            first : next : rest -> do
              let invalid = first {rule = Just (Conditional (Answered next.questionId))}
                  reordered = Definition (invalid : next : rest) definition.consentText
              case validateDefinition limits Attributed reordered of
                Right _ -> assertFailure "A forward reference was accepted."
                Left errors ->
                  assertBool "the error identifies the conditioned question" $
                    DefinitionProblem (Just first.questionId) "condition_requires_earlier_question" `elem` toList errors
            _ -> assertFailure "The golden fixture needs multiple questions.",
        testCase "anonymous definitions refuse formatted text" $
          assertBool "formatted text" (isLeft (validateDefinition limits Anonymous definition)),
        testCase "missing answers fail elementary tests" $
          case definition.questions of
            first : _ -> do
              evaluateCondition Map.empty (Equals first.questionId (Bool True)) @?= False
              evaluateCondition (Map.singleton first.questionId (Bool True)) (Equals first.questionId (Bool True)) @?= True
            _ -> assertFailure "The golden fixture needs a question.",
        testCase "option relabelling preserves the answer domain and changed keys do not" $ do
          sameAnswerDomain (SingleChoice [Option "web" "Website"]) (SingleChoice [Option "web" "Web"]) @?= True
          sameAnswerDomain (SingleChoice [Option "web" "Website"]) (SingleChoice [Option "app" "Website"]) @?= False
      ]
  where
    limits = Limits 200 100 10000 1000 1048576 1000 100000 10000
