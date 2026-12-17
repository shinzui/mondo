module Mondo.Response.Authoring
  ( ResponseProblem (..),
    RespondentDocument (..),
    readRespondentDocument,
    saveRespondentAnswers,
    submitRespondentResponse,
  )
where

import Data.List.NonEmpty (NonEmpty (..))
import Data.Time (getCurrentTime)
import Hasql.Transaction qualified as Tx
import Kiroku.Store.Transaction (runTransaction)
import Mondo.App.Config (AppConfig (..))
import Mondo.App.Settings (Limits (..), Settings (..))
import Mondo.Generated.Nominals (CommandId)
import Mondo.Instrument.Command (mintCommandId)
import Mondo.Instrument.Definition
import Mondo.Instrument.Persistence (RevisionRow (..), loadRevision)
import Mondo.Integration.Producer (prepareResponseSubmitted)
import Mondo.Invitation.Persistence qualified as Invitation
import Mondo.Postgres.Runner (runStore)
import Mondo.Response.Admission
import Mondo.Response.Answer (AnswerProblem)
import Mondo.Response.Command hiding (ResponseEnded)
import Mondo.Response.Command qualified as Domain
import Mondo.Response.Fold
import Mondo.Response.Identity (ResponseId)
import Mondo.Response.Path
import Mondo.Response.Reservation qualified as Response
import Numeric.Natural (Natural)

data ResponseProblem
  = AdmissionFailed !ResponseAdmission
  | AnswerValidationFailed !(NonEmpty AnswerProblem)
  | SubmissionIncomplete !(NonEmpty AnswerProblem)
  | ReviewedResponseChanged
  | ResponseReceiptConflict
  | ResponseDependencyUnavailable
  deriving stock (Eq, Show)

data RespondentDocument = RespondentDocument
  { invitation :: !Invitation.InvitationRow,
    record :: !Response.ResponseRecord,
    definition :: !ValidDefinition,
    history :: !ResponseHistory
  }
  deriving stock (Eq)

readRespondentDocument :: AppConfig -> RespondentAccess -> IO (Either ResponseProblem RespondentDocument)
readRespondentDocument config access = go (4 :: Int)
  where
    go 0 = pure (Left ReviewedResponseChanged)
    go retries = do
      authorizable <- runStore config.store $ runTransaction $ do
        credentials <- readerReservation access
        case credentials of
          Left refusal -> pure (Left (AdmissionFailed refusal))
          Right (invitation, row) -> do
            revision <- loadRevision row.instrumentId row.revision
            pure $ case revision of
              Just persisted -> Right (invitation, row, persisted)
              Nothing -> Left ResponseDependencyUnavailable
      case authorizable of
        Left _ -> pure (Left ResponseDependencyUnavailable)
        Right (Left problem) -> pure (Left problem)
        Right (Right (invitation, record, revision)) -> do
          loaded <- loadResponseHistory config record
          -- Publication already validated the immutable definition. Current
          -- configuration caps apply to new submissions and authoring.
          let persistedLimits = Limits maxBound maxBound maxBound maxBound maxBound maxBound maxBound maxBound
              verified = validateDefinition persistedLimits invitation.identityPolicy revision.definition
          again <- runStore config.store (runTransaction (readerReservation access))
          case (again, loaded, verified) of
            (Right (Left refusal), _, _) -> pure (Left (AdmissionFailed refusal))
            (Right (Right (_, current)), _, _) | current /= record -> go (retries - 1)
            (Right (Right (currentInvitation, _)), Just history, Right definition) ->
              pure (Right (RespondentDocument currentInvitation record definition history))
            _ -> pure (Left ResponseDependencyUnavailable)

saveRespondentAnswers ::
  AppConfig ->
  RespondentAccess ->
  Natural ->
  AnswerPatch ->
  (CommandId -> ResponseId -> Tx.Transaction (Either ResponseProblem ())) ->
  IO (Either ResponseProblem Natural)
