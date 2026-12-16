module Mondo.Response.Authoring
  ( ResponseProblem (..),
    RespondentDocument (..),
    readRespondentDocument,
    saveRespondentAnswers,
  )
where

import Data.List.NonEmpty (NonEmpty)
import Data.Time (getCurrentTime)
import Hasql.Transaction qualified as Tx
import Kiroku.Store.Transaction (runTransaction)
import Mondo.App.Config (AppConfig (..))
import Mondo.App.Settings (Limits (..), Settings (..))
import Mondo.Instrument.Command (mintCommandId)
import Mondo.Instrument.Definition
import Mondo.Instrument.Persistence (RevisionRow (..), loadRevision)
import Mondo.Invitation.Persistence qualified as Invitation
import Mondo.Postgres.Runner (runStore)
import Mondo.Response.Admission
import Mondo.Response.Answer (AnswerProblem)
import Mondo.Response.Command
import Mondo.Response.Fold
import Mondo.Response.Identity (ResponseId)
import Mondo.Response.Path
import Mondo.Response.Reservation qualified as Response
import Numeric.Natural (Natural)

data ResponseProblem
  = AdmissionFailed !ResponseAdmission
  | AnswerValidationFailed !(NonEmpty AnswerProblem)
  | ReviewedResponseChanged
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
          let persistedLimits = Limits maxBound maxBound maxBound maxBound maxBound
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
  (ResponseId -> Tx.Transaction (Either ResponseProblem ())) ->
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
                    | current.responseId == response && current.saveCount == expected -> claim response
                    | otherwise -> pure (Left ReviewedResponseChanged)
                  _ -> pure (Left ResponseDependencyUnavailable)
          decision <- runResponseCommand config command guard
          pure $ case decision of
            ResponseAccepted -> Right (expected + 1)
            ResponseRefused ResponseChanged -> Left ReviewedResponseChanged
            ResponseGuardRefused problem -> Left problem
            _ -> Left ResponseDependencyUnavailable
