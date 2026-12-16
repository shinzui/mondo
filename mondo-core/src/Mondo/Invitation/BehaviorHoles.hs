module Mondo.Invitation.BehaviorHoles (behaviorWitnesses) where

import Data.ByteString qualified as Bytes
import Data.List.NonEmpty (NonEmpty (..))
import Data.Text (Text)
import Data.Time (UTCTime (..), fromGregorian)
import Mondo.Generated.Nominals
import Mondo.Invitation.Generated.BehaviorContract
import Mondo.Invitation.Generated.Domain
import Mondo.Invitation.Types
import Mondo.Subject (SubjectRef, parseSubjectRef)
import Numeric.Natural (Natural)

behaviorWitnesses :: [BehaviorWitness]
behaviorWitnesses =
  [ live "behavior-v1-920b88db3aea38cb" [] inviteSubject (emits subjectInvited),
    live "behavior-v1-99eab3dd47ac8a58" [] (inviteLinkHolder 1) (emits linkHolderInvited),
    live "behavior-v1-c24378e925dac2ca" [] (inviteLinkHolder 2) (RejectedWith InvalidLinkSequence),
    live "behavior-v1-94abe2c84f5768ce" [] (issueLink 2) (RejectedWith InvitationNotFound),
    live "behavior-v1-0acf1aa253f447bf" [] (revokeLink 1) (RejectedWith InvitationNotFound),
    live "behavior-v1-3a7b335b08760810" [] revokeInvitation (RejectedWith InvitationNotFound),
    live "behavior-v1-c56c63519318c91d" [] (extendDeadline laterDeadline) (RejectedWith InvitationNotFound),
    live "behavior-v1-f88ddab9be2e2150" [] decline (RejectedWith InvitationNotFound),
    live "behavior-v1-319848d76460dc4d" [] (expire firstDeadline) (RejectedWith InvitationNotFound),
    live "behavior-v1-40dd84c8593a7a56" [] expireOnClose (RejectedWith InvitationNotFound),
    -- Issued
    live "behavior-v1-23f034dae6ccaab7" subjectHistory inviteSubject (RejectedWith InvitationAlreadyExists),
    live "behavior-v1-c8f798134dd66ffd" subjectHistory (inviteLinkHolder 1) (RejectedWith InvitationAlreadyExists),
    live "behavior-v1-647e8dc210b9e5e8" subjectHistory (issueLink 1) (RejectedWith LinkNotAllowed),
    live "behavior-v1-dacd98733f048c06" linkHistory (issueLink 1) (RejectedWith InvalidLinkSequence),
    live "behavior-v1-71d2f7a55129ac9b" revokedLinkHistory (issueLink 2) (emits replacementIssued),
    live "behavior-v1-dbdf07c01fb3ae7e" linkHistory (revokeLink 1) (emits linkRevoked),
    live "behavior-v1-2f1086a7e4004afc" linkHistory (revokeLink 2) (NoOpWith InvitationUnchanged),
    live "behavior-v1-05ee6c983fd276dd" subjectHistory revokeInvitation (emits invitationRevoked),
    live "behavior-v1-1ea3cc601bb65513" subjectHistory (extendDeadline laterDeadline) (emits deadlineExtended),
    live "behavior-v1-ac44cef45ece7afb" subjectHistory (extendDeadline firstDeadline) (RejectedWith InvalidInvitationDeadline),
    live "behavior-v1-7c30f9cacef72a19" subjectHistory decline (emits declined),
    live "behavior-v1-458935b7a5e43214" subjectHistory (expire firstDeadline) (emits expired),
    live "behavior-v1-980de1975463fdde" extendedHistory (expire firstDeadline) (NoOpWith InvitationDeadlineNotDue),
    live "behavior-v1-d65008b8b5d9c928" subjectHistory expireOnClose (emits expiredOnClose),
    -- DeclinedState
    live "behavior-v1-dfe1116ea49ea36b" declinedHistory inviteSubject (RejectedWith InvitationAlreadyExists),
    live "behavior-v1-a2f877f0817abaf5" declinedHistory (inviteLinkHolder 1) (RejectedWith InvitationAlreadyExists),
    live "behavior-v1-159a24a71e958647" declinedHistory (issueLink 2) (RejectedWith InvitationEnded),
    live "behavior-v1-c5ab5a5bbc99b76f" declinedHistory (revokeLink 1) (NoOpWith InvitationUnchanged),
    live "behavior-v1-07d21c336de10326" declinedHistory revokeInvitation (NoOpWith InvitationUnchanged),
    live "behavior-v1-6bfaa624bd874b04" declinedHistory (extendDeadline laterDeadline) (RejectedWith InvitationEnded),
    live "behavior-v1-555173c1d2afe4ec" declinedHistory decline (NoOpWith InvitationUnchanged),
    live "behavior-v1-67ade4deed1cf9f1" declinedHistory (expire firstDeadline) (NoOpWith InvitationUnchanged),
    live "behavior-v1-d4fe6d6889fe101e" declinedHistory expireOnClose (NoOpWith InvitationUnchanged),
    -- RevokedState
    live "behavior-v1-27227a058bb934c7" revokedHistory inviteSubject (RejectedWith InvitationAlreadyExists),
    live "behavior-v1-61b52bcf51d54a75" revokedHistory (inviteLinkHolder 1) (RejectedWith InvitationAlreadyExists),
    live "behavior-v1-178ce087e98ad373" revokedHistory (issueLink 2) (RejectedWith InvitationEnded),
    live "behavior-v1-3787731ba6ace96d" revokedHistory (revokeLink 1) (NoOpWith InvitationUnchanged),
    live "behavior-v1-67ebdc9514d73862" revokedHistory revokeInvitation (NoOpWith InvitationUnchanged),
    live "behavior-v1-6d4457e17baf5222" revokedHistory (extendDeadline laterDeadline) (RejectedWith InvitationEnded),
    live "behavior-v1-6c96924fc15b09ac" revokedHistory decline (NoOpWith InvitationUnchanged),
    live "behavior-v1-5f2203506b993393" revokedHistory (expire firstDeadline) (NoOpWith InvitationUnchanged),
    live "behavior-v1-87bed84a8300a0da" revokedHistory expireOnClose (NoOpWith InvitationUnchanged),
    -- ExpiredState
    live "behavior-v1-6e1ab5a5b59ca415" expiredHistory inviteSubject (RejectedWith InvitationAlreadyExists),
    live "behavior-v1-12ed2f74eecaf951" expiredHistory (inviteLinkHolder 1) (RejectedWith InvitationAlreadyExists),
    live "behavior-v1-d79e5d20c0c01135" expiredHistory (issueLink 2) (RejectedWith InvitationEnded),
    live "behavior-v1-3152aa5a48dfd001" expiredHistory (revokeLink 1) (NoOpWith InvitationUnchanged),
    live "behavior-v1-c1219b5a55f3548a" expiredHistory revokeInvitation (NoOpWith InvitationUnchanged),
    live "behavior-v1-3ca46e3cc138116e" expiredHistory (extendDeadline laterDeadline) (RejectedWith InvitationEnded),
    live "behavior-v1-f0976fcffd5ec44e" expiredHistory decline (NoOpWith InvitationUnchanged),
    live "behavior-v1-146dd92dc71ca54f" expiredHistory (expire firstDeadline) (NoOpWith InvitationUnchanged),
    live "behavior-v1-3180055058238160" expiredHistory expireOnClose (NoOpWith InvitationUnchanged)
  ]

