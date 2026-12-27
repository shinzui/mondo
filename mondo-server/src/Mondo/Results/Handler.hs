module Mondo.Results.Handler (instrumentResultsHandlers, responseResultHandler, refusedResults) where

import Control.Monad.IO.Class (liftIO)
import Data.Aeson (toJSON)
import Data.Text (Text)
import Data.Time (UTCTime, diffUTCTime, nominalDay)
import Mondo.Api.Problem qualified as Problem
import Mondo.App.Config (AppConfig)
import Mondo.Instrument.AuthoringApi (JsonObject (..))
import Mondo.Instrument.Definition (Question (..), parseQuestionId, questionIdText)
import Mondo.Instrument.Identity (instrumentIdText, parseInstrumentId)
import Mondo.Invitation.Command (invitationIdText)
import Mondo.Response.Api (ReviewedStep (..))
import Mondo.Response.Identity (parseResponseId, responseIdText)
import Mondo.Response.Participation (participationText)
import Mondo.Response.Path qualified as Path
import Mondo.Results.Api qualified as Api
import Mondo.Results.Intake qualified as Intake
import Mondo.Results.Policy (ProgressTotals (..))
import Mondo.Results.Progress qualified as Progress
import Mondo.Results.Query qualified as Results
import Mondo.Results.Reader (ResultsError (..))
import Mondo.Results.Responses qualified as Responses
import Mondo.Subject (Caller)
import Numeric.Natural (Natural)
import Relay.Pagination (Direction (..), PageRequest (..))
import Relay.Pagination.Servant (RelayPageError (..))
import Servant.Server (Handler)
import Servant.Server.Generic (AsServerT)

instrumentResultsHandlers :: AppConfig -> Caller -> Text -> Api.InstrumentResultsApi (AsServerT Handler)
instrumentResultsHandlers config caller raw =
  case parseInstrumentId raw of
    Left _ -> refusedResults Problem.InstrumentNotFound
    Right instrument ->
      Api.InstrumentResultsApi
        { instrumentProgress = liftIO (result renderProgress <$> Progress.instrumentProgress config caller instrument),
          instrumentIntake = \from to ->
            if to <= from || diffUTCTime to from > 31 * nominalDay
              then pure (Problem.resultFor Problem.InvalidRequest)
              else liftIO (result (renderIntake raw from to) <$> Intake.instrumentIntake config caller instrument from to),
          instrumentInvitations = \request -> liftIO (page (fmap renderInvitation) request <$> Progress.instrumentInvitations config caller instrument request),
          instrumentResults = \revision request -> liftIO (page (renderResults raw) request <$> Results.instrumentResults config caller instrument revision request),
          openAnswers = \question revision request ->
            case parseQuestionId question of
              Left _ -> pure (Api.ResultsPageMissing (Problem.problemFor Problem.ResultQuestionNotFound))
              Right identifier -> liftIO (page (renderAnswers raw) request <$> Results.openAnswers config caller instrument identifier revision request),
          instrumentResponses = \revision request ->
            liftIO (page (renderProgram raw) request <$> Responses.instrumentResponses config caller instrument revision request)
        }

refusedResults :: Problem.ProblemCode -> Api.InstrumentResultsApi (AsServerT Handler)
refusedResults reason =
  Api.InstrumentResultsApi
    { instrumentProgress = pure (Problem.resultFor reason),
      instrumentIntake = \_ _ -> pure (Problem.resultFor reason),
      instrumentInvitations = \_ -> refusePage,
      instrumentResults = \_ _ -> refusePage,
      openAnswers = \_ _ _ -> refusePage,
      instrumentResponses = \_ _ -> refusePage
    }
  where
    refusePage :: Handler (Api.ResultsPage a)
    refusePage = pure (Api.ResultsPageMissing (Problem.problemFor reason))

responseResultHandler :: AppConfig -> Caller -> Text -> Handler (Problem.Result Api.OwnerResponse)
responseResultHandler config caller response =
  case parseResponseId response of
    Left _ -> pure (Problem.resultFor Problem.ResponseNotFound)
    Right identifier -> liftIO (result (uncurry renderOwnerResponse) <$> Responses.responseResult config caller identifier)

result :: (a -> b) -> Either ResultsError a -> Problem.Result b
result render = either (Problem.resultFor . resultsProblem) (Problem.Success . render)

