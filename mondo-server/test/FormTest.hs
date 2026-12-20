-- | The HTML form's controls and the form-body decoder agree: what the
-- renderer emits for an answer is what a browser sends and what the decoder
-- reads back. The browser here is a small model of HTML form submission:
-- named inputs, checked radios and checkboxes, and textarea content without
-- the newline a parser drops after the start tag.
module Main (main) where

import Control.Monad (forM_, unless)
import Data.Aeson (encode, object, toJSON, (.=))
import Data.ByteString.Lazy qualified as Bytes
import Data.Map.Strict qualified as Map
import Data.Maybe (fromMaybe)
import Data.Scientific (scientific)
import Data.Set qualified as Set
import Data.Text (Text)
import Data.Text qualified as Text
import Data.Text.Encoding qualified as Text
import Data.Text.Lazy qualified as Lazy
import Data.Time (Day, addDays, fromGregorian)
import Mondo.App.Settings (Limits (..))
import Mondo.Instrument.Definition
import Mondo.Instrument.Identity (IdentityPolicy (..))
import Mondo.Instrument.Locale (Locale (..), localeTag, supportedLocales)
import Mondo.Public.FormBody
import Mondo.Public.Html (FormPage (..), QuestionView (..), SectionView (..), conditionData, formPage, problemsPage, questionKind, renderPage, renderQuestion)
import Mondo.Public.Pages qualified as Pages
import Mondo.Public.Wording qualified as Wording
import Mondo.Response.Answer (Answer (..), AnswerProblem (..))
import Mondo.Response.Path (Path (..), PathStep (..), computePath)
import System.Directory (doesDirectoryExist)
import System.Environment (lookupEnv)
import System.Exit (exitFailure)
import Test.QuickCheck hiding (label)
import Test.QuickCheck.Gen (unGen)
import Test.QuickCheck.Random (mkQCGen)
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
  verifySections
  verifyWording
  putStrLn "Form controls and the form decoder agree."
  verifyConditionCases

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
    pure (Case (Question identifier prompt domain True Nothing Nothing) answer)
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
  let view = QuestionView question False False (answerFormValues answer) Nothing
      markup = Lazy.toStrict (renderHtml (renderQuestion (Wording.wordingFor English) view))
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
  let question domain = Question identifier "Prompt" domain True Nothing Nothing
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
      question = Question identifier hostile (SingleChoice [Option hostile hostile]) True Nothing Nothing
      textual = Question identifier hostile (FreeText 100) True Nothing Nothing
      markup view = Lazy.toStrict (renderHtml (renderQuestion (Wording.wordingFor English) view))
      condition = Equals identifier (toJSON hostile)
      conditional = textual {rule = Just (Conditional condition)}
      conditionalPage = markup (QuestionView conditional False True [hostile] Nothing)
      pages = [markup (QuestionView question True False [hostile] (Just hostile)), conditionalPage]
      container = Text.takeWhile (/= '>') (Text.drop 4 conditionalPage)
  check "conditional data is accessible without becoming markup" $
    lookup "data-when" (attributeList container) == Just (Text.decodeUtf8 (Bytes.toStrict (encode (conditionData condition))))
      && "<span class=\"required\" hidden=\"hidden\">" `Text.isInfixOf` conditionalPage
  check "no definition or entered value becomes markup" $
    all (\page -> not (any (`Text.isInfixOf` page) ["<script", "<b ", "<b>"]) && Text.count "</textarea>" page <= 1) pages

check :: String -> Bool -> IO ()
check name passed = unless passed (putStrLn ("FAIL: " <> name) >> exitFailure)

