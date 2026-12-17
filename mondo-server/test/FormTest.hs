-- | The HTML form's controls and the form-body decoder agree: what the
-- renderer emits for an answer is what a browser sends and what the decoder
-- reads back. The browser here is a small model of HTML form submission:
-- named inputs, checked radios and checkboxes, and textarea content without
-- the newline a parser drops after the start tag.
module Main (main) where

import Control.Monad (unless)
import Data.Map.Strict qualified as Map
import Data.Maybe (fromMaybe)
import Data.Scientific (scientific)
import Data.Set qualified as Set
import Data.Text (Text)
import Data.Text qualified as Text
import Data.Text.Lazy qualified as Lazy
import Data.Time (Day, addDays, fromGregorian)
import Mondo.Instrument.Definition
import Mondo.Public.FormBody
import Mondo.Public.Html (QuestionView (..), renderQuestion)
import Mondo.Response.Answer (Answer (..), AnswerProblem (..))
import System.Exit (exitFailure)
import Test.QuickCheck
import Text.Blaze.Html.Renderer.Text (renderHtml)

main :: IO ()
main = do
  roundTrip <- quickCheckWithResult stdArgs {maxSuccess = 2000, chatty = False} prop_controlRoundTrip
  pairs <- quickCheckWithResult stdArgs {maxSuccess = 500, chatty = False} prop_pairsRoundTrip
  unless (isSuccess roundTrip && isSuccess pairs) $ do
    print roundTrip
    print pairs
    exitFailure
  verifyEnvelope
  verifyConversion
  verifyEscaping
  putStrLn "Form controls and the form decoder agree."

-- Round trip -------------------------------------------------------------------

data Case = Case !Question !Answer

instance Show Case where
  show (Case question answer) = show question <> " with " <> show (answerFormValues answer)

instance Arbitrary Case where
  arbitrary = do
    (domain, answer) <-
      oneof
        [ (YesNo,) . BooleanAnswer <$> arbitrary,
          do
            options <- optionsOf 1
            selected <- elements options
            pure (SingleChoice options, OptionAnswer selected.key),
          do
            options <- optionsOf 1
            chosen <- sublistOf options `suchThat` (not . null)
            pure (MultipleChoice options 0 (length options), OptionsAnswer (Set.fromList (map (.key) chosen))),
          do
            low <- chooseInt (-5, 5)
            high <- (low +) <$> chooseInt (1, 15)
            point <- chooseInt (low, high)
            pure (Scale low high "Low" "High", ScaleAnswer point),
          do
            value <- scientific <$> chooseInteger (-1000000, 1000000) <*> chooseInt (-6, 6)
            pure (NumberRange (-1e12) 1e12, NumberAnswer value),
          do
            day <- addDays <$> chooseInteger (0, 20000) <*> pure (fromGregorian 1990 1 1 :: Day)
            pure (DateRange (fromGregorian 1900 1 1) (fromGregorian 2100 1 1), DateAnswer day),
          (FreeText 10000,) . TextAnswer <$> freeText,
          do
            format <- elements [Email, Url, Telephone]
            (FormattedText format,) . TextAnswer <$> word
        ]
    prompt <- anyText
    pure (Case (Question identifier prompt domain True Nothing) answer)
    where
      optionsOf minimumCount = do
        count <- chooseInt (minimumCount, 6)
        keys <- vectorOf count word `suchThat` (\keys -> Set.size (Set.fromList keys) == length keys)
        labels <- vectorOf count anyText
        pure (zipWith Option keys labels)

-- | Text with markup characters, quotes, non-ASCII letters and spaces inside.
anyText :: Gen Text
anyText = Text.pack <$> listOf (elements "ab <>&\"'=/;é漢\t")

-- | A value with no surrounding white space and no line break.
word :: Gen Text
word = do
  inner <- Text.pack <$> listOf (elements "ab <>&\"'=/;+%é漢")
  edge <- elements "xy<&\"'é"
  pure (Text.singleton edge <> inner <> Text.singleton edge)

-- | Free text keeps its white space, its line breaks and a leading newline.
freeText :: Gen Text
freeText = do
  body <- word
  before <- elements ["", " ", "\n", "\n\n"]
  after <- elements ["", " ", "\n"]
  pure (before <> body <> after)

identifier :: QuestionId
identifier = either (error "identifier") id (parseQuestionId "question_01h455vb4pex5vsknk084sn02q")

prop_controlRoundTrip :: Case -> Property
prop_controlRoundTrip (Case question answer) =
  let view = QuestionView question False (answerFormValues answer) Nothing
      markup = Lazy.toStrict (renderHtml (renderQuestion view))
      sent = browserSubmission markup
      decoded = decodeFormBody (Definition [question] "Consent") sent
   in counterexample (Text.unpack markup) $
        counterexample (show sent) $
          Map.lookup identifier decoded.results === Just (Converted answer)
            .&&. not decoded.unknownField

prop_pairsRoundTrip :: [(Name, Value)] -> Property
prop_pairsRoundTrip raw =
  let pairs = [(name, value) | (Name name, Value value) <- raw]
   in parseFormPairs (renderFormPairs pairs) === Just pairs

newtype Name = Name Text deriving stock (Show)

newtype Value = Value Text deriving stock (Show)

instance Arbitrary Name where
  arbitrary = Name <$> word

instance Arbitrary Value where
  arbitrary = Value . Text.pack <$> listOf (elements "a +&=%\n\r漢é")

-- A model browser ---------------------------------------------------------------