saveRespondentAnswers config access expected patch claim = do
  current <- readRespondentDocument config access
  case current of
    Left problem -> pure (Left problem)
    Right document
      | document.record.state /= Response.InProgress -> pure (Left (AdmissionFailed ResponseEnded))
      | document.record.saveCount /= expected -> pure (Left ReviewedResponseChanged)
      | otherwise -> case normalizePatch config.settings.limits document.definition document.history.answers patch of
          Left problems -> pure (Left (AnswerValidationFailed problems))
          Right effective -> append document.record.responseId effective
  where
    append response effective = do
      minted <- mintCommandId
      at <- getCurrentTime
      case minted of
        Left _ -> pure (Left ResponseDependencyUnavailable)
        Right identifier -> do
          let command = SaveAnswers (SaveAnswersData response effective expected identifier at)
              guard = do
                live <- writeReservation access
                case live of
                  Left refusal -> pure (Left (AdmissionFailed refusal))
                  Right (_, Response.Reserved current)
                    | current.responseId == response && current.saveCount == expected -> claim identifier response
                    | otherwise -> pure (Left ReviewedResponseChanged)
                  _ -> pure (Left ResponseDependencyUnavailable)
          decision <- runResponseCommand config command guard
          case decision of
            ResponseAccepted -> pure (Right (expected + 1))
            ResponseRefused ResponseChanged -> pure (Left ReviewedResponseChanged)
            ResponseRefused Domain.ResponseEnded -> Left <$> responseEnded config access
            ResponseGuardRefused problem -> pure (Left problem)
            _ -> pure (Left ResponseDependencyUnavailable)

submitRespondentResponse ::
  AppConfig ->
  RespondentAccess ->
  Natural ->
  (CommandId -> ResponseId -> Tx.Transaction (Either ResponseProblem ())) ->
  IO (Either ResponseProblem ())
submitRespondentResponse config access expected claim =
  readRespondentDocument config access >>= \case
    Left problem -> pure (Left problem)
    Right document
      | document.record.saveCount /= expected -> pure (Left ReviewedResponseChanged)
      | document.record.state == Response.Submitted -> pure (Right ())
      | otherwise -> case submissionProblems config.settings.limits document.definition document.history.answers of
          first : rest -> pure (Left (SubmissionIncomplete (first :| rest)))
          [] -> submit document
  where
    submit document = do
      minted <- mintCommandId
      at <- getCurrentTime
      case minted of
        Left _ -> pure (Left ResponseDependencyUnavailable)
        Right identifier -> do
          let response = document.record.responseId
              path = computePath document.definition (visibleAnswers document.history.answers)
              request = SubmitResponseData response path expected identifier at
          pending <- prepareResponseSubmitted document.history.opening request
          case pending of
            Left _ -> pure (Left ResponseDependencyUnavailable)
            Right enqueue -> do
              let guard = do
                    live <- writeReservation access
                    case live of
                      Left refusal -> pure (Left (AdmissionFailed refusal))
                      Right (_, Response.Reserved current)
                        | current.responseId == response && current.saveCount == expected ->
                            claim identifier response >>= either (pure . Left) (\() -> enqueue >> pure (Right ()))
                        | otherwise -> pure (Left ReviewedResponseChanged)
                      _ -> pure (Left ResponseDependencyUnavailable)
              decision <- runResponseCommand config (SubmitResponse request) guard
              case decision of
                ResponseAccepted -> pure (Right ())
                ResponseSilent _ -> confirmSubmitted
                ResponseRefused ResponseChanged -> pure (Left ReviewedResponseChanged)
                ResponseRefused Domain.ResponseEnded -> Left <$> responseEnded config access
                ResponseGuardRefused (AdmissionFailed _) -> confirmSubmitted
                ResponseGuardRefused problem -> pure (Left problem)
                _ -> pure (Left ResponseDependencyUnavailable)

    confirmSubmitted =
      readRespondentDocument config access >>= \case
        Right current | current.record.state == Response.Submitted && current.record.saveCount == expected -> pure (Right ())
        Left problem -> pure (Left problem)
        _ -> pure (Left ReviewedResponseChanged)

responseEnded :: AppConfig -> RespondentAccess -> IO ResponseProblem
responseEnded config access = do
  live <- runStore config.store (runTransaction (readerReservation access))
  pure $ case live of
    Right (Left refusal) -> AdmissionFailed refusal
    Right (Right _) -> AdmissionFailed ResponseEnded
    Left _ -> ResponseDependencyUnavailable
