module Mondo.Response.Path
  ( Path (..),
    PathStep (..),
    PathReason (..),
    pathReasonText,
    AnswerBook,
    AnswerMark (..),
    AnswerEdit (..),
    PatchEntry (..),
    AnswerPatch (..),
    computePath,
    nextQuestion,
    visibleAnswers,
    submissionProblems,
    applyPatch,
    normalizePatch,
    normalizeSubmission,
  )
where

import Data.Aeson (FromJSON (..), ToJSON (..), object, withObject, withText, (.:), (.:?), (.=))
import Data.List (find, mapAccumL)
import Data.List.NonEmpty (NonEmpty (..))
import Data.Map.Strict (Map)
import Data.Map.Strict qualified as Map
import Data.Set qualified as Set
import Data.Text (Text)
import Keiki.Shape (CanonicalTypeName (..))
import Mondo.App.Settings (Limits)
import Mondo.Instrument.Definition
import Mondo.Response.Answer

data PathReason = Unconditional | ConditionMet | ConditionNotMet
  deriving stock (Eq, Show)

instance CanonicalTypeName PathReason where
  canonicalTypeName _ = "mondo.ResponsePathReason.v1"

pathReasonText :: PathReason -> Text
pathReasonText Unconditional = "unconditional"
pathReasonText ConditionMet = "condition_met"
pathReasonText ConditionNotMet = "condition_not_met"

instance ToJSON PathReason where
  toJSON = toJSON . pathReasonText

instance FromJSON PathReason where
  parseJSON = withText "PathReason" $ \case
    "unconditional" -> pure Unconditional
    "condition_met" -> pure ConditionMet
    "condition_not_met" -> pure ConditionNotMet
    _ -> fail "Invalid path reason."

data PathStep = PathStep
  { questionId :: !QuestionId,
    asked :: !Bool,
    reason :: !PathReason
  }
  deriving stock (Eq, Show)

instance CanonicalTypeName PathStep where
  canonicalTypeName _ = "mondo.ResponsePathStep.v1"

instance ToJSON PathStep where
  toJSON step = object ["question" .= questionIdText step.questionId, "asked" .= step.asked, "reason" .= step.reason]

instance FromJSON PathStep where
  parseJSON = withObject "PathStep" $ \payload -> do
    identifier <- payload .: "question" >>= either (const (fail "Invalid question identifier.")) pure . parseQuestionId
    PathStep identifier <$> payload .: "asked" <*> payload .: "reason"

newtype Path = Path {steps :: [PathStep]}
  deriving stock (Eq, Show)
  deriving newtype (FromJSON, ToJSON)

instance CanonicalTypeName Path where
  canonicalTypeName _ = "mondo.StoredResponsePath.v1"

data AnswerMark = Given !Answer | Blank
  deriving stock (Eq, Show)

type AnswerBook = Map QuestionId AnswerMark

data AnswerEdit = Enter !Answer | LeaveBlank | Clear
  deriving stock (Eq, Show)

data PatchEntry = PatchEntry
  { questionId :: !QuestionId,
    edit :: !AnswerEdit
  }
  deriving stock (Eq, Show)

instance ToJSON PatchEntry where
  toJSON entry =
    object $
      ("question" .= questionIdText entry.questionId) : case entry.edit of
        Enter answer -> ["answer" .= answer]
        LeaveBlank -> ["blank" .= True]
        Clear -> ["clear" .= True]

instance FromJSON PatchEntry where
  parseJSON = withObject "PatchEntry" $ \payload -> do
    identifier <- payload .: "question" >>= either (const (fail "Invalid question identifier.")) pure . parseQuestionId
    answer <- payload .:? "answer"
    blank <- payload .:? "blank"
    clear <- payload .:? "clear"
    case (answer, blank, clear) of
      (Just value, Nothing, Nothing) -> pure (PatchEntry identifier (Enter value))
      (Nothing, Just True, Nothing) -> pure (PatchEntry identifier LeaveBlank)
      (Nothing, Nothing, Just True) -> pure (PatchEntry identifier Clear)
      _ -> fail "Provide one answer, blank or clear edit."

newtype AnswerPatch = AnswerPatch {entries :: [PatchEntry]}
  deriving stock (Eq, Show)
  deriving newtype (FromJSON, ToJSON)

computePath :: ValidDefinition -> Map QuestionId Answer -> Path
computePath valid answers = Path (snd (mapAccumL step Map.empty (validatedDefinition valid).questions))
  where
    step known question =
      let identifier = question.questionId
          reason = case question.rule of
            Nothing -> Unconditional
            Just (Conditional test)
              | evaluateCondition known test -> ConditionMet
              | otherwise -> ConditionNotMet
          asked = reason /= ConditionNotMet
          visible = case Map.lookup identifier answers of
            Just answer | asked -> Map.insert identifier (answerValue answer) known
            _ -> known
       in (visible, PathStep identifier asked reason)

