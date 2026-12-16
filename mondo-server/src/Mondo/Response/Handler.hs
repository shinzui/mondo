module Mondo.Response.Handler
  ( subjectResponseHandlers,
    linkResponseHandlers,
    linkInvitationPreview,
    refusedSubjectResponse,
    refusedResponse,
  )
where

import Control.Monad.IO.Class (liftIO)
import Data.Aeson (encode, fromJSON, toJSON)
import Data.Aeson qualified as Aeson
import Data.ByteString.Lazy qualified as Lazy
import Data.List (sortOn)
import Data.List.NonEmpty qualified as NonEmpty
import Data.Map.Strict qualified as Map
import Data.Text (Text)
import Data.Text qualified as Text
import Data.Text.Encoding qualified as Text
import Hasql.Transaction qualified as Tx
import Kiroku.Store.Transaction (runTransaction)
import Mondo.Api.Problem qualified as Problem
import Mondo.App.Config (AppConfig (..))
import Mondo.Instrument.AuthoringApi (JsonObject (..))
import Mondo.Instrument.Definition
import Mondo.Instrument.Identity (IdentityPolicy (..), identityPolicyText, instrumentIdText)
import Mondo.Invitation.Api qualified as InvitationApi
import Mondo.Invitation.Command (CommandId, invitationIdText, parseInvitationId)
import Mondo.Invitation.Handler (InvitationRuntime (..), admissionProblem, invitationResponse)
import Mondo.Invitation.Link (parseLinkToken, resolveLink)
import Mondo.Invitation.Persistence qualified as Invitation (InvitationRow (..))
import Mondo.Postgres.Runner (runStore)
import Mondo.Receipt
import Mondo.Removal (parseRemovalId, readRemoval, removalIdText)
import Mondo.Removal.Api qualified as RemovalApi
import Mondo.Response.Admission
import Mondo.Response.Answer (AnswerProblem (..))
import Mondo.Response.Api qualified as Api
import Mondo.Response.Authoring
import Mondo.Response.Fold (ResponseHistory (..))
import Mondo.Response.Identity (CollectionMode (ViaApi), ResponseId, RunReference (..), collectionModeText, parseCollectionMode, parseRunReference, responseIdText)
import Mondo.Response.Opening qualified as Opening
import Mondo.Response.Participation (participationText)
import Mondo.Response.Path qualified as Path
import Mondo.Response.Preview
import Mondo.Response.Reservation qualified as Store
import Mondo.Response.Withdrawal (withdrawRespondentResponse)
import Mondo.Server.Seam (withReceipt)
import Mondo.Subject (Caller)
import Servant.Server (Handler)
import Servant.Server.Generic (AsServerT)

subjectResponseHandlers :: InvitationRuntime -> Caller -> Text -> Api.SubjectResponseApi (AsServerT Handler)
subjectResponseHandlers runtime caller rawInvitation =
  let access = pure $ either (const (Left Problem.InvalidRequest)) (Right . SubjectAccess caller) (parseInvitationId rawInvitation)
   in Api.SubjectResponseApi
        { invitationPreview = preview runtime access,
          response = responseHandlers runtime access
        }

linkResponseHandlers :: InvitationRuntime -> Maybe InvitationApi.MondoLink -> Api.ResponseApi (AsServerT Handler)
linkResponseHandlers runtime header = responseHandlers runtime (linkAccess runtime header)

linkInvitationPreview :: InvitationRuntime -> Maybe InvitationApi.MondoLink -> Handler (Problem.Result InvitationApi.InvitationPreview)
linkInvitationPreview runtime header = preview runtime (linkAccess runtime header)

