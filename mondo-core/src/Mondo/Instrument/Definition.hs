module Mondo.Instrument.Definition
  ( Definition (..),
    Question (..),
    Section (..),
    definitionSections,
    maximumSectionTitleLength,
    QuestionId,
    parseQuestionId,
    questionIdText,
    AnswerDomain (..),
    TextFormat (..),
    Option (..),
    BranchRule (..),
    Condition (..),
    DefinitionProblem (..),
    ValidDefinition,
    validatedDefinition,
    validateDefinition,
    isClosedDomain,
    sameAnswerDomain,
    evaluateCondition,
  )
where

import Data.Aeson (FromJSON (..), ToJSON (..), Value (..), object, withObject, withText, (.:), (.:?), (.=))
import Data.Aeson.Types (Pair, Parser, parseMaybe)
import Data.List.NonEmpty (NonEmpty)
import Data.List.NonEmpty qualified as NonEmpty
import Data.Map.Strict (Map)
import Data.Map.Strict qualified as Map
import Data.Scientific (Scientific)
import Data.Set qualified as Set
import Data.Text (Text)
import Data.Text qualified as Text
import Data.Time (Day)
import Mondo.App.Settings (Limits (..))
import Mondo.Generated.Nominals (IdentityPolicy (..), QuestionId, parseQuestionId, questionIdText)

data Definition = Definition
  { questions :: ![Question],
    consentText :: !Text
  }
  deriving stock (Eq, Show)

data Question = Question
  { questionId :: !QuestionId,
    prompt :: !Text,
    domain :: !AnswerDomain,
    required :: !Bool,
    rule :: !(Maybe BranchRule),
    section :: !(Maybe Section)
  }
  deriving stock (Eq, Show)

newtype Section = Section {title :: Maybe Text}
  deriving stock (Eq, Show)

data AnswerDomain
  = YesNo
  | SingleChoice ![Option]
  | MultipleChoice ![Option] !Int !Int
  | Scale !Int !Int !Text !Text
  | NumberRange !Scientific !Scientific
  | DateRange !Day !Day
  | FreeText !Int
  | FormattedText !TextFormat
  deriving stock (Eq, Show)

data TextFormat = Email | Url | Telephone
  deriving stock (Eq, Show)

data Option = Option
  { key :: !Text,
    label :: !Text
  }
  deriving stock (Eq, Show)

newtype BranchRule = Conditional Condition
  deriving stock (Eq, Show)

data Condition
  = All ![Condition]
  | Any ![Condition]
  | Not !Condition
  | Equals !QuestionId !Value
  | Includes !QuestionId !Text
  | AtLeast !QuestionId !Value
  | AtMost !QuestionId !Value
  | Answered !QuestionId
  deriving stock (Eq, Show)

data DefinitionProblem = DefinitionProblem
  { questionId :: !(Maybe QuestionId),
    code :: !Text
  }
  deriving stock (Eq, Show)

newtype ValidDefinition = ValidDefinition Definition
  deriving stock (Eq, Show)

validatedDefinition :: ValidDefinition -> Definition
validatedDefinition (ValidDefinition value) = value

instance ToJSON Definition where
  toJSON value = object ["questions" .= value.questions, "consentText" .= value.consentText]

instance FromJSON Definition where
  parseJSON = withObject "Definition" $ \value -> Definition <$> value .: "questions" <*> value .: "consentText"

instance ToJSON Question where
  toJSON value =
    object $
      [ "id" .= questionIdText value.questionId,
        "prompt" .= value.prompt,
        "domain" .= value.domain,
        "required" .= value.required
      ]
        <> ["rule" .= rule | Just rule <- [value.rule]]
        <> ["section" .= section | Just section <- [value.section]]

instance FromJSON Question where
  parseJSON = withObject "Question" $ \value ->
    Question
      <$> (value .: "id" >>= decodeQuestionId)
      <*> value .: "prompt"
      <*> value .: "domain"
      <*> value .: "required"
      <*> value .:? "rule"
      <*> value .:? "section"

