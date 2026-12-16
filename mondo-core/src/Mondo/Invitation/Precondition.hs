module Mondo.Invitation.Precondition
  ( InvitationAdmission (..),
    loadIssuance,
    checkIssuance,
    checkOutstanding,
    checkExpiration,
  )
where

import Data.Time (UTCTime)
import Hasql.Transaction qualified as Tx
import Mondo.Authorization (Decision (..), Permission (Ask), authorize)
import Mondo.Instrument.Identity (InstrumentId)
import Mondo.Instrument.Persistence (InstrumentAuthority (..), loadAuthorityShared)
import Mondo.Invitation.Persistence
import Mondo.Invitation.Types (deadlineTime, invitationDeadline)
import Mondo.Subject (Caller)

data InvitationAdmission
  = AdmissionNotFound
  | AdmissionClosed
  | AdmissionEnded
  | AdmissionDeadlinePassed
  | AdmissionChanged
  deriving stock (Eq, Show)

loadIssuance :: Caller -> InstrumentId -> Maybe UTCTime -> Tx.Transaction (Either InvitationAdmission (InstrumentAuthority, Maybe UTCTime))
loadIssuance caller instrument explicitDeadline = do
  authority <- loadAuthorityShared instrument
  pure $ do
    live <- requireOwner caller authority
    requireOpen live
    let effective = case explicitDeadline of
          Nothing -> live.deadline
          Just instant -> deadlineTime (invitationDeadline (Just instant))
    pure (live, effective)

checkIssuance ::
  Caller ->
  InstrumentId ->
  Maybe UTCTime ->
  (InstrumentAuthority, Maybe UTCTime) ->
  Tx.Transaction (Either InvitationAdmission ())
checkIssuance caller instrument requested (expected, expectedDeadline) = do
  current <- loadIssuance caller instrument requested
  now <- databaseNow
  pure $ do
    (live, effective) <- current
    requireFuture now effective
    if live.currentRevision == expected.currentRevision
      && live.identityPolicy == expected.identityPolicy
      && live.voluntary == expected.voluntary
      && effective == expectedDeadline
      then Right ()
      else Left AdmissionChanged

checkOutstanding :: InvitationRow -> Tx.Transaction (Either InvitationAdmission InstrumentAuthority)
checkOutstanding row = do
  authority <- loadAuthorityShared row.instrumentId
  now <- databaseNow
  pure $ do
    live <- maybe (Left AdmissionNotFound) Right authority
    requireOpen live
    requireIssued row
    requireFuture now row.deadline
    pure live

checkExpiration :: Maybe UTCTime -> InvitationRow -> Tx.Transaction (Either InvitationAdmission ())
checkExpiration expected row = do
  authority <- loadAuthorityShared row.instrumentId
  now <- databaseNow
  pure $ do
    requireIssued row
    live <- maybe (Left AdmissionNotFound) Right authority
    case expected of
      Just instant | row.deadline == expected && now >= instant -> Right ()
      Nothing | live.state == "closed" -> Right ()
      _ -> Left AdmissionChanged

requireOwner :: Caller -> Maybe InstrumentAuthority -> Either InvitationAdmission InstrumentAuthority
requireOwner caller = \case
  Just live | authorize caller Ask live.owner == Permit -> Right live
  _ -> Left AdmissionNotFound

requireOpen :: InstrumentAuthority -> Either InvitationAdmission ()
requireOpen live
  | live.state == "open" = Right ()
  | otherwise = Left AdmissionClosed

requireIssued :: InvitationRow -> Either InvitationAdmission ()
requireIssued row
  | row.state == Issued = Right ()
  | otherwise = Left AdmissionEnded

requireFuture :: UTCTime -> Maybe UTCTime -> Either InvitationAdmission ()
requireFuture now deadline
  | maybe False (<= now) deadline = Left AdmissionDeadlinePassed
  | otherwise = Right ()
