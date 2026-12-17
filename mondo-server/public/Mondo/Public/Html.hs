-- | The HTML of the served form, one function per control. Every value that
-- comes from a definition or a request is written through Blaze's escaping
-- text functions; raw markup is used only for the page's own constant style
-- and script.
module Mondo.Public.Html
  ( QuestionView (..),
    renderQuestion,
    controlName,
    problemId,
  )
where

import Control.Monad (forM_, when)
import Data.Maybe (isJust)
import Data.Text (Text)
import Data.Text qualified as Text
import Data.Time.Format.ISO8601 (iso8601Show)
import Mondo.Instrument.Definition (AnswerDomain (..), Option (..), Question (..), TextFormat (..), questionIdText)
import Mondo.Public.Wording qualified as Wording
import Text.Blaze.Html5 (Html, (!))
import Text.Blaze.Html5 qualified as H
import Text.Blaze.Html5.Attributes qualified as A
import Text.Blaze.Internal (Attributable)

-- | One question as shown: whether to mark it required, the values the
-- visitor entered in the request being answered, and its problem.
data QuestionView = QuestionView
  { question :: !Question,
    markRequired :: !Bool,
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

renderQuestion :: QuestionView -> Html
renderQuestion view = H.div ! A.class_ "question" $ case view.question.domain of
  YesNo -> choices "radio" [("yes", Wording.yesLabel), ("no", Wording.noLabel)]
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
    name = controlName view.question
    value = A.value (H.toValue (firstEntered view))
    number :: Int -> Text
    number = Text.pack . show

    prompt = do
      H.toHtml view.question.prompt
      when view.markRequired $ do
        " "
        H.span ! A.class_ "required" $ H.toHtml Wording.requiredMarker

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
      H.p ! A.class_ "problem" ! A.id (H.toValue (problemId view.question)) $ H.toHtml (Wording.problemSentence code)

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