instance ToJSON Section where
  toJSON section = object ["title" .= title | Just title <- [section.title]]

instance FromJSON Section where
  parseJSON = withObject "Section" $ \section -> Section <$> section .:? "title"

maximumSectionTitleLength :: Int
maximumSectionTitleLength = 200

-- | Group consecutive questions. A mark starts a new section at its question.
definitionSections :: Definition -> [(Maybe Text, [Question])]
definitionSections = group . (.questions)
  where
    marked question = case question.section of
      Just _ -> True
      Nothing -> False
    group [] = []
    group (first : rest) =
      let (continued, next) = break marked rest
       in (first.section >>= (.title), first : continued) : group next

decodeQuestionId :: Text -> Parser QuestionId
decodeQuestionId = either (const (fail "Invalid question identifier.")) pure . parseQuestionId

instance ToJSON Option where
  toJSON value = object ["key" .= value.key, "label" .= value.label]

instance FromJSON Option where
  parseJSON = withObject "Option" $ \value -> Option <$> value .: "key" <*> value .: "label"

instance ToJSON AnswerDomain where
  toJSON = \case
    YesNo -> tagged "yesNo" []
    SingleChoice options -> tagged "singleChoice" ["options" .= options]
    MultipleChoice options low high -> tagged "multipleChoice" ["options" .= options, "minSelected" .= low, "maxSelected" .= high]
    Scale low high lowLabel highLabel -> tagged "scale" ["low" .= low, "high" .= high, "lowLabel" .= lowLabel, "highLabel" .= highLabel]
    NumberRange low high -> tagged "number" ["low" .= low, "high" .= high]
    DateRange low high -> tagged "date" ["low" .= low, "high" .= high]
    FreeText maximumLength -> tagged "text" ["maxLength" .= maximumLength]
    FormattedText format -> tagged "formattedText" ["format" .= format]

instance FromJSON AnswerDomain where
  parseJSON = withObject "AnswerDomain" $ \value -> do
    kind <- value .: "kind"
    case (kind :: Text) of
      "yesNo" -> pure YesNo
      "singleChoice" -> SingleChoice <$> value .: "options"
      "multipleChoice" -> MultipleChoice <$> value .: "options" <*> value .: "minSelected" <*> value .: "maxSelected"
      "scale" -> Scale <$> value .: "low" <*> value .: "high" <*> value .: "lowLabel" <*> value .: "highLabel"
      "number" -> NumberRange <$> value .: "low" <*> value .: "high"
      "date" -> DateRange <$> value .: "low" <*> value .: "high"
      "text" -> FreeText <$> value .: "maxLength"
      "formattedText" -> FormattedText <$> value .: "format"
      _ -> fail "Unknown answer domain."

instance ToJSON TextFormat where
  toJSON =
    String . \case
      Email -> "email"
      Url -> "url"
      Telephone -> "telephone"

instance FromJSON TextFormat where
  parseJSON = withText "TextFormat" $ \case
    "email" -> pure Email
    "url" -> pure Url
    "telephone" -> pure Telephone
    _ -> fail "Unknown text format."

instance ToJSON BranchRule where
  toJSON (Conditional condition) = tagged "condition" ["when" .= condition]

instance FromJSON BranchRule where
  parseJSON = withObject "BranchRule" $ \value -> do
    kind <- value .: "kind"
    case (kind :: Text) of
      "condition" -> Conditional <$> value .: "when"
      _ -> fail "Unknown branch rule."

instance ToJSON Condition where
  toJSON = \case
    All conditions -> tagged "all" ["conditions" .= conditions]
    Any conditions -> tagged "any" ["conditions" .= conditions]
    Not condition -> tagged "not" ["condition" .= condition]
    Equals question value -> test "equals" question ["value" .= value]
    Includes question key -> test "includes" question ["option" .= key]
    AtLeast question value -> test "atLeast" question ["value" .= value]
    AtMost question value -> test "atMost" question ["value" .= value]
    Answered question -> test "answered" question []
    where
      test kind question fields = tagged kind (("question" .= questionIdText question) : fields)