page :: (a -> b) -> PageRequest -> Either ResultsError a -> Api.ResultsPage b
page render request = \case
  Right value -> Api.ResultsPageOk (render value)
  Left InvalidResultsCursor ->
    Api.ResultsPageBadRequest (RelayPageError "invalid_cursor" "Cursor does not match the selected results scope." False (Just cursorParameter))
  Left ContinuationRevisionRequired ->
    Api.ResultsPageBadRequest (RelayPageError "invalid_cursor" "Include the revision returned by the first page." False (Just "revision"))
  Left ResultsUnavailable -> Api.ResultsPageUnavailable (Problem.problemFor Problem.DependencyUnavailable)
  Left failure -> Api.ResultsPageMissing (Problem.problemFor (resultsProblem failure))
  where
    cursorParameter = case request.direction of
      Forward -> "after"
      Backward -> "before"

resultsProblem :: ResultsError -> Problem.ProblemCode
resultsProblem = \case
  MissingInstrument -> Problem.InstrumentNotFound
  MissingResponse -> Problem.ResponseNotFound
  MissingQuestion -> Problem.ResultQuestionNotFound
  MissingRevision -> Problem.ResultRevisionNotFound
  InvalidResultsCursor -> Problem.InvalidRequest
  ContinuationRevisionRequired -> Problem.InvalidRequest
  ResultsUnavailable -> Problem.DependencyUnavailable

renderProgress :: ProgressTotals -> Api.ProgressResult
renderProgress totals = Api.ProgressResult totals.asked totals.started totals.submitted totals.notSubmitted totals.visitorSubmissions

renderIntake :: Text -> UTCTime -> UTCTime -> Intake.IntakeReport -> Api.IntakeReport
renderIntake instrument from to report =
  Api.IntakeReport
    { instrumentId = instrument,
      from,
      to,
      accepted = report.accepted,
      hours = [Api.IntakeHour row.hour row.accepted row.outcomes | row <- report.hours]
    }

renderInvitation :: Progress.InvitationProgress -> Api.InvitationResult
renderInvitation row =
  Api.InvitationResult (invitationIdText row.invitationId) row.revision row.respondentKind row.subject row.invitationState (participationText row.participation) row.issuedAt

renderResults :: Text -> Results.InstrumentResults -> Api.InstrumentResults
renderResults instrument source =
  Api.InstrumentResults instrument source.revision source.throughPosition source.withheld source.responses (renderQuestion <$> source.questions)
  where
    renderQuestion question =
      let Question {questionId, prompt, domain} = question.question
       in Api.QuestionResult (questionIdText questionId) prompt (JsonObject (toJSON domain)) (maybe True (const False) question.metrics) (renderMetrics <$> question.metrics)
    renderMetrics metrics =
      Api.ResultMetrics metrics.answered metrics.blank metrics.skipped (map renderBucket <$> metrics.counts) (JsonObject <$> metrics.summary) (map renderZero metrics.zeroRanges)
    renderBucket bucket = Api.AnswerBucket (Api.BucketValue bucket.value) bucket.count
    renderZero range = Api.ZeroRange range.low range.high

renderAnswers :: Text -> Results.OpenAnswerPage -> Api.OpenAnswerPage
renderAnswers instrument source =
  Api.OpenAnswerPage instrument source.revision source.throughPosition source.withheld (renderAnswer <$> source.answers)
  where
    renderAnswer row = Api.OpenAnswer (responseIdText row.responseId) row.revision row.respondentKind row.subject row.submittedAt (JsonObject row.answer)

renderProgram :: Text -> Responses.ResponsePage -> Api.ProgramResponsePage
renderProgram instrument source =
  Api.ProgramResponsePage instrument source.revision source.throughPosition source.withheld (renderOwnerResponse source.throughPosition <$> source.responses)

renderOwnerResponse :: Maybe Natural -> Responses.AttributedResponse -> Api.OwnerResponse
renderOwnerResponse position row =
  Api.OwnerResponse
    (responseIdText row.responseId)
    (instrumentIdText row.instrumentId)
    row.revision
    position
    row.respondentKind
    row.subject
    row.recipientReference
    row.collectionMode
    row.runReference
    row.submittedAt
    (JsonObject (toJSON row.definition))
    (map renderStep row.path.steps)
    (JsonObject . toJSON <$> row.answers)
  where
    renderStep step = ReviewedStep (questionIdText step.questionId) step.asked (Path.pathReasonText step.reason)