verifySections :: IO ()
verifySections = do
  let entries =
        [ ("First", "yes", Nothing),
          ("Second", "no", Just (Section (Just "Team <&>"))),
          ("Third", "yes", Just (Section Nothing))
        ]
      views =
        [ (Question questionId prompt YesNo True Nothing section, value)
        | (questionId, (prompt, value, section)) <- zip caseIdentifiers entries
        ]
      definition = Definition (map fst views) "Consent"
      page =
        FormPage
          { action = "/form",
            consentText = definition.consentText,
            retentionDays = 30,
            sections =
              [ SectionView title [QuestionView question True False [value] Nothing | (question, value) <- views, question `elem` questions]
              | (title, questions) <- definitionSections definition
              ],
            token = "test",
            revision = 1,
            notice = Nothing,
            workBits = Nothing
          }
      markup = Lazy.toStrict (renderHtml (formPage English page))
      parts = drop 1 (Text.splitOn "<section " markup)
      expected title value = [part | part <- parts, title `Text.isInfixOf` part, value `Text.isInfixOf` part]
  check "sections and their questions appear in order, escaping the heading" $
    length parts == 3
      && concat [expected "First" "value=\"yes\"", expected "Team &lt;&amp;&gt;" "Second", expected "Third" "value=\"yes\""] == parts
      && all (Text.isPrefixOf "class=\"page\">") parts
  check "controls in sections preserve a script-free post" $
    let pairs = filter (("question_" `Text.isPrefixOf`) . fst) (browserSubmission markup)
     in pairs == [(questionIdText question.questionId, value) | (question, value) <- views]
  check "navigation starts hidden and the unprotected form can be sent" $
    all (`Text.isInfixOf` markup) ["class=\"progress\" hidden", "class=\"back\" hidden", "class=\"next\" hidden", "<button type=\"submit\">"]

verifyWording :: IO ()
verifyWording = do
  check "every known problem code is covered" (map fst problemFields == Wording.problemCodes)
  forM_ supportedLocales $ \locale -> do
    let wording = Wording.wordingFor locale
        checkRendered label expected markup = do
          let rendered = Text.decodeUtf8 (Bytes.toStrict markup)
          check (label <> " declares its locale") (("<html lang=\"" <> localeTag locale <> "\">") `Text.isInfixOf` rendered)
          forM_ expected $ \sentence ->
            check (label <> " contains " <> Text.unpack sentence) $
              not (Text.null (Text.strip sentence)) && sentence `Text.isInfixOf` rendered
        form days notice =
          formPage locale $
            FormPage
              { action = "/form",
                consentText = "Owner consent",
                retentionDays = days,
                sections = [SectionView (Just "Owner heading") [QuestionView (Question identifier "Owner prompt" YesNo True Nothing Nothing) True False [] Nothing]],
                token = "fixture",
                revision = 1,
                notice = Just notice,
                workBits = Just 8
              }
        baseFields =
          [ wording.pageTitle,
            wording.attribution,
            wording.requiredMarker,
            wording.yesLabel,
            wording.noLabel,
            wording.submitLabel,
            wording.backLabel,
            wording.nextLabel,
            wording.progressTemplate,
            wording.decoyLabel,
            wording.workPending,
            wording.workNeedsScript
          ]
    forM_ [(1, wording.expiredNotice), (30, wording.changedNotice)] $ \(days, notice) ->
      checkRendered "form wording" (notice : wording.retention days : baseFields) (renderPage (form days notice))
    forM_
      [ ("not allowed", Pages.fixedPage locale 403, [wording.notAllowedTitle, wording.notAllowed]),
        ("not available", Pages.fixedPage locale 404, [wording.notAvailableTitle, wording.notAvailable]),
        ("too large", Pages.fixedPage locale 413, [wording.tooLargeTitle, wording.tooLarge]),
        ("rate limit", Pages.fixedPage locale 429, [wording.tooManyTitle, wording.tooMany]),
        ("unavailable", Pages.fixedPage locale 503, [wording.unavailableTitle, wording.unavailable]),
        ("unreadable", Pages.fixedPage locale 400, [wording.badRequestTitle, wording.badRequest]),
        ("confirmation", Pages.confirmationPage locale, [wording.confirmationTitle, wording.confirmation]),
        ("token required", Pages.tokenRequiredPage locale, [wording.badRequestTitle, wording.tokenRequired]),
        ("conflict", Pages.conflictPage locale, [wording.conflictTitle, wording.conflict]),
        ("stale", Pages.stalePage locale, [wording.staleTitle, wording.stale]),
        ("unknown field", Pages.unknownFieldPage locale, [wording.problemsTitle, wording.problemsIntro, wording.unknownField, wording.goBack])
      ]
      (\(label, markup, expected) -> checkRendered label expected markup)
    forM_ problemFields $ \(code, expected) -> do
      let actual = Wording.problemSentence wording code
          label = "problem " <> Text.unpack code
      check label $
        actual == expected wording
          && actual /= wording.generalProblem
          && (locale == English || actual /= Wording.problemSentence (Wording.wordingFor English) code)
      checkRendered label [actual] (renderPage (problemsPage locale [("Owner prompt", code)]))
    check "unknown problems select the fallback" $
      Wording.problemSentence wording "unlisted" == wording.generalProblem
        && not (Text.null (Text.strip wording.generalProblem))
    checkRendered "unknown problem" [wording.generalProblem] (renderPage (problemsPage locale [("Owner prompt", "unlisted")]))
    check "progress placeholders are unique" $
      all (\name -> Text.count name wording.progressTemplate == 1) ["{page}", "{pages}"]
  where
    problemFields :: [(Text, Wording.Wording -> Text)]
    problemFields =
      [ ("answer_required", (.answerRequired)),
        ("answer_wrong_kind", (.answerWrongKind)),
        ("answer_out_of_bounds", (.answerOutOfBounds)),
        ("answer_unknown_option", (.answerUnknownOption)),
        ("answer_bad_format", (.answerBadFormat)),
        ("unknown_field", (.unknownField))
      ]