instance FromJSON Condition where
  parseJSON = withObject "Condition" $ \value -> do
    let question = value .: "question" >>= decodeQuestionId
    kind <- value .: "kind"
    case (kind :: Text) of
      "all" -> All <$> value .: "conditions"
      "any" -> Any <$> value .: "conditions"
      "not" -> Not <$> value .: "condition"
      "equals" -> Equals <$> question <*> value .: "value"
      "includes" -> Includes <$> question <*> value .: "option"
      "atLeast" -> AtLeast <$> question <*> value .: "value"
      "atMost" -> AtMost <$> question <*> value .: "value"
      "answered" -> Answered <$> question
      _ -> fail "Unknown condition."

instance ToJSON DefinitionProblem where
  toJSON problem = object ["questionId" .= fmap questionIdText problem.questionId, "code" .= problem.code]

tagged :: Text -> [Pair] -> Value
tagged kind fields = object (("kind" .= kind) : fields)

validateDefinition :: Limits -> IdentityPolicy -> Definition -> Either (NonEmpty DefinitionProblem) ValidDefinition
validateDefinition limits policy definition =
  case NonEmpty.nonEmpty problems of
    Nothing -> Right (ValidDefinition definition)
    Just failures -> Left failures
  where
    problems =
      [DefinitionProblem Nothing "questions_required" | null definition.questions]
        <> [DefinitionProblem Nothing "too_many_questions" | length definition.questions > limits.questions]
        <> [DefinitionProblem Nothing "consent_required" | blank definition.consentText]
        <> validateQuestions Map.empty definition.questions

    validateQuestions _ [] = []
    validateQuestions previous (question : rest) =
      let problem = DefinitionProblem (Just question.questionId)
          ruleProblems = case question.rule of
            Nothing -> []
            Just (Conditional condition) -> conditionProblems previous condition
       in map
            problem
            ( ["duplicate_question" | Map.member question.questionId previous]
                <> ["prompt_required" | blank question.prompt]
                <> ["section_title_required" | Just title <- [question.section >>= (.title)], blank title]
                <> ["section_title_too_long" | Just title <- [question.section >>= (.title)], Text.length title > maximumSectionTitleLength]
                <> domainProblems limits policy question.domain
                <> ruleProblems
            )
            <> validateQuestions (Map.insert question.questionId question.domain previous) rest

blank :: Text -> Bool
blank = Text.null . Text.strip

domainProblems :: Limits -> IdentityPolicy -> AnswerDomain -> [Text]
domainProblems limits policy = \case
  YesNo -> []
  SingleChoice options -> checkOptions options
  MultipleChoice options low high ->
    checkOptions options <> ["invalid_selection_bounds" | low < 0 || low > high || high > length options]
  Scale low high first lastLabel ->
    ["invalid_scale_bounds" | low >= high] <> ["scale_labels_required" | blank first || blank lastLabel]
  NumberRange low high -> ["invalid_number_bounds" | low > high]
  DateRange low high -> ["invalid_date_bounds" | low > high]
  FreeText size -> ["invalid_text_length" | size <= 0 || size > limits.textAnswerCharacters]
  FormattedText _ -> ["anonymous_formatted_text" | policy == Anonymous]
  where
    checkOptions options =
      ["options_required" | null options]
        <> ["too_many_options" | length options > limits.options]
        <> ["duplicate_option" | Set.size (optionKeys options) /= length options]
        <> ["option_key_required" | any (blank . (.key)) options]
        <> ["option_label_required" | any (blank . (.label)) options]

optionKeys :: [Option] -> Set.Set Text
optionKeys = Set.fromList . map (.key)

