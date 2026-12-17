-- | A form-encoded submission, read in two steps. The envelope holds the
-- reserved fields that the automation check reads before anything else; the
-- remaining fields are converted per question, so that a value that cannot
-- be read for its domain never hides another question's problem.
--
-- Conversion only reads the shape of a value. Bounds, options and formats
-- are the core's to check, as for a JSON submission.
module Mondo.Public.FormBody
  ( parseFormPairs,
    renderFormPairs,
    Envelope (..),
    splitEnvelope,
    reservedNames,
    tokenField,
    revisionField,
    workField,
    keyField,
    FieldResult (..),
    Decoded (..),
    decodeFormBody,
    decodedPatch,
    conversionProblems,
    answerFormValues,
  )
where

import Data.Attoparsec.Text qualified as Parse
import Data.ByteString (ByteString)
import Data.ByteString qualified as Bytes
import Data.Char (isDigit)
import Data.List (sortOn)
import Data.Map.Strict (Map)
import Data.Map.Strict qualified as Map
import Data.Maybe (isNothing)
import Data.Scientific (Scientific)
import Data.Set qualified as Set
import Data.Text (Text)
import Data.Text qualified as Text
import Data.Text.Encoding qualified as Text
import Data.Time (Day)
import Data.Time.Format.ISO8601 (iso8601ParseM, iso8601Show)
import Mondo.Instrument.Definition (AnswerDomain (..), Definition (..), Question (..), QuestionId, questionIdText)
import Mondo.Public.Automation (decoyFieldName)
import Mondo.Response.Answer (Answer (..), AnswerProblem (..))
import Mondo.Response.Path (AnswerEdit (..), AnswerPatch (..), PatchEntry (..))
import Network.HTTP.Types.URI (urlDecode, urlEncode)
import Text.Read (readMaybe)

-- | The names and values of a form-encoded body, in order. 'Nothing' when
-- the body is not valid UTF-8 once decoded.
parseFormPairs :: ByteString -> Maybe [(Text, Text)]
parseFormPairs body
  | Bytes.null body = Just []
  | otherwise = traverse pair (filter (not . Bytes.null) (Bytes.split 38 body))
  where
    pair part =
      let (name, rest) = Bytes.break (== 61) part
       in (,) <$> decode name <*> decode (Bytes.drop 1 rest)
    decode = either (const Nothing) Just . Text.decodeUtf8' . urlDecode True

-- | Encode names and values as a browser does; the inverse of
-- 'parseFormPairs'.
renderFormPairs :: [(Text, Text)] -> ByteString
renderFormPairs pairs = Bytes.intercalate "&" [encode name <> "=" <> encode value | (name, value) <- pairs]
  where
    encode = urlEncode True . Text.encodeUtf8

tokenField, revisionField, workField, keyField :: Text
tokenField = "mondo_token"
revisionField = "mondo_revision"
workField = "mondo_work"
keyField = "mondo_key"

-- | Names that are never a question. Question identifiers begin with
-- @question_@, so the two sets cannot meet.
reservedNames :: [Text]
reservedNames = [tokenField, revisionField, workField, keyField, decoyFieldName]

-- | The reserved fields, each at most once, and every other field in order.
data Envelope = Envelope
  { token :: !(Maybe Text),
    revision :: !(Maybe Text),
    work :: !(Maybe Text),
    key :: !(Maybe Text),
    decoy :: !(Maybe Text),
    fields :: ![(Text, Text)]
  }
  deriving stock (Eq, Show)

-- | 'Nothing' when a reserved field is repeated.
splitEnvelope :: [(Text, Text)] -> Maybe Envelope
splitEnvelope pairs
  | any (\name -> length (lookupAll name) > 1) reservedNames = Nothing
  | otherwise =
      Just
        Envelope
          { token = present tokenField,
            revision = present revisionField,
            work = present workField,
            key = present keyField,
            decoy = single decoyFieldName,
            fields = [(name, value) | (name, value) <- pairs, name `notElem` reservedNames]
          }
  where
    lookupAll name = [value | (field, value) <- pairs, field == name]
    single name = case lookupAll name of
      [value] -> Just value
      _ -> Nothing
    -- An empty credential is no credential.
    present name = case Text.strip <$> single name of
      Just value | not (Text.null value) -> Just value
      _ -> Nothing

data FieldResult = NoAnswer | Converted !Answer | Unreadable
  deriving stock (Eq, Show)