-- Condition parity --------------------------------------------------------------

-- One case per line keeps regenerated fixtures practical to inspect in a diff.
verifyConditionCases :: IO ()
verifyConditionCases = do
  let cases = boundaryCases <> unGen (vectorOf 400 generatedCase) (mkQCGen 718321) 12
      expected = "[\n" <> Bytes.intercalate ",\n" (map encodeCase cases) <> "\n]\n"
  fromRoot <- doesDirectoryExist "tests/api"
  let filename = (if fromRoot then "" else "../") <> "tests/api/condition-cases.json"
  writeCases <- lookupEnv "MONDO_WRITE_CASES"
  case writeCases of
    Just _ -> Bytes.writeFile filename expected
    Nothing -> do
      actual <- Bytes.readFile filename
      check "the condition cases are current (regenerate with just condition-cases)" (expected == actual)
      putStrLn "The condition cases are current."

type ConditionCase = ([Question], [(Text, Text)])

encodeCase :: ConditionCase -> Bytes.ByteString
encodeCase (questions, fields) =
  case validateDefinition (Limits 200 100 10000 1000 1048576 1000 100000 10000) Attributed definition of
    Left problems -> error ("Invalid condition fixture: " <> show problems)
    Right valid ->
      let decoded = decodeFormBody definition fields
          known = Map.mapMaybe (\case Converted answer -> Just answer; _ -> Nothing) decoded.results
          path = computePath valid known
          sections = [map (questionIdText . (.questionId)) group | (_, group) <- definitionSections definition]
          askedIds = Set.fromList [questionIdText step.questionId | step <- path.steps, step.asked]
          pages = [index | (index, group) <- zip [0 :: Int ..] sections, any (`Set.member` askedIds) group]
       in encode (object ["questions" .= map describe questions, "fields" .= fields, "asked" .= map (.asked) path.steps, "sections" .= sections, "pages" .= pages])
  where
    definition = Definition questions "Consent"
    describe question =
      object
        [ "id" .= questionIdText question.questionId,
          "kind" .= questionKind question.domain,
          "when" .= fmap (\(Conditional condition) -> conditionData condition) question.rule
        ]

caseIdentifiers :: [QuestionId]
caseIdentifiers =
  [ either (error . show) id (parseQuestionId ("question_01h455vb4pex5vsknk084sn02" <> Text.singleton suffix))
  | suffix <- "012345"
  ]

conditionQuestion :: QuestionId -> AnswerDomain -> Maybe Condition -> Question
conditionQuestion questionId domain condition =
  Question questionId "Prompt" domain True (Conditional <$> condition) Nothing

