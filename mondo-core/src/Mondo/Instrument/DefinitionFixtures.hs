module Mondo.Instrument.DefinitionFixtures (definitionFixtures, representativeDefinition) where

import Data.Aeson (Value (..))
import Data.List.NonEmpty (NonEmpty (..))
import Data.Text qualified as Text
import Data.Time (fromGregorian)
import Keiro.Codec.Structural (FixtureCases (..))
import Mondo.Instrument.Definition

definitionFixtures :: FixtureCases Definition
definitionFixtures =
  FixtureCases
    ( ("eight answer domains and nested conditions", representativeDefinition)
        :| [("unsaved content", Definition [] ""), ("titled and untitled section marks", sectionedDefinition)]
    )

sectionedDefinition :: Definition
sectionedDefinition =
  representativeDefinition
    { questions =
        [ question {section = mark index}
        | (index, question) <- zip [0 :: Int ..] representativeDefinition.questions
        ]
    }
  where
    mark 2 = Just (Section (Just "About your work"))
    mark 5 = Just (Section Nothing)
    mark _ = Nothing

representativeDefinition :: Definition
representativeDefinition =
  Definition
    [ question 1 "Do you use Mondo?" YesNo Nothing,
      question 2 "Which tool do you use most?" (SingleChoice tools) Nothing,
      question 3 "Which tools have you tried?" (MultipleChoice tools 0 2) Nothing,
      question 4 "How easy was setup?" (Scale 1 5 "Difficult" "Easy") Nothing,
      question 5 "How many hours did it take?" (NumberRange 0 40.5) Nothing,
      question 6 "When did you first start?" (DateRange (fromGregorian 2025 1 1) (fromGregorian 2026 12 31)) Nothing,
      question 7 "What should we improve?" (FreeText 2000) (Just (Conditional followUp)),
      question 8 "How can we follow up?" (FormattedText Email) Nothing
    ]
    "The team reads these answers."
  where
    tools = [Option "web" "Web", Option "cli" "Command line"]
    question index prompt domain rule = Question (sampleId index) prompt domain True rule Nothing
    followUp =
      All
        [ Equals (sampleId 1) (Bool True),
          Any [Includes (sampleId 3) "cli", AtLeast (sampleId 4) (Number 2)],
          Not (AtMost (sampleId 5) (Number 0)),
          Answered (sampleId 6)
        ]

sampleId :: Int -> QuestionId
sampleId index =
  either (error . Text.unpack) id (parseQuestionId ("question_01h455vb4pex5vsknk084sn02" <> Text.pack (show index)))