sameAnswerDomain :: AnswerDomain -> AnswerDomain -> Bool
sameAnswerDomain (SingleChoice options) (SingleChoice other) = optionKeys options == optionKeys other
sameAnswerDomain (MultipleChoice options low high) (MultipleChoice other nextLow nextHigh) =
  low == nextLow && high == nextHigh && optionKeys options == optionKeys other
sameAnswerDomain domain other = domain == other

isClosedDomain :: AnswerDomain -> Bool
isClosedDomain = \case
  FreeText _ -> False
  FormattedText _ -> False
  _ -> True

conditionProblems :: Map QuestionId AnswerDomain -> Condition -> [Text]
conditionProblems earlier = \case
  All conditions -> group conditions
  Any conditions -> group conditions
  Not condition -> conditionProblems earlier condition
  Equals question value -> check question (acceptsValue value)
  Includes question key -> check question $ \case
    MultipleChoice options _ _ -> Set.member key (optionKeys options)
    _ -> False
  AtLeast question value -> check question (orderedValue value)
  AtMost question value -> check question (orderedValue value)
  Answered question -> check question (const True)
  where
    group conditions = ["empty_condition" | null conditions] <> concatMap (conditionProblems earlier) conditions
    check question fits = case Map.lookup question earlier of
      Nothing -> ["condition_requires_earlier_question"]
      Just domain -> ["condition_requires_matching_closed_domain" | not (isClosedDomain domain && fits domain)]

orderedValue :: Value -> AnswerDomain -> Bool
orderedValue value domain = case domain of
  Scale {} -> acceptsValue value domain
  NumberRange {} -> acceptsValue value domain
  DateRange {} -> acceptsValue value domain
  _ -> False

acceptsValue :: Value -> AnswerDomain -> Bool
acceptsValue value = \case
  YesNo -> maybe False (const True) (parseMaybe (parseJSON @Bool) value)
  SingleChoice options -> maybe False (`Set.member` optionKeys options) (parseMaybe parseJSON value)
  MultipleChoice options low high ->
    case parseMaybe (parseJSON @[Text]) value of
      Nothing -> False
      Just keys ->
        let unique = Set.fromList keys
            count = length keys
         in low <= count && count <= high && Set.size unique == count && unique `Set.isSubsetOf` optionKeys options
  Scale low high _ _ -> within low high
  NumberRange low high -> within low high
  DateRange low high -> within low high
  _ -> False
  where
    within :: (FromJSON a, Ord a) => a -> a -> Bool
    within low high = maybe False (\candidate -> low <= candidate && candidate <= high) (parseMaybe parseJSON value)

-- Input is the set of answers on the path already computed for this revision.
evaluateCondition :: Map QuestionId Value -> Condition -> Bool
evaluateCondition answers = \case
  All conditions -> all (evaluateCondition answers) conditions
  Any conditions -> any (evaluateCondition answers) conditions
  Not condition -> not (evaluateCondition answers condition)
  Equals question expected -> withAnswer question (equalAnswer expected)
  Includes question key -> withAnswer question (maybe False (elem key) . parseMaybe (parseJSON @[Text]))
  AtLeast question expected -> withAnswer question (compareAnswer (>= EQ) expected)
  AtMost question expected -> withAnswer question (compareAnswer (<= EQ) expected)
  Answered question -> withAnswer question (const True)
  where
    withAnswer question test = maybe False test (Map.lookup question answers)
    equalAnswer expected actual =
      case (parseMaybe (parseJSON @[Text]) expected, parseMaybe (parseJSON @[Text]) actual) of
        (Just left, Just right) -> Set.fromList left == Set.fromList right
        _ -> expected == actual
    compareAnswer test expected actual = case (expected, actual) of
      (Number bound, Number answer) -> test (compare answer bound)
      (String _, String _) ->
        case (parseMaybe (parseJSON @Day) expected, parseMaybe (parseJSON @Day) actual) of
          (Just bound, Just answer) -> test (compare answer bound)
          _ -> False
      _ -> False