generatedCase :: Gen ConditionCase
generatedCase = do
  count <- chooseInt (2, 6)
  domains <- vectorOf count (elements closedDomains)
  questions <-
    sequence
      [ conditionQuestion questionId domain <$> condition earlier
      | (index, (questionId, domain)) <- zip [0 ..] (zip caseIdentifiers domains),
        let earlier = take index (zip caseIdentifiers domains)
      ]
  marks <- vectorOf count (frequency [(2, pure Nothing), (1, pure (Just (Section Nothing)))])
  fields <- concat <$> traverse answers questions
  pure (zipWith (\question section -> question {section}) questions marks, fields)
  where
    condition [] = pure Nothing
    condition earlier = frequency [(1, pure Nothing), (4, Just <$> nested 3 earlier)]
    nested :: Int -> [(QuestionId, AnswerDomain)] -> Gen Condition
    nested depth earlier
      | depth == 0 = leaf
      | otherwise =
          frequency
            [ (4, leaf),
              (1, Not <$> child),
              (1, All <$> vectorOf 2 child),
              (1, Any <$> vectorOf 2 child)
            ]
      where
        child = nested (depth - 1) earlier
        leaf = do
          (identifier', domain) <- elements earlier
          elements (testsFor identifier' domain)
    answers question = do
      values <- elements ([] : ["?"] : answerFields question.domain)
      pure [(questionIdText question.questionId, value) | value <- values]

closedDomains :: [AnswerDomain]
closedDomains =
  [ YesNo,
    SingleChoice sampleOptions,
    MultipleChoice sampleOptions 0 3,
    Scale (-10) 10 "Low" "High",
    NumberRange (-10) 10,
    DateRange (fromGregorian 1990 1 1) (fromGregorian 2050 12 31)
  ]

sampleOptions :: [Option]
sampleOptions = [Option "0.1" "Numeric key", Option "b" "B", Option "c" "C"]

testsFor :: QuestionId -> AnswerDomain -> [Condition]
testsFor question domain =
  Answered question : case domain of
    YesNo -> [Equals question (toJSON False), Equals question (toJSON True)]
    SingleChoice {} -> [Equals question (toJSON ("0.1" :: Text))]
    MultipleChoice {} ->
      [Includes question "c", Equals question (toJSON (["b", "0.1"] :: [Text]))]
    Scale {} -> numeric (toJSON (1 :: Int))
    NumberRange {} -> numeric (toJSON (scientific 1 (-1)))
    DateRange {} -> numeric (toJSON (fromGregorian 2024 2 29))
    _ -> []
  where
    numeric bound = [Equals question bound, AtLeast question bound, AtMost question bound]

answerFields :: AnswerDomain -> [[Text]]
answerFields = \case
  YesNo -> [["yes"], ["no"], ["yes", "no"]]
  SingleChoice {} -> [["0.1"], ["b"], ["unknown"], ["\x00a0\&b "]]
  MultipleChoice {} -> [["0.1"], ["0.1", "b"], ["c", "0.1"], ["0.1", " 0.1 "], [" "]]
  Scale {} -> map pure ["-9", "1", "2", "+1", "2.5", " 1 "]
  NumberRange {} -> map pure ["-1", "0.09", "0.1", "0.10", "+0.1E+0", "0.1000000000000000001", "1e-1", ".1", "1.", "1e-", "11"]
  DateRange {} -> map pure ["2024-02-28", "2024-02-29", "2024-03-01", "2026-02-30", "2024-2-29"]
  _ -> []

boundaryCases :: [ConditionCase]
boundaryCases =
  [ (source : dependents, [(questionIdText identifier', value) | value <- values])
  | (domain, inputs) <- map (\domain -> (domain, [] : answerFields domain)) closedDomains <> numericLimits,
    identifier' : remaining <- [caseIdentifiers],
    let source = conditionQuestion identifier' domain Nothing
        dependents = zipWith (\next test -> conditionQuestion next YesNo (Just test)) remaining (testsFor identifier' domain),
    values <- inputs
  ]
  where
    numericLimits =
      [ (Scale (-10) 10 "Low" "High", map pure [Text.replicate 18 "1", Text.replicate 19 "1", "-" <> Text.replicate 18 "1", "-" <> Text.replicate 19 "1"]),
        (NumberRange (-10) 10, map pure ["0." <> Text.replicate 61 "0" <> "1", "0." <> Text.replicate 62 "0" <> "1", "1e9223372036854775807", "1e9223372036854775808", "0e99999999999999999999", "0.0999999999999999999"])
      ]
