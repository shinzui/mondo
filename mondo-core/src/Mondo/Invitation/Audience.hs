module Mondo.Invitation.Audience
  ( Audience,
    AudienceSubject,
    audienceSubject,
    audienceSubjectParts,
    canonicalAudience,
    AudienceIssue (..),
    IssuedMember (..),
    issueAudience,
  )
where

import Data.Set qualified as Set
import Data.Text qualified as Text
import Data.Time (NominalDiffTime, UTCTime, getCurrentTime)
import Data.Time.Format.ISO8601 (iso8601Show)
import Hasql.Transaction qualified as Tx
import Kiroku.Store.Error (StoreError)
import Kiroku.Store.Transaction (runTransaction)
import Mondo.App.Config (AppConfig (..))
import Mondo.Instrument.Command (mintCommandId)
import Mondo.Instrument.Identity (InstrumentId, instrumentIdText)
import Mondo.Instrument.Persistence (InstrumentAuthority (..))
import Mondo.Invitation.Command
import Mondo.Invitation.Persistence
import Mondo.Invitation.Precondition
import Mondo.Invitation.Types (invitationDeadline)
import Mondo.Postgres.Runner (runStore)
import Mondo.Receipt
import Mondo.Removal.Fence (lockErasureSubject, subjectPendingErasure)
import Mondo.Subject

newtype AudienceSubject = AudienceSubject (SubjectKind, SubjectRef)
  deriving stock (Eq, Ord, Show)

newtype Audience = Audience [AudienceSubject]

audienceSubject :: SubjectKind -> SubjectRef -> AudienceSubject
audienceSubject kind subject = AudienceSubject (kind, subject)

audienceSubjectParts :: AudienceSubject -> (SubjectKind, SubjectRef)
audienceSubjectParts (AudienceSubject parts) = parts

canonicalAudience :: Int -> [AudienceSubject] -> Either AudienceIssue Audience
canonicalAudience limit members
  | length members > limit = Left AudienceTooLarge
  | null members || Set.size unique /= length members = Left InvalidAudience
  | otherwise = Right (Audience (Set.toAscList unique))
  where
    unique = Set.fromList members

data AudienceIssue
  = AudienceTooLarge
  | InvalidAudience
  | AudienceKeyConflict
  | AudienceAdmission !InvitationAdmission
  | AudienceUnavailable
  deriving stock (Eq, Show)

data IssuedMember = IssuedMember
  { disposition :: !InvitationDisposition,
    invitation :: !InvitationRow
  }
  deriving stock (Eq, Show)

data MemberGuard
  = MemberRecorded
  | SubjectAlreadyInvited
  | MemberRefused !AudienceIssue
  deriving stock (Eq, Show)

issueAudience ::
  AppConfig ->
  ReceiptKeyring ->
  NominalDiffTime ->
  Caller ->
  RequestKey ->
  InstrumentId ->
  Maybe UTCTime ->
  Audience ->
  IO (Either AudienceIssue [(AudienceSubject, Either AudienceIssue IssuedMember)])
