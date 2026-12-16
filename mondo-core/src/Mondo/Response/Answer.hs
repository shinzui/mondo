module Mondo.Response.Answer
  ( Answer (..),
    AnswerProblem (..),
    answerValue,
    validateAnswer,
  )
where

import Data.Aeson (FromJSON (..), ToJSON (..), Value, object, withObject, (.:), (.=))
import Data.Char (isAscii, isDigit, isSpace, toLower)
import Data.Scientific (Scientific)
import Data.Set (Set)
import Data.Set qualified as Set
import Data.Text (Text)
import Data.Text qualified as Text
import Data.Time (Day)
import Mondo.App.Settings (Limits (..))
import Mondo.Instrument.Definition (AnswerDomain (..), Option (..), Question (..), QuestionId, TextFormat (..), questionIdText)
import Network.URI (URI (..), URIAuth (..), parseURI)

data Answer
  = BooleanAnswer !Bool
  | OptionAnswer !Text
  | OptionsAnswer !(Set Text)
  | ScaleAnswer !Int
  | NumberAnswer !Scientific
  | DateAnswer !Day
  | TextAnswer !Text
  deriving stock (Eq)

instance Show Answer where
  show value = "Answer(" <> Text.unpack (answerKind value) <> ") <redacted>"

data AnswerProblem = AnswerProblem
  { questionId :: !QuestionId,
    code :: !Text
  }
  deriving stock (Eq, Show)

instance ToJSON AnswerProblem where
  toJSON problem = object ["questionId" .= questionIdText problem.questionId, "code" .= problem.code]

answerKind :: Answer -> Text
answerKind = \case
  BooleanAnswer _ -> "boolean"
  OptionAnswer _ -> "option"
  OptionsAnswer _ -> "options"
  ScaleAnswer _ -> "scale"
  NumberAnswer _ -> "number"
  DateAnswer _ -> "date"
  TextAnswer _ -> "text"

answerValue :: Answer -> Value
answerValue = \case
  BooleanAnswer value -> toJSON value
  OptionAnswer value -> toJSON value
  OptionsAnswer values -> toJSON (Set.toAscList values)
  ScaleAnswer value -> toJSON value
  NumberAnswer value -> toJSON value
  DateAnswer value -> toJSON value
  TextAnswer value -> toJSON value

instance ToJSON Answer where
  toJSON value = object ["kind" .= answerKind value, "value" .= answerValue value]

instance FromJSON Answer where
  parseJSON = withObject "Answer" $ \payload -> do
    kind <- payload .: "kind"
    case (kind :: Text) of
      "boolean" -> BooleanAnswer <$> payload .: "value"
      "option" -> OptionAnswer <$> payload .: "value"
      "options" -> do
        values <- payload .: "value"
        let unique = Set.fromList values
        if length values == Set.size unique
          then pure (OptionsAnswer unique)
          else fail "Each option key may appear once."
      "scale" -> ScaleAnswer <$> payload .: "value"
      "number" -> NumberAnswer <$> payload .: "value"
      "date" -> DateAnswer <$> payload .: "value"
      "text" -> TextAnswer <$> payload .: "value"
      _ -> fail "Invalid answer kind."

validateAnswer :: Limits -> Question -> Answer -> Either AnswerProblem ()
validateAnswer limits question answer = case (question.domain, answer) of
  (YesNo, BooleanAnswer _) -> Right ()
  (SingleChoice options, OptionAnswer selected) ->
    require "answer_unknown_option" (selected `Set.member` optionKeys options)
  (MultipleChoice options low high, OptionsAnswer selected) -> do
    require "answer_unknown_option" (selected `Set.isSubsetOf` optionKeys options)
    between low high (Set.size selected)
  (Scale low high _ _, ScaleAnswer selected) -> between low high selected
  (NumberRange low high, NumberAnswer selected) -> between low high selected
  (DateRange start end, DateAnswer selected) -> between start end selected
  (FreeText maxLength, TextAnswer value) ->
    require "answer_out_of_bounds" (Text.length value <= min maxLength limits.textAnswerCharacters)
  (FormattedText format, TextAnswer value) -> do
    require "answer_out_of_bounds" (Text.length value <= limits.textAnswerCharacters)
    require "answer_bad_format" (validTextFormat format value)
  _ -> Left (AnswerProblem question.questionId "answer_wrong_kind")
  where
    require code passes
      | passes = Right ()
      | otherwise = Left (AnswerProblem question.questionId code)

    between :: (Ord value) => value -> value -> value -> Either AnswerProblem ()
    between low high value = require "answer_out_of_bounds" (low <= value && value <= high)

    optionKeys = Set.fromList . map (.key)

validTextFormat :: TextFormat -> Text -> Bool
validTextFormat Email raw =
  Text.length raw <= 254
    && Text.all (not . isSpace) raw
    && case Text.splitOn "@" raw of
      [local, domain] -> not (Text.null local) && Text.any (== '.') domain
      _ -> False
validTextFormat Url raw =
  case parseURI (Text.unpack raw) of
    Just uri ->
      map toLower uri.uriScheme `elem` ["http:", "https:"]
        && maybe False (not . null . uriRegName) uri.uriAuthority
    Nothing -> False
validTextFormat Telephone raw =
  case Text.uncons (Text.filter (`notElem` (" -()" :: String)) raw) of
    Just ('+', digits) ->
      Text.length digits >= 8 && Text.length digits <= 15 && Text.all (\digit -> isAscii digit && isDigit digit) digits
    _ -> False
