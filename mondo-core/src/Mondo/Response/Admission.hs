module Mondo.Response.Admission
  ( RespondentAccess (..),
    ResponseAdmission (..),
    accessInvitation,
    authenticateInvitation,
    readerReservation,
    writeReservation,
    reservationOn,
    respondentDetails,
  )
where

import Hasql.Transaction qualified as Tx
import Mondo.Invitation.Command (InvitationId)
import Mondo.Invitation.Link (ResolvedLink (..))
import Mondo.Invitation.Persistence qualified as Invitation
import Mondo.Invitation.Precondition qualified as Invitation
import Mondo.Response.Identity
import Mondo.Response.Reservation
import Mondo.Subject (Caller (..), SubjectKind (..))

data RespondentAccess
  = SubjectAccess !Caller !InvitationId
  | LinkAccess !ResolvedLink

data ResponseAdmission
  = RespondentInvitationMissing
  | RespondentLinkMissing
  | InvitationAdmissionRefused !Invitation.InvitationAdmission
  | ResponseAbsent
  | ResponseEnded
  | ResponseAdmissionUnavailable
  | RunReferenceRequired
  | RevisionAcknowledgementRequired
  | ResponseRevisionMismatch
  | OpenReceiptConflict
  deriving stock (Eq, Show)

accessInvitation :: RespondentAccess -> InvitationId
accessInvitation (SubjectAccess _ invitation) = invitation
accessInvitation (LinkAccess link) = link.invitation.invitationId

authenticateInvitation :: RespondentAccess -> Tx.Transaction (Either ResponseAdmission Invitation.InvitationRow)
authenticateInvitation access = do
  found <- Invitation.lockInvitation (accessInvitation access)
  case access of
    SubjectAccess caller _ -> pure $ case found of
      Just row | row.subjectKind == Just caller.kind && row.subject == Just caller.subject -> Right row
      _ -> Left RespondentInvitationMissing
    LinkAccess link -> case found of
      Just row | row.lastLinkNumber == link.number && row.state == Invitation.Issued -> do
        active <- Invitation.activeLinkMatches row.invitationId link.number link.digest
        pure (if active then Right row else Left RespondentLinkMissing)
      _ -> pure (Left RespondentLinkMissing)

reservationOn :: Invitation.InvitationRow -> Tx.Transaction (Either ResponseAdmission Reservation)
reservationOn row = do
  reservation <- lookupReservation row.invitationId
  pure $ case reservation of
    Unreserved -> Right Unreserved
    Spent -> Right Spent
    Reserved response
      | response.instrumentId == row.instrumentId && response.revision == row.revisionNumber -> Right reservation
      | otherwise -> Left ResponseAdmissionUnavailable
    ReservationUnavailable -> Left ResponseAdmissionUnavailable

readerReservation :: RespondentAccess -> Tx.Transaction (Either ResponseAdmission (Invitation.InvitationRow, ResponseRecord))
readerReservation access =
  authenticated access $ \invitation -> do
    state <- reservationOn invitation
    now <- Invitation.databaseNow
    case state of
      Right (Reserved response) | retentionPassed now response -> pure (Left (responseStateRefusal access ResponseAbsent))
      Right (Reserved response) -> case response.state of
        Submitted -> pure (Right (invitation, response))
        InProgress -> do
          eligible <- Invitation.checkOutstanding invitation
          pure $ case eligible of
            Left refusal -> Left (invitationRefusal access refusal)
            Right _ -> Right (invitation, response)
        Expired -> pure (Left (responseStateRefusal access ResponseEnded))
        Withdrawn -> pure (Left (responseStateRefusal access ResponseAbsent))
      Right Unreserved -> pure (Left (responseStateRefusal access ResponseAbsent))
      Right Spent -> pure (Left (responseStateRefusal access ResponseAbsent))
      _ -> pure (Left ResponseAdmissionUnavailable)

writeReservation :: RespondentAccess -> Tx.Transaction (Either ResponseAdmission (Invitation.InvitationRow, Reservation))
writeReservation access =
  authenticated access $ \invitation -> do
    eligible <- Invitation.checkOutstanding invitation
    case eligible of
      Left refusal -> pure (Left (invitationRefusal access refusal))
      Right _ -> fmap ((,) invitation) <$> reservationOn invitation

respondentDetails :: RespondentAccess -> (RespondentKind, ResponseSubject)
respondentDetails (SubjectAccess caller _) =
  let kind = case caller.kind of
        Person -> PersonRespondent
        Agent -> AgentRespondent
   in (kind, ResponseSubject (Just caller.subject))
respondentDetails (LinkAccess _) = (LinkRespondent, ResponseSubject Nothing)

authenticated ::
  RespondentAccess ->
  (Invitation.InvitationRow -> Tx.Transaction (Either ResponseAdmission a)) ->
  Tx.Transaction (Either ResponseAdmission a)
authenticated access use = authenticateInvitation access >>= either (pure . Left) use

invitationRefusal :: RespondentAccess -> Invitation.InvitationAdmission -> ResponseAdmission
invitationRefusal _ Invitation.AdmissionChanged = ResponseAdmissionUnavailable
invitationRefusal (LinkAccess _) _ = RespondentLinkMissing
invitationRefusal (SubjectAccess _ _) refusal = InvitationAdmissionRefused refusal

responseStateRefusal :: RespondentAccess -> ResponseAdmission -> ResponseAdmission
responseStateRefusal (LinkAccess _) _ = RespondentLinkMissing
responseStateRefusal (SubjectAccess _ _) refusal = refusal