nextQuestion :: Path -> AnswerBook -> Maybe QuestionId
nextQuestion path known =
  (.questionId) <$> find (\step -> step.asked && Map.notMember step.questionId known) path.steps

visibleAnswers :: AnswerBook -> Map QuestionId Answer
visibleAnswers = Map.mapMaybe $ \case
  Given value -> Just value
  Blank -> Nothing

submissionProblems :: Limits -> ValidDefinition -> AnswerBook -> [AnswerProblem]
submissionProblems limits valid known =
  concatMap check (validatedDefinition valid).questions
  where
    answers = visibleAnswers known
    asked = askedQuestions (computePath valid answers)
    check question
      | Set.notMember question.questionId asked = []
      | otherwise = case Map.lookup question.questionId answers of
          Nothing | question.required -> [AnswerProblem question.questionId "answer_required"]
          Just answer -> either pure (const []) (validateAnswer limits question answer)
          _ -> []

applyPatch :: AnswerBook -> AnswerPatch -> AnswerBook
applyPatch known patch = foldl' apply known patch.entries
  where
    apply answers entry = case entry.edit of
      Enter answer -> Map.insert entry.questionId (Given answer) answers
      LeaveBlank -> Map.insert entry.questionId Blank answers
      Clear -> Map.delete entry.questionId answers

normalizePatch :: Limits -> ValidDefinition -> AnswerBook -> AnswerPatch -> Either (NonEmpty AnswerProblem) AnswerPatch
normalizePatch limits valid current submitted =
  case problems of
    first : rest -> Left (first :| rest)
    [] -> Right (AnswerPatch (concatMap normalized questions))
  where
    questions = (validatedDefinition valid).questions
    questionById = Map.fromList [(question.questionId, question) | question <- questions]
    grouped = Map.fromListWith (<>) [(entry.questionId, entry.edit :| []) | entry <- submitted.entries]
    explicit = Map.map (\(first :| _) -> first) grouped
    candidate = applyPatch current submitted
    asked = askedQuestions (computePath valid (visibleAnswers candidate))

    problems = concatMap check (Map.toAscList grouped)
    check (identifier, edit :| others)
      | not (null others) = [AnswerProblem identifier "answer_duplicate_question"]
      | otherwise = case Map.lookup identifier questionById of
          Nothing -> [AnswerProblem identifier "unknown_question"]
          Just question -> case edit of
            Clear -> []
            _ | Set.notMember identifier asked -> [AnswerProblem identifier "answer_question_skipped"]
            Enter value -> either pure (const []) (validateAnswer limits question value)
            LeaveBlank | question.required -> [AnswerProblem identifier "answer_required"]
            LeaveBlank -> []

    normalized question
      | Set.notMember identifier asked && Map.member identifier current = [PatchEntry identifier Clear]
      | otherwise = maybe [] (pure . PatchEntry identifier) (Map.lookup identifier explicit)
      where
        identifier = question.questionId

-- | Check a visitor's whole submission in one step. A single page shows every
-- question, so an answer to a question the path skips is dropped, never
-- stored and never refused. Every other problem is reported together.
normalizeSubmission :: Limits -> ValidDefinition -> AnswerPatch -> Either (NonEmpty AnswerProblem) (AnswerPatch, Path)
normalizeSubmission limits valid submitted =
  case structural <> answerProblems of
    first : rest -> Left (first :| rest)
    [] -> Right (AnswerPatch [PatchEntry question.questionId (Enter answer) | question <- questions, Just answer <- [Map.lookup question.questionId kept]], path)
  where
    questions = (validatedDefinition valid).questions
    questionById = Map.fromList [(question.questionId, question) | question <- questions]
    grouped = Map.fromListWith (<>) [(entry.questionId, entry.edit :| []) | entry <- submitted.entries]
    structural = concatMap check (Map.toAscList grouped)
    check (identifier, edit :| others)
      | not (null others) = [AnswerProblem identifier "answer_duplicate_question"]
      | Map.notMember identifier questionById = [AnswerProblem identifier "unknown_question"]
      | otherwise = case edit of
          Enter _ -> []
          _ -> [AnswerProblem identifier "answer_expected"]
    given = Map.fromList [(entry.questionId, answer) | entry <- submitted.entries, Enter answer <- [entry.edit]]
    -- The path reads only answers to asked questions, so a skipped answer
    -- never decides a later condition.
    path = computePath valid given
    asked = askedQuestions path
    kept = Map.restrictKeys given asked
    answerProblems
      | not (null structural) = []
      | otherwise = concatMap answerCheck questions
    answerCheck question
      | Set.notMember question.questionId asked = []
      | otherwise = case Map.lookup question.questionId kept of
          Nothing | question.required -> [AnswerProblem question.questionId "answer_required"]
          Nothing -> []
          Just answer -> either pure (const []) (validateAnswer limits question answer)

askedQuestions :: Path -> Set.Set QuestionId
askedQuestions path = Set.fromList [step.questionId | step <- path.steps, step.asked]