live :: Text -> [InvitationEvent] -> InvitationCommand -> LiveExpectation -> BehaviorWitness
live key = LiveWitness (BehaviorKey key)

emits :: InvitationEvent -> LiveExpectation
emits event = Emits (event :| [])

subjectHistory, linkHistory, revokedLinkHistory, extendedHistory, declinedHistory, revokedHistory, expiredHistory :: [InvitationEvent]
subjectHistory = [subjectInvited]
linkHistory = [linkHolderInvited]
revokedLinkHistory = linkHistory <> [linkRevoked]
extendedHistory = subjectHistory <> [deadlineExtended]
declinedHistory = subjectHistory <> [declined]
revokedHistory = subjectHistory <> [invitationRevoked]
expiredHistory = subjectHistory <> [expired]

inviteSubject :: InvitationCommand
inviteSubject = InviteSubject (InviteSubjectData invitation instrument 1 Attributed True recipient Person deadline issuer command createdAt)

subjectInvited :: InvitationEvent
subjectInvited = SubjectInvited (SubjectInvitedData invitation instrument 1 Attributed True recipient Person deadline issuer command createdAt)

inviteLinkHolder :: Natural -> InvitationCommand
inviteLinkHolder number =
  InviteLinkHolder (InviteLinkHolderData invitation instrument 1 Attributed True reference deadline issuer number initialDigest firstDeadline command createdAt)

