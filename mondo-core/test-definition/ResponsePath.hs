module ResponsePath (responseTests) where

import Data.Aeson (Value (..), eitherDecode, encode)
import Data.Foldable (toList)
import Data.List (sortOn)
import Data.List.NonEmpty (NonEmpty)
import Data.Map.Strict qualified as Map
import Data.Set qualified as Set
import Data.Time (fromGregorian)
import Mondo.App.Settings (Limits (..))
import Mondo.Instrument.Definition
import Mondo.Instrument.Identity (IdentityPolicy (Attributed))
import Mondo.Response.Answer
import Mondo.Response.Path
import Test.QuickCheck (arbitrary, forAll, isSuccess, quickCheckResult, (===))
import Test.Tasty (TestTree, testGroup)
import Test.Tasty.HUnit (assertBool, assertFailure, testCase, (@?=))

responseTests :: TestTree
responseTests =
  testGroup
    "Response answers and paths"
    [ testCase "answers round-trip without rendering values for diagnostics" $ do
        mapM_ (\value -> eitherDecode (encode value) @?= Right value) goodAnswers
        show (TextAnswer "private answer") @?= "Answer(text) <redacted>",
      testCase "all declared answer domains validate and enforce bounds" $ do
        mapM_ (\(domain, value) -> validateAnswer (limits {textAnswerCharacters = 254}) (question domain) value @?= Right ()) accepted
        reject (Scale 1 5 "Low" "High") (ScaleAnswer 14) "answer_out_of_bounds"
        reject (Scale 1 5 "Low" "High") (NumberAnswer 3) "answer_wrong_kind"
        reject (MultipleChoice [Option "a" "A"] 1 1) (OptionsAnswer Set.empty) "answer_out_of_bounds"
        reject (SingleChoice [Option "a" "A"]) (OptionAnswer "b") "answer_unknown_option"
        reject (FreeText 10) (TextAnswer "12345678901") "answer_out_of_bounds"
        validateAnswer
          (limits {textAnswerCharacters = 10})
          (question (FreeText 12))
          (TextAnswer "12345678901")
          @?= Left (AnswerProblem branching "answer_out_of_bounds")
        reject (FormattedText Email) (TextAnswer "x@ y.z") "answer_bad_format"
        reject (FormattedText Url) (TextAnswer "https:///missing-host") "answer_bad_format"
        reject (FormattedText Url) (TextAnswer "ftp://example.org/") "answer_bad_format"
        reject (FormattedText Telephone) (TextAnswer "+1234567") "answer_bad_format",
      testCase "a skipped answer cannot change a later path step" $
        withDefinition $ \valid -> do
          let verify skipped =
                let answers = Map.singleton branching (BooleanAnswer False)
                    withSkipped = Map.insert followup (BooleanAnswer skipped) answers
                 in computePath valid withSkipped === computePath valid answers
          result <- quickCheckResult (forAll arbitrary verify)
          assertBool "skip path invariance" (isSuccess result),
      testCase "turning a branch off clears its answer and transitive blank permanently" $
        withDefinition $ \valid -> do
          let old = Map.fromList [(branching, Given (BooleanAnswer True)), (followup, Given (BooleanAnswer True)), (later, Blank)]
              change = AnswerPatch [PatchEntry branching (Enter (BooleanAnswer False))]
              expected = AnswerPatch [PatchEntry branching (Enter (BooleanAnswer False)), PatchEntry followup Clear, PatchEntry later Clear]
          normalizePatch limits valid old change @?= Right expected
          let back = applyPatch (applyPatch old expected) (AnswerPatch [PatchEntry branching (Enter (BooleanAnswer True))])
              path = computePath valid (visibleAnswers back)
          nextQuestion path back @?= Just followup
          Map.lookup later back @?= Nothing,
      testCase "explicit blank advances and absent required answers block submission" $
        withDefinition $ \valid -> do
          let initial = Map.singleton branching (Given (BooleanAnswer True))
              answered = Map.insert followup (Given (BooleanAnswer True)) initial
              path = computePath valid (visibleAnswers answered)
          nextQuestion path answered @?= Just later
          nextQuestion path (Map.insert later Blank answered) @?= Nothing
          submissionProblems limits valid Map.empty @?= [AnswerProblem branching "answer_required"],
      testCase "save rejects duplicate edits and answers to skipped questions" $
        withDefinition $ \valid -> do
          let known = Map.singleton branching (Given (BooleanAnswer False))
              skipped = AnswerPatch [PatchEntry followup (Enter (BooleanAnswer True))]
              duplicate = AnswerPatch [PatchEntry branching Clear, PatchEntry branching (Enter (BooleanAnswer True))]
          case normalizePatch limits valid known skipped of
            Left errors -> toList errors @?= [AnswerProblem followup "answer_question_skipped"]
            Right _ -> assertFailure "An answer for a skipped question was accepted."
          case normalizePatch limits valid known duplicate of
            Left errors -> toList errors @?= [AnswerProblem branching "answer_duplicate_question"]
            Right _ -> assertFailure "A duplicate edit was accepted.",
      testCase "a visitor submission drops skipped answers and keeps the asked ones in order" $
        withDefinition $ \valid -> do
          let submitted = AnswerPatch [PatchEntry later (Enter (TextAnswer "hidden")), PatchEntry followup (Enter (BooleanAnswer True)), PatchEntry branching (Enter (BooleanAnswer False))]
          case normalizeSubmission limits valid submitted of
            Left errors -> assertFailure (show errors)
            Right (kept, path) -> do
              kept @?= AnswerPatch [PatchEntry branching (Enter (BooleanAnswer False))]
              Set.member followup (askedOn path) @?= False
          let full = AnswerPatch [PatchEntry branching (Enter (BooleanAnswer True)), PatchEntry followup (Enter (BooleanAnswer True)), PatchEntry later (Enter (TextAnswer "kept"))]
          fmap fst (normalizeSubmission limits valid full) @?= Right full,
      testCase "a visitor submission reports every problem at once" $
        withDefinition $ \valid -> do
          normalizeSubmission limits valid (AnswerPatch [])
            `refusedWith` [AnswerProblem branching "answer_required"]
          normalizeSubmission limits valid (AnswerPatch [PatchEntry branching (Enter (BooleanAnswer True)), PatchEntry followup (Enter (BooleanAnswer True)), PatchEntry later (Enter (TextAnswer "much too long"))])
            `refusedWith` [AnswerProblem later "answer_out_of_bounds"]
          normalizeSubmission limits valid (AnswerPatch [PatchEntry branching Clear, PatchEntry followup (Enter (BooleanAnswer True)), PatchEntry followup Clear])
            `refusedWith` [AnswerProblem branching "answer_expected", AnswerProblem followup "answer_duplicate_question"]
          normalizeSubmission limits valid (AnswerPatch [PatchEntry unknown (Enter (BooleanAnswer True))])
            `refusedWith` [AnswerProblem unknown "unknown_question"]
    ]
  where
    goodAnswers = map snd accepted
    accepted =
      [ (YesNo, BooleanAnswer True),
        (SingleChoice [Option "a" "A"], OptionAnswer "a"),
        (MultipleChoice [Option "a" "A", Option "b" "B"] 1 2, OptionsAnswer (Set.fromList ["a", "b"])),
        (Scale 1 5 "Low" "High", ScaleAnswer 5),
        (NumberRange 0 10, NumberAnswer 2.5),
        (DateRange today today, DateAnswer today),
        (FreeText 8, TextAnswer "optional"),
        (FormattedText Email, TextAnswer "a@example.org"),
        (FormattedText Url, TextAnswer "https://example.org/a"),
        (FormattedText Telephone, TextAnswer "+1 (234) 567-8910")
      ]
    today = fromGregorian 2026 12 16
    question domain = Question branching "Fixture question" domain True Nothing Nothing
    reject domain value code = validateAnswer limits (question domain) value @?= Left (AnswerProblem branching code)

