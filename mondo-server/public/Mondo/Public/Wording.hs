-- | The fixed English wording of the HTML form and its pages. Nothing here
-- comes from an owner or a visitor; translation would replace this module.
module Mondo.Public.Wording
  ( pageTitle,
    attribution,
    retention,
    requiredMarker,
    yesLabel,
    noLabel,
    submitLabel,
    backLabel,
    nextLabel,
    progressTemplate,
    decoyLabel,
    workPending,
    workNeedsScript,
    confirmationTitle,
    confirmation,
    notAvailableTitle,
    notAvailable,
    tooManyTitle,
    tooMany,
    tooLargeTitle,
    tooLarge,
    badRequestTitle,
    badRequest,
    tokenRequired,
    notAllowedTitle,
    notAllowed,
    unavailableTitle,
    unavailable,
    expiredNotice,
    changedNotice,
    conflictTitle,
    conflict,
    staleTitle,
    stale,
    problemsTitle,
    problemsIntro,
    goBack,
    problemSentence,
  )
where

import Data.Text (Text)
import Data.Text qualified as Text
import Mondo.Public.Api (attributionStatement)
import Numeric.Natural (Natural)

-- | Every page has the same title, so the instrument's title is never shown
-- to a visitor or kept in their history.
pageTitle :: Text
pageTitle = "Form"

attribution :: Text
attribution = attributionStatement

retention :: Natural -> Text
retention days =
  "Your answers are kept for "
    <> Text.pack (show days)
    <> (if days == 1 then " day" else " days")
    <> " after you send them, then deleted."

requiredMarker :: Text
requiredMarker = "(required)"

yesLabel, noLabel :: Text
yesLabel = "Yes"
noLabel = "No"

submitLabel :: Text
submitLabel = "Send"

backLabel, nextLabel, progressTemplate :: Text
backLabel = "Back"
nextLabel = "Next"
progressTemplate = "Page {page} of {pages}"

-- | The label of the field a person does not see. Screen readers skip it.
decoyLabel :: Text
decoyLabel = "Leave this field empty"

workPending :: Text
workPending = "Preparing the form…"

workNeedsScript :: Text
workNeedsScript = "This form needs JavaScript to be sent."

confirmationTitle, confirmation :: Text
confirmationTitle = "Thank you"
confirmation = "Your answers were received."

notAvailableTitle, notAvailable :: Text
notAvailableTitle = "Not available"
notAvailable = "This form is not available."

tooManyTitle, tooMany :: Text
tooManyTitle = "Too many submissions"
tooMany = "Too many submissions were sent. Wait a moment, then try again."

tooLargeTitle, tooLarge :: Text
tooLargeTitle = "Too large"
tooLarge = "The form sent more than it may. Shorten your answers and try again."

badRequestTitle, badRequest :: Text
badRequestTitle = "Could not be read"
badRequest = "The form could not be read. Reload the page and try again."

tokenRequired :: Text
tokenRequired = "This form can only be sent from its own page."

notAllowedTitle, notAllowed :: Text
notAllowedTitle = "Not allowed"
notAllowed = "This form cannot be sent from this page."

unavailableTitle, unavailable :: Text
unavailableTitle = "Unavailable"
unavailable = "Your answers could not be sent right now. Try again later."

expiredNotice :: Text
expiredNotice = "This form expired before it was sent. Check your answers and send them again."

changedNotice :: Text
changedNotice = "This form has changed since you opened it. Read it again before you send your answers."

conflictTitle, conflict :: Text
conflictTitle = "Already sent"
conflict = "This form was already sent with other answers. Reload the page to answer again."

staleTitle, stale :: Text
staleTitle = "Out of date"
stale = "This form is out of date. Reload the page, read it again and send your answers."

problemsTitle, problemsIntro :: Text
problemsTitle = "Some answers need attention"
problemsIntro = "Your answers were not sent."

goBack :: Text
goBack = "Go back, correct these answers and send the form again."

-- | One sentence for each problem a question can have. An unknown code gets
-- the general sentence.
problemSentence :: Text -> Text
problemSentence = \case
  "answer_required" -> "This question needs an answer."
  "answer_wrong_kind" -> "This answer is not in the expected form."
  "answer_out_of_bounds" -> "This answer is outside the allowed range."
  "answer_unknown_option" -> "Choose one of the listed options."
  "answer_bad_format" -> "This answer is not in the expected format."
  "unknown_field" -> "The form sent a field it does not have."
  _ -> "This answer could not be accepted."
