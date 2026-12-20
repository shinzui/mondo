{-# OPTIONS_GHC -Werror=incomplete-patterns #-}

-- | Fixed wording for served pages. Owners supply prompts, headings,
-- choice labels and consent text through the revision.
module Mondo.Public.Wording
  ( Wording (..),
    wordingFor,
    problemSentence,
    problemCodes,
  )
where

import Data.Text (Text)
import Data.Text qualified as Text
import Mondo.Instrument.Locale (Locale (..))
import Mondo.Public.Api (attributionStatement)
import Numeric.Natural (Natural)

data Wording = Wording
  { pageTitle :: !Text,
    attribution :: !Text,
    retention :: !(Natural -> Text),
    requiredMarker :: !Text,
    yesLabel :: !Text,
    noLabel :: !Text,
    submitLabel :: !Text,
    backLabel :: !Text,
    nextLabel :: !Text,
    progressTemplate :: !Text,
    decoyLabel :: !Text,
    workPending :: !Text,
    workNeedsScript :: !Text,
    confirmationTitle :: !Text,
    confirmation :: !Text,
    notAvailableTitle :: !Text,
    notAvailable :: !Text,
    tooManyTitle :: !Text,
    tooMany :: !Text,
    tooLargeTitle :: !Text,
    tooLarge :: !Text,
    badRequestTitle :: !Text,
    badRequest :: !Text,
    tokenRequired :: !Text,
    notAllowedTitle :: !Text,
    notAllowed :: !Text,
    unavailableTitle :: !Text,
    unavailable :: !Text,
    expiredNotice :: !Text,
    changedNotice :: !Text,
    conflictTitle :: !Text,
    conflict :: !Text,
    staleTitle :: !Text,
    stale :: !Text,
    problemsTitle :: !Text,
    problemsIntro :: !Text,
    goBack :: !Text,
    answerRequired :: !Text,
    answerWrongKind :: !Text,
    answerOutOfBounds :: !Text,
    answerUnknownOption :: !Text,
    answerBadFormat :: !Text,
    unknownField :: !Text,
    generalProblem :: !Text
  }

wordingFor :: Locale -> Wording
wordingFor English = english
wordingFor Japanese = japanese

english :: Wording
english =
  Wording
    { pageTitle = "Form",
      attribution = attributionStatement English,
      retention = \days ->
        "Your answers are kept for "
          <> Text.pack (show days)
          <> (if days == 1 then " day" else " days")
          <> " after you send them, then deleted.",
      requiredMarker = "(required)",
      yesLabel = "Yes",
      noLabel = "No",
      submitLabel = "Send",
      backLabel = "Back",
      nextLabel = "Next",
      progressTemplate = "Page {page} of {pages}",
      decoyLabel = "Leave this field empty",
      workPending = "Preparing the form…",
      workNeedsScript = "This form needs JavaScript to be sent.",
      confirmationTitle = "Thank you",
      confirmation = "Your answers were received.",
      notAvailableTitle = "Not available",
      notAvailable = "This form is not available.",
      tooManyTitle = "Too many submissions",
      tooMany = "Too many submissions were sent. Wait a moment, then try again.",
      tooLargeTitle = "Too large",
      tooLarge = "The form sent more than it may. Shorten your answers and try again.",
      badRequestTitle = "Could not be read",
      badRequest = "The form could not be read. Reload the page and try again.",
      tokenRequired = "This form can only be sent from its own page.",
      notAllowedTitle = "Not allowed",
      notAllowed = "This form cannot be sent from this page.",
      unavailableTitle = "Unavailable",
      unavailable = "Your answers could not be sent right now. Try again later.",
      expiredNotice = "This form expired before it was sent. Check your answers and send them again.",
      changedNotice = "This form has changed since you opened it. Read it again before you send your answers.",
      conflictTitle = "Already sent",
      conflict = "This form was already sent with other answers. Reload the page to answer again.",
      staleTitle = "Out of date",
      stale = "This form is out of date. Reload the page, read it again and send your answers.",
      problemsTitle = "Some answers need attention",
      problemsIntro = "Your answers were not sent.",
      goBack = "Go back, correct these answers and send the form again.",
      answerRequired = "This question needs an answer.",
      answerWrongKind = "This answer is not in the expected form.",
      answerOutOfBounds = "This answer is outside the allowed range.",
      answerUnknownOption = "Choose one of the listed options.",
      answerBadFormat = "This answer is not in the expected format.",
      unknownField = "The form sent a field it does not have.",
      generalProblem = "This answer could not be accepted."
    }

-- Glossary: send = 送信, required = 必須, form = フォーム,
-- answer = 回答, question = 質問, page = ページ.
japanese :: Wording
japanese =
  Wording
    { pageTitle = "フォーム",
      attribution = attributionStatement Japanese,
      retention = \days -> "回答は送信後" <> Text.pack (show days) <> "日間保存され、その後削除されます。",
      requiredMarker = "（必須）",
      yesLabel = "はい",
      noLabel = "いいえ",
      submitLabel = "送信",
      backLabel = "戻る",
      nextLabel = "次へ",
      progressTemplate = "{pages}ページ中{page}ページ目",
      decoyLabel = "この欄は空欄のままにしてください。",
      workPending = "フォームを準備しています…",
      workNeedsScript = "このフォームを送信するにはJavaScriptが必要です。",
      confirmationTitle = "ありがとうございます",
      confirmation = "回答を受け付けました。",
      notAvailableTitle = "利用できません",
      notAvailable = "このフォームは利用できません。",
      tooManyTitle = "送信回数の上限",
      tooMany = "送信回数が上限に達しました。しばらく待ってから、もう一度お試しください。",
      tooLargeTitle = "送信内容が大きすぎます",
      tooLarge = "送信内容が上限を超えています。回答を短くして、もう一度お試しください。",
      badRequestTitle = "読み取れませんでした",
      badRequest = "フォームを読み取れませんでした。ページを再読み込みして、もう一度お試しください。",
      tokenRequired = "このフォームは専用のページからのみ送信できます。",
      notAllowedTitle = "送信できません",
      notAllowed = "このページからこのフォームを送信することはできません。",
      unavailableTitle = "現在利用できません",
      unavailable = "現在、回答を送信できません。時間をおいて、もう一度お試しください。",
      expiredNotice = "送信前にフォームの有効期限が切れました。回答を確認してから、もう一度送信してください。",
      changedNotice = "開いた後にフォームが変更されました。内容を確認してから、回答を送信してください。",
      conflictTitle = "送信済みです",
      conflict = "このフォームは別の回答ですでに送信されています。再度回答するには、ページを再読み込みしてください。",
      staleTitle = "フォームが古くなっています",
      stale = "このフォームの内容は古くなっています。ページを再読み込みし、内容を確認してから回答を送信してください。",
      problemsTitle = "確認が必要な回答があります",
      problemsIntro = "回答は送信されませんでした。",
      goBack = "前のページに戻り、該当する回答を修正してから、もう一度送信してください。",
      answerRequired = "この質問には回答が必要です。",
      answerWrongKind = "回答を想定された種類の値として読み取れません。",
      answerOutOfBounds = "回答が許容範囲を外れています。",
      answerUnknownOption = "表示されている選択肢から選んでください。",
      answerBadFormat = "回答が指定された書式に合っていません。",
      unknownField = "フォームにない項目が送信されました。",
      generalProblem = "この回答は受け付けられませんでした。"
    }

problemSentence :: Wording -> Text -> Text
problemSentence wording code =
  maybe wording.generalProblem ($ wording) (lookup code problemFields)

problemCodes :: [Text]
problemCodes = map fst problemFields

problemFields :: [(Text, Wording -> Text)]
problemFields =
  [ ("answer_required", (.answerRequired)),
    ("answer_wrong_kind", (.answerWrongKind)),
    ("answer_out_of_bounds", (.answerOutOfBounds)),
    ("answer_unknown_option", (.answerUnknownOption)),
    ("answer_bad_format", (.answerBadFormat)),
    ("unknown_field", (.unknownField))
  ]