limits :: Limits
limits = Limits 200 100 128 1000 1048576 1000 100000 10000

withDefinition :: (ValidDefinition -> IO ()) -> IO ()
withDefinition verify =
  case validateDefinition limits Attributed $
    Definition
      [ Question branching "Continue?" YesNo True Nothing Nothing,
        Question followup "Still continue?" YesNo False (Just (Conditional (Equals branching (Bool True)))) Nothing,
        Question later "Comment" (FreeText 10) False (Just (Conditional (Answered followup))) Nothing
      ]
      "Response paths fixture." of
    Left errors -> assertFailure (show errors)
    Right valid -> verify valid

refusedWith :: (Show a) => Either (NonEmpty AnswerProblem) a -> [AnswerProblem] -> IO ()
refusedWith result expected = case result of
  Left problems -> sortOn show (toList problems) @?= sortOn show expected
  Right accepted -> assertFailure ("A visitor submission was accepted: " <> show accepted)

askedOn :: Path -> Set.Set QuestionId
askedOn path = Set.fromList [step.questionId | step <- path.steps, step.asked]

branching, followup, later, unknown :: QuestionId
branching = either (error . show) id (parseQuestionId "question_01h455vb4pex5vsknk084sn021")
followup = either (error . show) id (parseQuestionId "question_01h455vb4pex5vsknk084sn022")
later = either (error . show) id (parseQuestionId "question_01h455vb4pex5vsknk084sn023")
unknown = either (error . show) id (parseQuestionId "question_01h455vb4pex5vsknk084sn099")
