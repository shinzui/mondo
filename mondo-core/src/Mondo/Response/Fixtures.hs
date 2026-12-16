module Mondo.Response.Fixtures (answerPatchFixtures, pathReasonFixtures, pathStepFixtures, pathFixtures) where

import Data.List.NonEmpty (NonEmpty (..))
import Data.Text (Text)
import Keiro.Codec.Structural (FixtureCases (..))
import Mondo.Instrument.Definition (QuestionId, parseQuestionId)
import Mondo.Response.Answer
import Mondo.Response.Path

answerPatchFixtures :: FixtureCases AnswerPatch
answerPatchFixtures =
  FixtureCases
    ( ("answer, blank and clear", AnswerPatch [PatchEntry first (Enter (ScaleAnswer 4)), PatchEntry second LeaveBlank, PatchEntry third Clear])
        :| [("Unicode text and decimal", AnswerPatch [PatchEntry first (Enter (TextAnswer "応答")), PatchEntry second (Enter (NumberAnswer 3.5))])]
    )

first, second, third :: QuestionId
first = fixtureQuestion "question_01h455vb4pex5vsknk084sn021"
second = fixtureQuestion "question_01h455vb4pex5vsknk084sn022"
third = fixtureQuestion "question_01h455vb4pex5vsknk084sn023"

fixtureQuestion :: Text -> QuestionId
fixtureQuestion = either (error . show) id . parseQuestionId

pathReasonFixtures :: FixtureCases PathReason
pathReasonFixtures = FixtureCases (("unconditional", Unconditional) :| [("condition met", ConditionMet), ("condition not met", ConditionNotMet)])

pathStepFixtures :: FixtureCases PathStep
pathStepFixtures = FixtureCases (("asked", PathStep first True Unconditional) :| [("skipped", PathStep second False ConditionNotMet)])

pathFixtures :: FixtureCases Path
pathFixtures =
  FixtureCases (("all reasons", Path [PathStep first True Unconditional, PathStep second False ConditionNotMet, PathStep third True ConditionMet]) :| [("empty", Path [])])