-- | The per-question results, whether any field named no question, and the
-- values as entered, kept only to put them back into the form's controls.
data Decoded = Decoded
  { results :: !(Map QuestionId FieldResult),
    unknownField :: !Bool,
    entered :: !(Map QuestionId [Text])
  }
  deriving stock (Eq, Show)

decodeFormBody :: Definition -> [(Text, Text)] -> Decoded
decodeFormBody definition fields =
  Decoded
    { results = Map.fromList [(question.questionId, convert question (valuesOf question)) | question <- definition.questions],
      unknownField = any (isNothing . (`Map.lookup` byName) . fst) fields,
      entered = Map.fromList [(question.questionId, values) | question <- definition.questions, let values = valuesOf question, not (null values)]
    }
  where
    byName = Map.fromList [(questionIdText question.questionId, question) | question <- definition.questions]
    valuesOf question = [value | (name, value) <- fields, name == questionIdText question.questionId]

-- | Convert the values sent for one question. A value that is empty after
-- trimming is no answer.
convert :: Question -> [Text] -> FieldResult
convert question raw = case question.domain of
  MultipleChoice {}
    | null chosen -> NoAnswer
    | Set.size (Set.fromList chosen) /= length chosen -> Unreadable
    | otherwise -> Converted (OptionsAnswer (Set.fromList chosen))
  domain -> case raw of
    [] -> NoAnswer
    [value]
      | Text.null (Text.strip value) -> NoAnswer
      | otherwise -> maybe Unreadable Converted (one domain value)
    _ -> Unreadable
  where
    chosen = filter (not . Text.null) (map Text.strip raw)
    one domain value = case domain of
      YesNo -> case Text.strip value of
        "yes" -> Just (BooleanAnswer True)
        "no" -> Just (BooleanAnswer False)
        _ -> Nothing
      SingleChoice _ -> Just (OptionAnswer (Text.strip value))
      Scale {} -> ScaleAnswer <$> integer (Text.strip value)
      NumberRange _ _ -> NumberAnswer <$> decimal (Text.strip value)
      DateRange _ _ -> DateAnswer <$> date (Text.strip value)
      -- A browser sends a line break as CR LF.
      FreeText _ -> Just (TextAnswer (Text.replace "\r\n" "\n" value))
      FormattedText _ -> Just (TextAnswer (Text.strip value))
      MultipleChoice {} -> Nothing

integer :: Text -> Maybe Int
integer value = case Text.uncons value of
  Just ('-', digits) | digitsOnly digits -> negate <$> readMaybe (Text.unpack digits)
  _ | digitsOnly value -> readMaybe (Text.unpack value)
  _ -> Nothing
  where
    digitsOnly digits = not (Text.null digits) && Text.length digits <= 18 && Text.all isDigit digits

-- | A plain decimal, with an optional exponent; nothing else.
decimal :: Text -> Maybe Scientific
decimal value
  | Text.length value > 64 = Nothing
  | Text.all (\c -> isDigit c || c `elem` ("+-.eE" :: String)) value =
      either (const Nothing) Just (Parse.parseOnly (Parse.scientific <* Parse.endOfInput) value)
  | otherwise = Nothing

date :: Text -> Maybe Day
date value
  | Text.length value == 10 = iso8601ParseM (Text.unpack value)
  | otherwise = Nothing

-- | The answers that converted, as entered answers in question order. The
-- core drops those to questions the path skips.
decodedPatch :: Definition -> Decoded -> AnswerPatch
decodedPatch definition decoded =
  AnswerPatch
    [ PatchEntry question.questionId (Enter answer)
    | question <- definition.questions,
      Just (Converted answer) <- [Map.lookup question.questionId decoded.results]
    ]

-- | A problem for each asked question whose value could not be read.
conversionProblems :: Set.Set QuestionId -> Decoded -> [AnswerProblem]
conversionProblems asked decoded =
  [ AnswerProblem identifier "answer_wrong_kind"
  | (identifier, Unreadable) <- sortOn fst (Map.toList decoded.results),
    identifier `Set.member` asked
  ]

-- | The values a browser sends for an answer: the inverse of conversion.
answerFormValues :: Answer -> [Text]
answerFormValues = \case
  BooleanAnswer True -> ["yes"]
  BooleanAnswer False -> ["no"]
  OptionAnswer value -> [value]
  OptionsAnswer values -> Set.toAscList values
  ScaleAnswer value -> [Text.pack (show value)]
  NumberAnswer value -> [Text.pack (show value)]
  DateAnswer value -> [Text.pack (iso8601Show value)]
  TextAnswer value -> [value]