issueAudience config keys window caller key instrument requestedDeadline (Audience members) = do
  identifier <- mintCommandId
  case identifier of
    Left _ -> pure (Left AudienceUnavailable)
    Right newParent -> do
      opened <- run (openParent newParent)
      case opened of
        Left _ -> pure (Left AudienceUnavailable)
        Right (Left refused) -> pure (Left refused)
        Right (Right parent) -> Right <$> traverse (issueOne parent) (zip [0 ..] members)
  where
    input =
      ReceiptInput
        { actor = BearerActor caller,
          key,
          operation = "invite-audience",
          target = Just (instrumentIdText instrument),
          values = maybe "" (Text.pack . iso8601Show) requestedDeadline : concatMap memberFingerprint members
        }

    memberFingerprint (AudienceSubject (kind, subject)) = [subjectKindText kind, subjectRefText subject]

    run :: Tx.Transaction a -> IO (Either StoreError a)
    run tx = runStore config.store (runTransaction tx)

    openParent newParent = do
      before <- lookupReceipt keys input
      case before of
        MissingReceipt -> do
          eligible <- loadIssuance caller instrument requestedDeadline
          case eligible of
            Left refusal -> pure (Left (AudienceAdmission refusal))
            Right _ -> do
              claimed <- claimReceipt keys window input newParent (instrumentIdText instrument)
              case claimed of
                Claimed -> pure (Right newParent)
                ExistingReceipt -> parentOf <$> lookupReceipt keys input
        other -> pure (parentOf other)

    parentOf = \case
      MatchingReceipt receipt -> Right receipt.commandId
      MismatchedReceipt -> Left AudienceKeyConflict
      _ -> Left AudienceUnavailable

    memberUnderParent parent position = do
      current <- lookupReceiptLocked keys input
      case parentOf current of
        Right matching
          | matching == parent -> Right <$> lookupMember parent position
        Left refusal -> pure (Left refusal)
        _ -> pure (Left AudienceUnavailable)

    issueOne parent (position, subject) = do
      result <- issueMember parent position subject (4 :: Int)
      pure (subject, result)

    issueMember parent position subject tries = do
      existing <- run (recoverOrReserve parent position subject)
      case existing of
        Left _ -> pure (Left AudienceUnavailable)
        Right (Left refusal) -> pure (Left refusal)
        Right (Right (Right member)) -> pure (Right member)
        Right (Right (Left pinned))
          | tries > 0 -> appendMember parent position subject pinned tries
          | otherwise -> pure (Left AudienceUnavailable)

    -- The receipt and a duplicate's disposition commit together under the
    -- parent lock. A fresh append will recheck both locks in its guard.
    recoverOrReserve parent position subject@(AudienceSubject (kind, reference)) = do
      lockErasureSubject kind reference
      pending <- subjectPendingErasure kind reference
      if pending
        then pure (Left AudienceUnavailable)
        else do
          member <- memberUnderParent parent position
          case member of
            Left refusal -> pure (Left refusal)
            Right (Just accepted) -> do
              row <- findInvitation accepted.invitationId
              pure $ maybe (Left AudienceUnavailable) (Right . Right . IssuedMember accepted.disposition) row
            Right Nothing -> do
              admission <- loadIssuance caller instrument requestedDeadline
              case admission of
                Left refusal -> pure (Left (AudienceAdmission refusal))
                Right pinned -> do
                  duplicate <- findSubjectInvitation instrument (audienceSubjectParts subject)
                  case duplicate of
                    Nothing -> pure (Right (Left pinned))
                    Just existing -> do
                      recordMember parent position (MemberReceipt existing.invitationId Existing Nothing)
                      pure (Right (Right (IssuedMember Existing existing)))

    appendMember parent position (AudienceSubject (kind, subject)) pinned@(live, effectiveDeadline) attempts = do
      invitationResult <- mintInvitationId
      commandResult <- mintCommandId
      now <- getCurrentTime
      case (invitationResult, commandResult) of
        (Right invitation, Right command) -> do
          let issued = InviteSubjectData invitation instrument live.currentRevision live.identityPolicy live.voluntary subject kind (invitationDeadline effectiveDeadline) caller.subject command now
              guard = do
                lockErasureSubject kind subject
                pending <- subjectPendingErasure kind subject
                if pending
                  then pure (Left (MemberRefused AudienceUnavailable))
                  else do
                    member <- memberUnderParent parent position
                    case member of
                      Left refusal -> pure (Left (MemberRefused refusal))
                      Right (Just _) -> pure (Left MemberRecorded)
                      Right Nothing -> do
                        valid <- checkIssuance caller instrument requestedDeadline pinned
                        case valid of
                          Left refusal -> pure (Left (MemberRefused (AudienceAdmission refusal)))
                          Right () -> do
                            duplicate <- findSubjectInvitation instrument (kind, subject)
                            case duplicate of
                              Just _ -> pure (Left SubjectAlreadyInvited)
                              Nothing -> do
                                recordMember parent position (MemberReceipt invitation Created Nothing)
                                pure (Right ())
          decision <- runInvitationCommand config (InviteSubject issued) guard
          case decision of
            InvitationAccepted -> retry
            InvitationGuardRefused MemberRecorded -> retry
            InvitationGuardRefused SubjectAlreadyInvited -> retry
            InvitationGuardRefused (MemberRefused (AudienceAdmission AdmissionChanged)) -> retry
            InvitationGuardRefused (MemberRefused refusal) -> pure (Left refusal)
            _ -> pure (Left AudienceUnavailable)
        _ -> pure (Left AudienceUnavailable)
      where
        retry = issueMember parent position (audienceSubject kind subject) (attempts - 1)