linkAccess :: InvitationRuntime -> Maybe InvitationApi.MondoLink -> IO (Either Problem.ProblemCode RespondentAccess)
linkAccess runtime header =
  case header >>= parseLinkToken . (.credentialBytes) of
    Nothing -> pure (Left Problem.LinkNotFound)
    Just token -> do
      resolved <- runStore runtime.config.store (runTransaction (resolveLink token))
      pure $ case resolved of
        Right (Just identity) -> Right (LinkAccess identity)
        Right Nothing -> Left Problem.LinkNotFound
        Left _ -> Left Problem.DependencyUnavailable

preview :: InvitationRuntime -> IO (Either Problem.ProblemCode RespondentAccess) -> Handler (Problem.Result InvitationApi.InvitationPreview)
preview runtime getAccess =
  liftIO $
    getAccess >>= \case
      Left refusal -> pure (Problem.resultFor refusal)
      Right access -> do
        result <- readResponsePreview runtime.config access
        pure $ either (Problem.resultFor . admissionFailure) (Problem.Success . renderPreview) result

renderPreview :: ResponsePreview -> InvitationApi.InvitationPreview
renderPreview document =
  let policy = document.invitation.identityPolicy
      attribution = case policy of
        Attributed -> "The instrument owner can see who submitted linked answers."
        Confidential -> "The instrument owner cannot link answers to your identity."
        Anonymous -> "Answers are collected without your identity."
   in InvitationApi.InvitationPreview
        (invitationResponse True document.invitation)
        document.title
        (identityPolicyText policy)
        attribution
        document.invitation.voluntary
        document.retentionDays
        document.consentText
        (participationText document.participation)

