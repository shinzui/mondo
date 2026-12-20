{-# LANGUAGE PackageImports #-}
{-# LANGUAGE TemplateHaskell #-}

-- | The HTML of the served form, one function per control. Every value that
-- comes from a definition or a request is written through Blaze's escaping
-- text functions; raw markup is used only for the page's own constant style
-- and script.
module Mondo.Public.Html
  ( QuestionView (..),
    renderQuestion,
    conditionData,
    questionKind,
    controlName,
    problemId,
    SectionView (..),
    FormPage (..),
    formPage,
    messagePage,
    problemsPage,
    renderPage,
    workScript,
    formScript,
    pageStyle,
    contentSecurityPolicy,
    messagePolicy,
  )
where

import Control.Monad (forM_, unless, when)
import Crypto.Hash (Digest, SHA256, hash)
import Data.Aeson (Value (..), encode, object, (.=))
import Data.ByteString (ByteString)
import Data.ByteString.Lazy qualified as Lazy
import Data.FileEmbed (embedStringFile)
import Data.Maybe (isJust)
import Data.Scientific (base10Exponent, coefficient)
import Data.Text (Text)
import Data.Text qualified as Text
import Data.Text.Encoding qualified as Text
import Data.Time.Format.ISO8601 (iso8601Show)
import Mondo.Instrument.Definition (AnswerDomain (..), BranchRule (..), Condition (..), Option (..), Question (..), QuestionId, TextFormat (..), questionIdText)
import Mondo.Instrument.Locale (Locale, localeTag)
import Mondo.Public.Wording (Wording (..), problemSentence, wordingFor)
import Numeric.Natural (Natural)
import Text.Blaze.Html.Renderer.Utf8 (renderHtml)
import Text.Blaze.Html5 (Html, (!))
import Text.Blaze.Html5 qualified as H
import Text.Blaze.Html5.Attributes qualified as A
import Text.Blaze.Internal (Attributable)
import "ram" Data.ByteArray qualified as Ram
import "ram" Data.ByteArray.Encoding qualified as Ram

-- | One question as shown: whether to mark it required, the values the
-- visitor entered in the request being answered, and its problem.
data QuestionView = QuestionView
  { question :: !Question,
    markRequired :: !Bool,
    requiredWhenAsked :: !Bool,
    entered :: ![Text],
    problem :: !(Maybe Text)
  }

-- | The field name of a question's control: its identifier.
controlName :: Question -> Text
controlName question = questionIdText question.questionId

problemId :: Question -> Text
problemId question = controlName question <> "-problem"

-- | Scales with more points than this are a number field, not a row of
-- choices.
maximumScalePoints :: Int
maximumScalePoints = 11

-- | The closed domain names understood by the form script.
questionKind :: AnswerDomain -> Maybe Text
questionKind = \case
  YesNo -> Just "yesNo"
  SingleChoice {} -> Just "singleChoice"
  MultipleChoice {} -> Just "multipleChoice"
  Scale {} -> Just "scale"
  NumberRange {} -> Just "numberRange"
  DateRange {} -> Just "dateRange"
  FreeText {} -> Nothing
  FormattedText {} -> Nothing

-- | Condition literals cross the HTML boundary without a floating-point
-- conversion. The number tag keeps decimal text distinct from option keys.
conditionData :: Condition -> Value
conditionData = \case
  All conditions -> tagged "all" ["conditions" .= map conditionData conditions]
  Any conditions -> tagged "any" ["conditions" .= map conditionData conditions]
  Not condition -> tagged "not" ["condition" .= conditionData condition]
  Equals identifier expected -> test "equals" identifier ["value" .= literal expected]
  Includes identifier key -> test "includes" identifier ["option" .= key]
  AtLeast identifier expected -> test "atLeast" identifier ["value" .= literal expected]
  AtMost identifier expected -> test "atMost" identifier ["value" .= literal expected]
  Answered identifier -> test "answered" identifier []
  where
    tagged kind fields = object (("kind" .= (kind :: Text)) : fields)
    test kind identifier fields = tagged kind (("question" .= questionIdText (identifier :: QuestionId)) : fields)
    literal (Number value) =
      object ["decimal" .= (show (coefficient value) <> "e" <> show (base10Exponent value))]
    literal value = value

renderQuestion :: Wording -> QuestionView -> Html
renderQuestion wording view = container $ case view.question.domain of
  YesNo -> choices "radio" [("yes", wording.yesLabel), ("no", wording.noLabel)]
  SingleChoice options -> choices "radio" [(option.key, option.label) | option <- options]
  MultipleChoice options _ _ -> choices "checkbox" [(option.key, option.label) | option <- options]
  Scale low high lowLabel highLabel
    | high - low + 1 <= maximumScalePoints ->
        choices "radio" [(number point, scalePoint point lowLabel highLabel low high) | point <- [low .. high]]
    | otherwise ->
        single $
          H.input
            ! A.type_ "text"
            ! H.customAttribute "inputmode" "numeric"
            ! A.min (H.toValue low)
            ! A.max (H.toValue high)
            ! value
  NumberRange _ _ -> single (H.input ! A.type_ "text" ! H.customAttribute "inputmode" "decimal" ! value)
  DateRange low high ->
    single $
      H.input
        ! A.type_ "date"
        ! A.min (H.toValue (iso8601Show low))
        ! A.max (H.toValue (iso8601Show high))
        ! value
  FreeText size ->
    -- An HTML parser drops a newline right after the start tag, so one is
    -- always written to keep an entered leading line break.
    single (H.textarea ! A.maxlength (H.toValue size) ! A.rows "4" $ "\n" <> H.toHtml (firstEntered view))
  FormattedText format ->
    single $ case format of
      Email -> H.input ! A.type_ "email" ! A.autocomplete "email" ! value
      Url -> H.input ! A.type_ "url" ! A.autocomplete "url" ! value
      Telephone -> H.input ! A.type_ "tel" ! A.autocomplete "tel" ! value
  where
    container =
      optionalData "when" (conditionAttribute <$> view.question.rule) $
        optionalData "kind" (questionKind view.question.domain) $
          requiredData (H.div ! A.class_ "question" ! H.dataAttribute "question" (H.toValue name))
    requiredData element
      | view.question.required = element ! H.dataAttribute "required" "true"
      | otherwise = element
    optionalData attribute = maybe id (\text element -> element ! H.dataAttribute attribute (H.toValue text))
    conditionAttribute (Conditional condition) =
      Text.decodeUtf8 (Lazy.toStrict (encode (conditionData condition)))

    name = controlName view.question
    value = A.value (H.toValue (firstEntered view))
    number :: Int -> Text
    number = Text.pack . show

    prompt = do
      H.toHtml view.question.prompt
      when (view.markRequired || view.requiredWhenAsked) $ do
        " "
        let marker = H.span ! A.class_ "required"
        (if view.requiredWhenAsked then marker ! H.customAttribute "hidden" "hidden" else marker) $
          H.toHtml wording.requiredMarker

    -- One text-like control with its label.
    single control = do
      H.label ! A.for (H.toValue name) $ prompt
      described (control ! A.id (H.toValue name) ! A.name (H.toValue name))
      problemText

    -- A group of choices sharing the field name.
    choices :: H.AttributeValue -> [(Text, Text)] -> Html
    choices kind items =
      described (H.fieldset ! A.id (H.toValue name)) $ do
        H.legend prompt
        forM_ (zip [1 :: Int ..] items) $ \(index, (key, label)) -> do
          let identifier = name <> "-" <> Text.pack (show index)
          H.div ! A.class_ "choice" $ do
            checked (key `elem` view.entered) $
              H.input
                ! A.type_ kind
                ! A.id (H.toValue identifier)
                ! A.name (H.toValue name)
                ! A.value (H.toValue key)
            " "
            H.label ! A.for (H.toValue identifier) $ H.toHtml label
        problemText

    checked on element = if on then element ! A.checked "checked" else element

    described :: (Attributable element) => element -> element
    described element
      | isJust view.problem = element ! H.customAttribute "aria-describedby" (H.toValue (problemId view.question)) ! H.customAttribute "aria-invalid" "true"
      | otherwise = element

    problemText = forM_ view.problem $ \code ->
      H.p ! A.class_ "problem" ! A.id (H.toValue (problemId view.question)) $ H.toHtml (problemSentence wording code)

-- | A scale point, with the end labels at the ends.
scalePoint :: Int -> Text -> Text -> Int -> Int -> Text
scalePoint point lowLabel highLabel low high
  | point == low = shown <> " – " <> lowLabel
  | point == high = shown <> " – " <> highLabel
  | otherwise = shown
  where
    shown = Text.pack (show point)

firstEntered :: QuestionView -> Text
firstEntered view = case view.entered of
  first : _ -> first
  [] -> ""

-- Pages -------------------------------------------------------------------------

data SectionView = SectionView
  { title :: !(Maybe Text),
    questions :: ![QuestionView]
  }

-- | The served form. The values entered in the request being answered are
-- in each question's view; nothing stored is ever shown.
data FormPage = FormPage
  { action :: !Text,
    consentText :: !Text,
    retentionDays :: !Natural,
    sections :: ![SectionView],
    token :: !Text,
    revision :: !Natural,
    notice :: !(Maybe Text),
    -- | The proof-of-work difficulty, when the owner requires one.
    workBits :: !(Maybe Int)
  }

formPage :: Locale -> FormPage -> Html
formPage locale page = document locale $ do
  forM_ page.notice $ \text -> H.p ! A.class_ "notice" ! H.customAttribute "role" "alert" $ H.toHtml text
  H.div ! A.class_ "consent" $ do
    H.p ! A.class_ "consent-text" $ H.toHtml page.consentText
    H.p $ H.toHtml wording.attribution
    H.p $ H.toHtml (wording.retention page.retentionDays)
  withWork
    ( H.form
        ! A.method "post"
        ! A.action (H.toValue page.action)
        ! H.customAttribute "novalidate" "novalidate"
        ! H.dataAttribute "progress" (H.toValue wording.progressTemplate)
        ! H.dataAttribute "required-problem" (H.toValue (problemSentence wording "answer_required"))
    )
    $ do
      forM_ page.sections $ \section ->
        H.section ! A.class_ "page" $ do
          forM_ section.title $ \title -> H.h2 ! A.tabindex "-1" $ H.toHtml title
          forM_ section.questions (renderQuestion wording)
      H.input ! A.type_ "hidden" ! A.name "mondo_token" ! A.value (H.toValue page.token)
      H.input ! A.type_ "hidden" ! A.name "mondo_revision" ! A.value (H.toValue (show page.revision))
      forM_ page.workBits $ \_ -> do
        H.input ! A.type_ "hidden" ! A.name "mondo_work" ! A.value ""
        H.p ! A.id "work-status" ! H.customAttribute "aria-live" "polite" $ H.toHtml wording.workPending
        H.noscript $ H.p ! A.class_ "notice" $ H.toHtml wording.workNeedsScript
      -- The decoy: a text field kept off screen and out of the tab order,
      -- which a person leaves empty.
      H.div ! A.class_ "decoy" ! H.customAttribute "aria-hidden" "true" $ do
        H.label ! A.for "website" $ H.toHtml wording.decoyLabel
        H.input ! A.type_ "text" ! A.id "website" ! A.name "website" ! A.tabindex "-1" ! A.autocomplete "off"
      H.p ! A.class_ "progress" ! H.customAttribute "hidden" "hidden" ! H.customAttribute "aria-live" "polite" $ mempty
      H.button ! A.type_ "button" ! A.class_ "back" ! H.customAttribute "hidden" "hidden" $ H.toHtml wording.backLabel
      H.button ! A.type_ "button" ! A.class_ "next" ! H.customAttribute "hidden" "hidden" $ H.toHtml wording.nextLabel
      -- With proof of work required the button stays disabled until the
      -- script has found the counter.
      (if isJust page.workBits then (! A.disabled "disabled") else id) (H.button ! A.type_ "submit") $ H.toHtml wording.submitLabel
  forM_ formScripts (H.script . H.preEscapedText)
  where
    wording = wordingFor locale
    withWork element = case page.workBits of
      Just bits -> element ! H.dataAttribute "work-bits" (H.toValue bits)
      Nothing -> element

-- | A page with a heading and fixed sentences.
messagePage :: Locale -> Text -> [Text] -> Html
messagePage locale title sentences = document locale $ do
  H.h1 $ H.toHtml title
  forM_ sentences (H.p . H.toHtml)

-- | The answer to a static page's post with invalid answers: each failing
-- question by its prompt with the sentence for its problem, and no value.
problemsPage :: Locale -> [(Text, Text)] -> Html
problemsPage locale problems = document locale $ do
  H.h1 $ H.toHtml wording.problemsTitle
  H.p $ H.toHtml wording.problemsIntro
  unless (null problems) $
    H.ul $
      forM_ problems $ \(prompt, code) ->
        H.li $ do
          H.strong $ H.toHtml prompt
          " "
          H.toHtml (problemSentence wording code)
  H.p $ H.toHtml wording.goBack
  where
    wording = wordingFor locale

document :: Locale -> Html -> Html
document locale body = H.docTypeHtml ! A.lang (H.toValue (localeTag locale)) $ do
  H.head $ do
    H.meta ! A.charset "utf-8"
    H.meta ! A.name "viewport" ! A.content "width=device-width, initial-scale=1"
    H.title $ H.toHtml (wordingFor locale).pageTitle
    H.style $ H.preEscapedText pageStyle
  H.body $ H.main body

renderPage :: Html -> Lazy.ByteString
renderPage = renderHtml

-- | The proof-of-work script.
workScript :: Text
workScript = Text.pack $(embedStringFile "public/assets/work.js")

-- | The script that shows and hides questions.
formScript :: Text
formScript = Text.pack $(embedStringFile "public/assets/form.js")

formScripts :: [Text]
formScripts = [workScript, formScript]

pageStyle :: Text
pageStyle =
  Text.concat
    [ "body{font:16px/1.5 system-ui,-apple-system,sans-serif;margin:0;padding:1rem;color:#1a1a1a;background:#fff}",
      "main{max-width:40rem;margin:0 auto}",
      ".consent-text{white-space:pre-line}",
      ".question{margin:1.5rem 0}",
      "fieldset{border:0;margin:0;padding:0}",
      "legend,label{font-weight:600}",
      ".choice{margin:.25rem 0}.choice label{font-weight:400}",
      "input[type=text],input[type=email],input[type=url],input[type=tel],input[type=date],textarea",
      "{display:block;width:100%;box-sizing:border-box;margin-top:.25rem;padding:.5rem;font:inherit}",
      ".required{font-weight:400;color:#555}",
      ".problem{color:#b00020;margin:.25rem 0 0}",
      ".notice{border-left:4px solid #b00020;padding:.5rem .75rem}",
      ".decoy{position:absolute;left:-10000px;top:auto;width:1px;height:1px;overflow:hidden}",
      ".page h2{margin:1.5rem 0 .75rem}.progress{color:#555}",
      ".back{margin-right:.5rem}",
      "button{font:inherit;margin-top:1rem;padding:.5rem 1.5rem}"
    ]

-- | The policy of a page that belongs to one form: only its own style and
-- scripts, posts to itself or to the owner's success page, and framing by
-- the allowed origins alone.
contentSecurityPolicy :: [Text] -> Maybe Text -> ByteString
contentSecurityPolicy ancestors successOrigin =
  Text.encodeUtf8 . Text.intercalate "; " $
    [ "default-src 'none'",
      "base-uri 'none'",
      "style-src " <> styleSource,
      Text.unwords ("script-src" : map hashSource formScripts),
      Text.unwords ("form-action" : "'self'" : maybe [] pure successOrigin),
      Text.unwords ("frame-ancestors" : if null ancestors then ["'none'"] else ancestors)
    ]

-- | The policy of a fixed page that names no form: its style only, no form
-- and no script. Any page may frame it, since it has nothing to click, and
-- a visitor inside an owner's frame then sees why the form did not load.
messagePolicy :: ByteString
messagePolicy =
  Text.encodeUtf8 . Text.intercalate "; " $
    ["default-src 'none'", "base-uri 'none'", "style-src " <> styleSource, "form-action 'none'", "frame-ancestors *"]

styleSource :: Text
styleSource = hashSource pageStyle

hashSource :: Text -> Text
hashSource text =
  "'sha256-" <> Text.decodeUtf8 (Ram.convertToBase Ram.Base64 (Ram.convert (hash (Text.encodeUtf8 text) :: Digest SHA256) :: ByteString)) <> "'"
