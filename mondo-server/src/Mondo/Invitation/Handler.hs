module Mondo.Invitation.Handler
  ( audienceHandler,
    InvitationRuntime (..),
    invitationResponse,
    admissionProblem,
    myInvitationsHandler,
  )
where

import Control.Monad.IO.Class (liftIO)
import Data.Text (Text)
import Data.Time (NominalDiffTime)
import Mondo.Api.Problem qualified as Problem
import Mondo.App.Config (AppConfig (..))
import Mondo.App.Settings (Limits (..), Settings (..))
import Mondo.Instrument.Identity (instrumentIdText, parseInstrumentId)
import Mondo.Invitation.Api qualified as Api
import Mondo.Invitation.Audience qualified as Audience
import Mondo.Invitation.Command (invitationIdText)
import Mondo.Invitation.Persistence
import Mondo.Invitation.Precondition
import Mondo.Invitation.ReadModel (InvitationViewRow (..), queryMyInvitations)
import Mondo.Postgres.Runner (runStore)
import Mondo.Receipt (ReceiptKeyring, parseRequestKey)
import Mondo.Response.Participation (participationText)
import Mondo.Subject (Caller, SubjectKind (..), parseSubjectRef, subjectKindText, subjectRefText)
import Relay.Pagination (Direction (..), PageRequest (..))
import Relay.Pagination.Servant (RelayPageError (..))
import Servant.Server (Handler)

data InvitationRuntime = InvitationRuntime
  { config :: !AppConfig,
    keys :: !ReceiptKeyring,
    window :: !NominalDiffTime
  }

audienceHandler :: AppConfig -> ReceiptKeyring -> NominalDiffTime -> Caller -> Text -> Text -> Api.AudienceRequest -> Handler Api.AudienceResult
audienceHandler config keys window caller rawInstrument rawKey request
  | length request.subjects > config.settings.limits.audience =
      pure (Api.AudienceLimit (Problem.problemFor Problem.AudienceTooLarge))
  | otherwise =
      case (parseInstrumentId rawInstrument, parseRequestKey rawKey, traverse parseSubject request.subjects) of
        (Right instrument, Just key, Just subjects) ->
          case Audience.canonicalAudience config.settings.limits.audience subjects of
            Left refusal -> pure (refused (audienceProblem refusal))
            Right canonical ->
              liftIO $
                either (refused . audienceProblem) (Api.AudienceResult . Problem.Success . Api.AudienceResponse . map memberResponse)
                  <$> Audience.issueAudience config keys window caller key instrument request.deadline canonical
        _ -> pure (refused Problem.InvalidRequest)
  where
    refused = Api.AudienceResult . Problem.resultFor

    parseSubject subject = do
      kind <- case subject.kind of
        "person" -> Just Person
        "agent" -> Just Agent
        _ -> Nothing
      Audience.audienceSubject kind <$> parseSubjectRef subject.subject

memberResponse :: (Audience.AudienceSubject, Either Audience.AudienceIssue Audience.IssuedMember) -> Api.AudienceMember
memberResponse (subject, outcome) =
  let (kind, reference) = Audience.audienceSubjectParts subject
      who = Api.AudienceSubject (subjectKindText kind) (subjectRefText reference)
   in case outcome of
        Left refusal -> Api.AudienceMember who "unissued" Nothing (Just (Problem.problemFor (audienceProblem refusal)))
        Right member ->
          let disposition = case member.disposition of
                Created -> "created"
                Existing -> "existing"
           in Api.AudienceMember who disposition (Just (invitationResponse (not member.invitation.voluntary) member.invitation)) Nothing

invitationResponse :: Bool -> InvitationRow -> Api.InvitationResponse
invitationResponse showProgress row =
  Api.InvitationResponse
    { invitationId = invitationIdText row.invitationId,
      instrumentId = instrumentIdText row.instrumentId,
      revision = row.revisionNumber,
      state = if showProgress then Just (invitationStateText row.state) else Nothing,
      deadline = if showProgress then row.deadline else Nothing
    }

audienceProblem :: Audience.AudienceIssue -> Problem.ProblemCode
audienceProblem = \case
  Audience.AudienceAdmission admission -> case admission of
    AdmissionNotFound -> Problem.InstrumentNotFound
    _ -> admissionProblem admission
  Audience.AudienceUnavailable -> Problem.DependencyUnavailable
  Audience.AudienceTooLarge -> Problem.AudienceTooLarge
  Audience.InvalidAudience -> Problem.InvalidRequest
  Audience.AudienceKeyConflict -> Problem.RequestKeyConflict

admissionProblem :: InvitationAdmission -> Problem.ProblemCode
admissionProblem = \case
  AdmissionNotFound -> Problem.InvitationNotFound
  AdmissionClosed -> Problem.InstrumentNotOpen
  AdmissionEnded -> Problem.InvitationEnded
  AdmissionDeadlinePassed -> Problem.DeadlineInvalid
  AdmissionChanged -> Problem.DependencyUnavailable

myInvitationsHandler :: AppConfig -> Caller -> PageRequest -> Handler Api.MyInvitationPage
myInvitationsHandler config caller page = liftIO $ do
  result <- runStore config.store (queryMyInvitations config caller page)
  pure $ case result of
    Right (Right (Right rows)) -> Api.MyInvitationPageOk (view <$> rows)
    Right (Right (Left _)) ->
      let parameter = case page.direction of Forward -> "after"; Backward -> "before"
       in Api.MyInvitationPageInvalid (RelayPageError "invalid_cursor" "Cursor does not match invitation ordering." False (Just parameter))
    _ -> Api.MyInvitationPageUnavailable (Problem.problemFor Problem.DependencyUnavailable)
  where
    view row =
      Api.MyInvitation
        (Api.InvitationResponse (invitationIdText row.invitationId) (instrumentIdText row.instrumentId) row.revision (Just row.state) row.deadline)
        row.title
        row.issuedAt
        row.endedAt
        (participationText row.participation)