responseHandlers :: InvitationRuntime -> IO (Either Problem.ProblemCode RespondentAccess) -> Api.ResponseApi (AsServerT Handler)
responseHandlers runtime getAccess =
  Api.ResponseApi
    { readResponse = withAccess render,
      openResponse = \rawKey request ->
        withAccess $ \access ->
          case (rawKey >>= parseRequestKey, maybe (Just ViaApi) parseCollectionMode request.collectionMode, parseRunReference request.runReference) of
            (Just key, Just mode, Just runReference) ->
              let values = [maybe "" (Text.pack . show) request.acknowledgedRevision, collectionModeText mode, maybe "" id runReference.value]
               in mutate access key "open-response" values $ \claim ->
                    let claimOpen command response =
                          either (const (Left OpenReceiptConflict)) Right <$> claim command response
                     in fmap (either (Left . AdmissionFailed) Right) $
                          Opening.openResponse runtime.config access request.acknowledgedRevision mode runReference claimOpen
            _ -> pure (Problem.resultFor Problem.InvalidRequest),
      saveResponse = \rawKey request ->
        withAccess $ \access ->
          case (rawKey >>= parseRequestKey, fromJSON (toJSON (map (.value) request.answers))) of
            (Just key, Aeson.Success patch) ->
              let stablePatch = Path.AnswerPatch (sortOn (.questionId) patch.entries)
                  values = [Text.pack (show request.expectedSaveCount), encodedPatch stablePatch]
               in mutate access key "save-response" values $ \claim ->
                    saveRespondentAnswers runtime.config access request.expectedSaveCount patch claim
            _ -> pure (Problem.resultFor Problem.InvalidRequest),
      submitResponse = \rawKey request ->
        withAccess $ \access ->
          case rawKey >>= parseRequestKey of
            Nothing -> pure (Problem.resultFor Problem.InvalidRequest)
            Just key ->
              mutate access key "submit-response" [Text.pack (show request.expectedSaveCount)] $ \claim ->
                submitRespondentResponse runtime.config access request.expectedSaveCount claim,
      withdrawResponse = \rawKey ->
        withAccess $ \access ->
          case rawKey >>= parseRequestKey of
            Nothing -> pure (Problem.resultFor Problem.InvalidRequest)
            Just key -> withdraw access key
    }
  where
    encodedPatch = Text.decodeUtf8 . Lazy.toStrict . encode

    withAccess :: (RespondentAccess -> IO (Problem.Result a)) -> Handler (Problem.Result a)
    withAccess action = liftIO (getAccess >>= either (pure . Problem.resultFor) action)

    render access = either renderProblem (Problem.Success . renderDocument) <$> readRespondentDocument runtime.config access

    mutate :: RespondentAccess -> RequestKey -> Text -> [Text] -> ((CommandId -> ResponseId -> Tx.Transaction (Either ResponseProblem ())) -> IO (Either ResponseProblem a)) -> IO (Problem.Result Api.RespondentResponse)
    mutate access key operation values run = do
      admitted <- runStore runtime.config.store (runTransaction (authenticateInvitation access))
      case admitted of
        Right (Right _) -> withAuthorizedReceipt access key operation values run
        Right (Left refusal) -> pure (Problem.resultFor (admissionFailure refusal))
        Left _ -> pure (Problem.resultFor Problem.DependencyUnavailable)

    withAuthorizedReceipt ::
      RespondentAccess ->
      RequestKey ->
      Text ->
      [Text] ->
      ((CommandId -> ResponseId -> Tx.Transaction (Either ResponseProblem ())) -> IO (Either ResponseProblem a)) ->
      IO (Problem.Result Api.RespondentResponse)
    withAuthorizedReceipt access key operation values run =
      let invitation = accessInvitation access
          input = ReceiptInput (receiptActor access) key operation (Just (invitationIdText invitation)) values
          claim command response = do
            claimed <- claimReceipt runtime.keys runtime.window input command (responseIdText response)
            pure $ case claimed of
              Claimed -> Right ()
              ExistingReceipt -> Left ResponseReceiptConflict
          recover receipt =
            readRespondentDocument runtime.config access >>= \case
              Left refusal -> pure (renderProblem refusal)
              Right document
                | responseIdText document.record.responseId == receipt.resourceId -> pure (Problem.Success (renderDocument document))
                | otherwise -> pure (Problem.resultFor Problem.ResponseNotFound)
       in withReceipt
            runtime.config
            runtime.keys
            input
            Problem.resultFor
            (run claim)
            (either (pure . renderProblem) (const (render access)))
            recover

    withdraw access key = do
      admitted <- runStore runtime.config.store (runTransaction (authenticateInvitation access))
      case admitted of
        Right (Right _) ->
          let input = ReceiptInput (receiptActor access) key "withdraw-response" (Just (invitationIdText (accessInvitation access))) []
              claim command job = (== Claimed) <$> claimReceipt runtime.keys runtime.window input command (removalIdText job)
              accepted = Problem.Success . RemovalApi.RemovalAccepted . removalIdText
              recover receipt = case parseRemovalId receipt.resourceId of
                Left _ -> pure (Problem.resultFor Problem.RemovalNotFound)
                Right job -> do
                  live <- runStore runtime.config.store $ runTransaction $ do
                    current <- authenticateInvitation access
                    traverse (const (readRemoval job)) current
                  pure $ case live of
                    Right (Right (Just _)) -> accepted job
                    Right (Right Nothing) -> Problem.resultFor Problem.RemovalNotFound
                    Right (Left refusal) -> Problem.resultFor (admissionFailure refusal)
                    Left _ -> Problem.resultFor Problem.DependencyUnavailable
           in withReceipt
                runtime.config
                runtime.keys
                input
                Problem.resultFor
                (withdrawRespondentResponse runtime.config access claim)
                (pure . either renderProblem accepted)
                recover
        Right (Left refusal) -> pure (Problem.resultFor (admissionFailure refusal))
        Left _ -> pure (Problem.resultFor Problem.DependencyUnavailable)

receiptActor :: RespondentAccess -> ReceiptActor
receiptActor access = case access of
  SubjectAccess caller _ -> BearerActor caller
  LinkAccess _ -> LinkActor (accessInvitation access)