-- | The pairs a browser submits for the controls in some markup, in order.
browserSubmission :: Text -> [(Text, Text)]
browserSubmission markup = case Text.breakOn "<" markup of
  (_, rest) | Text.null rest -> []
  (_, rest) ->
    let (tag, after) = Text.breakOn ">" (Text.drop 1 rest)
        (name, attributes) = Text.break (== ' ') tag
        attrs = attributeList attributes
        field = lookup "name" attrs
     in case name of
          "input"
            | Just control <- field,
              lookup "disabled" attrs == Nothing,
              fromMaybe "text" (lookup "type" attrs) `notElem` ["submit", "button", "radio", "checkbox"] || lookup "checked" attrs /= Nothing ->
                (control, fromMaybe "" (lookup "value" attrs)) : browserSubmission (Text.drop 1 after)
          "textarea"
            | Just control <- field ->
                let (content, closing) = Text.breakOn "</textarea>" (Text.drop 1 after)
                    dropped = fromMaybe content (Text.stripPrefix "\n" content)
                 in (control, unescape dropped) : browserSubmission closing
          _ -> browserSubmission (Text.drop 1 after)

attributeList :: Text -> [(Text, Text)]
attributeList text = case Text.strip text of
  "" -> []
  rest ->
    let (name, after) = Text.break (\c -> c == '=' || c == ' ') rest
     in case Text.uncons after of
          Just ('=', quoted)
            | Just body <- Text.stripPrefix "\"" quoted ->
                let (value, remainder) = Text.breakOn "\"" body
                 in (name, unescape value) : attributeList (Text.drop 1 remainder)
          _ -> (name, "") : attributeList after

unescape :: Text -> Text
unescape =
  Text.replace "&amp;" "&"
    . Text.replace "&lt;" "<"
    . Text.replace "&gt;" ">"
    . Text.replace "&quot;" "\""
    . Text.replace "&#39;" "'"

-- Envelope and conversion ---------------------------------------------------

verifyEnvelope :: IO ()
verifyEnvelope = do
  let question = Text.pack "question_01h455vb4pex5vsknk084sn02q"
  check "the envelope separates the reserved fields" $
    splitEnvelope [("mondo_token", "t"), ("mondo_revision", "2"), (question, "a"), ("website", ""), ("mondo_work", " ")]
      == Just (Envelope (Just "t") (Just "2") Nothing Nothing (Just "") [(question, "a")])
  check "a repeated reserved field is refused" $
    splitEnvelope [("mondo_revision", "2"), ("mondo_revision", "3")] == Nothing
  check "a repeated decoy field is refused" $
    splitEnvelope [("website", ""), ("website", "")] == Nothing
  check "an invalid UTF-8 body is refused" $ parseFormPairs "a=%FF" == Nothing
  check "a plus is a space" $ parseFormPairs "a=b+c&d=%2B" == Just [("a", "b c"), ("d", "+")]

verifyConversion :: IO ()
verifyConversion = do
  let question domain = Question identifier "Prompt" domain True Nothing
      name = Text.pack "question_01h455vb4pex5vsknk084sn02q"
      result domain values = Map.lookup identifier (decodeFormBody (Definition [question domain] "Consent") [(name, value) | value <- values]).results
  check "an empty value is no answer" $ result (FreeText 10) ["  "] == Just NoAnswer
  check "no value is no answer" $ result YesNo [] == Just NoAnswer
  check "a repeated single value is unreadable" $ result YesNo ["yes", "no"] == Just Unreadable
  check "text in a number field is unreadable" $ result (NumberRange 0 10) ["ten"] == Just Unreadable
  check "a fraction on a scale is unreadable" $ result (Scale 1 5 "a" "b") ["2.5"] == Just Unreadable
  check "a date must be a calendar date" $ result (DateRange (fromGregorian 2000 1 1) (fromGregorian 2030 1 1)) ["2026-02-30"] == Just Unreadable
  check "a repeated option is unreadable" $ result (MultipleChoice [Option "a" "A"] 0 1) ["a", "a"] == Just Unreadable
  check "CR LF is one line break" $ result (FreeText 10) ["a\r\nb"] == Just (Converted (TextAnswer "a\nb"))
  check "bounds are left to the core" $ result (NumberRange 0 10) ["11"] == Just (Converted (NumberAnswer 11))
  let decoded = decodeFormBody (Definition [question YesNo] "Consent") [("next", "https://example.net")]
  check "a field that names no question is unknown" decoded.unknownField
  let asked = Set.singleton identifier
      unreadable = decodeFormBody (Definition [question YesNo] "Consent") [(name, "maybe")]
  check "an unreadable asked answer is wrong_kind" $
    conversionProblems asked unreadable == [AnswerProblem identifier "answer_wrong_kind"]
  check "an unreadable skipped answer is ignored" $ null (conversionProblems Set.empty unreadable)

-- | No value of a definition can add an element to the page.
verifyEscaping :: IO ()
verifyEscaping = do
  let hostile = "<script>alert(1)</script>\"></textarea><b x='"
      question = Question identifier hostile (SingleChoice [Option hostile hostile]) True Nothing
      textual = Question identifier hostile (FreeText 100) True Nothing
      markup view = Lazy.toStrict (renderHtml (renderQuestion view))
      pages = [markup (QuestionView question True [hostile] (Just hostile)), markup (QuestionView textual True [hostile] (Just "answer_required"))]
  check "no definition or entered value becomes markup" $
    all (\page -> not (any (`Text.isInfixOf` page) ["<script", "<b ", "<b>"]) && Text.count "</textarea>" page <= 1) pages

check :: String -> Bool -> IO ()
check name passed = unless passed (putStrLn ("FAIL: " <> name) >> exitFailure)