linkHolderInvited :: InvitationEvent
linkHolderInvited =
  LinkHolderInvited (LinkHolderInvitedData invitation instrument 1 Attributed True reference deadline issuer 1 initialDigest firstDeadline command createdAt)

issueLink :: Natural -> InvitationCommand
issueLink number = IssueLink (IssueLinkData invitation number replacementDigest firstDeadline issuer command createdAt)

replacementIssued :: InvitationEvent
replacementIssued = LinkIssued (LinkIssuedData invitation 2 replacementDigest firstDeadline issuer command createdAt)

revokeLink :: Natural -> InvitationCommand
revokeLink number = RevokeLink (RevokeLinkData invitation number issuer command createdAt)

linkRevoked :: InvitationEvent
linkRevoked = LinkRevoked (LinkRevokedData invitation 1 issuer command createdAt)

revokeInvitation :: InvitationCommand
revokeInvitation = RevokeInvitation (RevokeInvitationData invitation issuer command createdAt)

invitationRevoked :: InvitationEvent
invitationRevoked = InvitationRevoked (InvitationRevokedData invitation issuer command createdAt)

extendDeadline :: UTCTime -> InvitationCommand
extendDeadline instant = ExtendDeadline (ExtendDeadlineData invitation (invitationDeadline (Just instant)) issuer command createdAt)

deadlineExtended :: InvitationEvent
deadlineExtended = InvitationDeadlineExtended (InvitationDeadlineExtendedData invitation (invitationDeadline (Just laterDeadline)) issuer command createdAt)

decline :: InvitationCommand
decline = DeclineInvitation (DeclineInvitationData invitation command createdAt)

declined :: InvitationEvent
declined = InvitationDeclined (InvitationDeclinedData invitation command createdAt)

expire :: UTCTime -> InvitationCommand
expire instant = ExpireInvitation (ExpireInvitationData invitation instant command firstDeadline)

expired :: InvitationEvent
expired = InvitationExpired (InvitationExpiredData invitation firstDeadline command firstDeadline)

expireOnClose :: InvitationCommand
expireOnClose = ExpireInvitationOnClose (ExpireInvitationOnCloseData invitation command createdAt)

expiredOnClose :: InvitationEvent
expiredOnClose = InvitationExpiredOnClose (InvitationExpiredOnCloseData invitation command createdAt)

deadline :: InvitationDeadline
deadline = invitationDeadline (Just firstDeadline)

reference :: RecipientReference
reference = RecipientReference (Just "recipient-123")

initialDigest, replacementDigest :: LinkDigest
initialDigest = LinkDigest (Bytes.pack [0 .. 31])
replacementDigest = LinkDigest (Bytes.pack [1 .. 32])

createdAt, firstDeadline, laterDeadline :: UTCTime
createdAt = UTCTime (fromGregorian 2026 12 16) 0
firstDeadline = UTCTime (fromGregorian 2027 1 1) 0
laterDeadline = UTCTime (fromGregorian 2027 2 1) 0

recipient, issuer :: SubjectRef
recipient = subject "person:recipient"
issuer = subject "person:owner"

subject :: Text -> SubjectRef
subject value = maybe (error "invalid fixture subject") id (parseSubjectRef value)

invitation :: InvitationId
invitation = either (error . show) id (parseInvitationId "invitation_01h455vb4pex5vsknk084sn02q")

instrument :: InstrumentId
instrument = either (error . show) id (parseInstrumentId "instrument_01h455vb4pex5vsknk084sn02q")

command :: CommandId
command = either (error . show) id (parseCommandId "command_01h455vb4pex5vsknk084sn02q")