renderDocument :: RespondentDocument -> Api.RespondentResponse
renderDocument document =
  let known = document.history.answers
      usedPath = maybe (Path.computePath document.definition (Path.visibleAnswers known)) id document.history.submittedPath
      questionsById = Map.fromList [(question.questionId, question) | question <- (validatedDefinition document.definition).questions]
      present step = Api.ReviewedStep (questionIdText step.questionId) step.asked (Path.pathReasonText step.reason)
      asked =
        [ let (answer, blank) = case Map.lookup step.questionId known of
                Just (Path.Given value) -> (Just (JsonObject (toJSON value)), False)
                Just Path.Blank -> (Nothing, True)
                Nothing -> (Nothing, False)
           in Api.AskedQuestion (questionIdText question.questionId) question.prompt (JsonObject (toJSON question.domain)) question.required answer blank
        | step <- usedPath.steps,
          step.asked,
          Just question <- [Map.lookup step.questionId questionsById]
        ]
      (state, next) = case document.record.state of
        Store.InProgress -> ("in_progress", questionIdText <$> Path.nextQuestion usedPath known)
        Store.Submitted -> ("submitted", Nothing)
        Store.Expired -> ("expired", Nothing)
        Store.Withdrawn -> ("withdrawn", Nothing)
   in Api.RespondentResponse
        (responseIdText document.record.responseId)
        (instrumentIdText document.record.instrumentId)
        document.record.revision
        state
        document.record.saveCount
        asked
        (map present usedPath.steps)
        next

renderProblem :: ResponseProblem -> Problem.Result a
renderProblem = \case
  AdmissionFailed refusal -> Problem.resultFor (admissionFailure refusal)
  AnswerValidationFailed problems -> Problem.resultWithProblems Problem.AnswerInvalid (Just (map problemItem (NonEmpty.toList problems)))
  SubmissionIncomplete problems -> Problem.resultWithProblems Problem.ResponseIncomplete (Just (map problemItem (NonEmpty.toList problems)))
  ReviewedResponseChanged -> Problem.resultFor Problem.ResponseChanged
  ResponseReceiptConflict -> Problem.resultFor Problem.RequestKeyConflict
  ResponseDependencyUnavailable -> Problem.resultFor Problem.DependencyUnavailable
  where
    problemItem problem = Problem.ProblemItem (Just (questionIdText problem.questionId)) problem.code

admissionFailure :: ResponseAdmission -> Problem.ProblemCode
admissionFailure = \case
  RespondentInvitationMissing -> Problem.InvitationNotFound
  RespondentLinkMissing -> Problem.LinkNotFound
  InvitationAdmissionRefused refusal -> admissionProblem refusal
  ResponseAbsent -> Problem.ResponseNotFound
  ResponseEnded -> Problem.ResponseEnded
  ResponseAdmissionUnavailable -> Problem.DependencyUnavailable
  RunReferenceRequired -> Problem.RunReferenceRequired
  RevisionAcknowledgementRequired -> Problem.RevisionAcknowledgementRequired
  ResponseRevisionMismatch -> Problem.ResponseRevisionMismatch
  OpenReceiptConflict -> Problem.RequestKeyConflict

refusedSubjectResponse :: Problem.ProblemCode -> Api.SubjectResponseApi (AsServerT Handler)
refusedSubjectResponse reason =
  Api.SubjectResponseApi {invitationPreview = pure (Problem.resultFor reason), response = refusedResponse reason}

refusedResponse :: Problem.ProblemCode -> Api.ResponseApi (AsServerT Handler)
refusedResponse reason =
  Api.ResponseApi
    { readResponse = pure (Problem.resultFor reason),
      openResponse = \_ _ -> pure (Problem.resultFor reason),
      saveResponse = \_ _ -> pure (Problem.resultFor reason),
      submitResponse = \_ _ -> pure (Problem.resultFor reason),
      withdrawResponse = \_ -> pure (Problem.resultFor reason)
    }
