module Mondo.Response.Opening (OpenDecision (..), openResponse) where

import Data.Time (getCurrentTime)
import Hasql.Transaction qualified as Tx
import Kiroku.Store.Transaction (runTransaction)
import Mondo.App.Config (AppConfig (..))
import Mondo.Instrument.Command (mintCommandId)
import Mondo.Invitation.Command (CommandId)
import Mondo.Invitation.Persistence qualified as Invitation
import Mondo.Postgres.Runner (runStore)
import Mondo.Response.Admission
import Mondo.Response.Command
import Mondo.Response.Identity
import Mondo.Response.Reservation
import Numeric.Natural (Natural)

data OpenDecision = Opened !ResponseId | AlreadyOpen !ResponseId
  deriving stock (Eq, Show)

data OpenGuard = OpenDenied !ResponseAdmission | OpenWon !ResponseId
  deriving stock (Eq, Show)

openResponse ::
  AppConfig ->
  RespondentAccess ->
  Maybe Natural ->
  CollectionMode ->
  RunReference ->
  (CommandId -> ResponseId -> Tx.Transaction (Either ResponseAdmission ())) ->
  IO (Either ResponseAdmission OpenDecision)
openResponse config access acknowledgedRevision mode runReference claim = do
  prepared <- runStore config.store (runTransaction reviewedReservation)
  case prepared of
    Right (Right _) | kind == AgentRespondent && runReference.value == Nothing -> pure (Left RunReferenceRequired)
    Right (Right (_, Reserved record)) -> pure (Right (AlreadyOpen record.responseId))
    Right (Right (invitation, Unreserved)) -> append invitation
    Right (Left refusal) -> pure (Left refusal)
    _ -> pure (Left ResponseAdmissionUnavailable)
  where
    (kind, subject) = respondentDetails access

    reviewedReservation = do
      live <- writeReservation access
      pure $ do
        current@(invitation, _) <- live
        case acknowledgedRevision of
          Nothing -> Left RevisionAcknowledgementRequired
          Just revision
            | revision == invitation.revisionNumber -> Right current
            | otherwise -> Left ResponseRevisionMismatch

    append invitation = do
      minted <- mintResponseId
      command <- mintCommandId
      at <- getCurrentTime
      case (minted, command) of
        (Right response, Right commandId) -> do
          let payload =
                OpenResponseData
                  response
                  invitation.instrumentId
                  invitation.revisionNumber
                  invitation.identityPolicy
                  kind
                  subject
                  mode
                  runReference
                  commandId
                  at
              guard = do
                live <- reviewedReservation
                case live of
                  Left refusal -> pure (Left (OpenDenied refusal))
                  Right (_, Reserved record) -> pure (Left (OpenWon record.responseId))
                  Right (actual, Unreserved)
                    | actual.instrumentId == invitation.instrumentId && actual.revisionNumber == invitation.revisionNumber -> do
                        accepted <- claim commandId response
                        case accepted of
                          Left refusal -> pure (Left (OpenDenied refusal))
                          Right () -> do
                            reserveResponse actual.invitationId response actual.instrumentId actual.revisionNumber
                            pure (Right ())
                  _ -> pure (Left (OpenDenied ResponseAdmissionUnavailable))
          result <- runResponseCommand config (OpenResponse payload) guard
          pure $ case result of
            ResponseAccepted -> Right (Opened response)
            ResponseGuardRefused (OpenWon existing) -> Right (AlreadyOpen existing)
            ResponseGuardRefused (OpenDenied refusal) -> Left refusal
            _ -> Left ResponseAdmissionUnavailable
        _ -> pure (Left ResponseAdmissionUnavailable)
