module Mondo.Instrument.BehaviorHoles (behaviorWitnesses) where

import Data.List.NonEmpty (NonEmpty (..))
import Data.Text (Text)
import Data.Time.Calendar (fromGregorian)
import Data.Time.Clock (UTCTime (..))
import Keiro.Codec.Structural (FixtureCases (..))
import Mondo.Generated.Nominals
import Mondo.Instrument.DefinitionFixtures (representativeDefinition)
import Mondo.Instrument.Generated.BehaviorContract
import Mondo.Instrument.Generated.Domain
import Mondo.Instrument.PublicAccess (PublicAccess, publicAccessFixtures)
import Mondo.Instrument.Schedule (InstrumentDeadline (..))
import Mondo.Instrument.Title (InstrumentTitle, parseInstrumentTitle)
import Mondo.Subject (SubjectRef, parseSubjectRef)
import Numeric.Natural (Natural)

behaviorWitnesses :: [BehaviorWitness]
behaviorWitnesses =
  [ -- Missing
    live "behavior-v1-84a053b566bea44a" [] (create Attributed) (emits created),
    live "behavior-v1-34f95b08d6c69f1d" [] (create Confidential) (RejectedWith IdentityPolicyNotSupported),
    live "behavior-v1-f94d41401652a25c" [] (save 1) (RejectedWith InstrumentNotFound),
    live "behavior-v1-326f7fdd57077849" [] (publish Person 1 1) (RejectedWith InstrumentNotFound),
    live "behavior-v1-ccb7960b1f02d006" [] (configure 2) (RejectedWith InstrumentNotFound),
    live "behavior-v1-c49a7dfca37287bb" [] (identity Attributed) (RejectedWith InstrumentNotFound),
    live "behavior-v1-5c78c280534a3a12" [] open (RejectedWith InstrumentNotFound),
    live "behavior-v1-f7225d4cfad8e793" [] deadline (RejectedWith InstrumentNotFound),
    live "behavior-v1-cf11a55da408fa3e" [] close (RejectedWith InstrumentNotFound),
    -- Draft
    live "behavior-v1-e84c5172efff895d" draftHistory (create Attributed) (RejectedWith InstrumentAlreadyExists),
    live "behavior-v1-5b9ddb630388ab9d" draftHistory (save 1) (emits (saved 1)),
    live "behavior-v1-4d3468ffd33100bf" draftHistory (save 2) (RejectedWith DraftChanged),
    live "behavior-v1-ab2ca858dbe261bc" draftHistory (publish Agent 1 1) (RejectedWith PublishRequiresPerson),
    live "behavior-v1-cf7b955a111c43c7" draftHistory (publish Person 2 1) (RejectedWith RevisionConflict),
    live "behavior-v1-166792836b9a14ae" draftHistory (publish Person 1 1) (RejectedWith DraftRequired),
    live "behavior-v1-3efc13a49d8bbfa5" savedHistory (publish Person 1 2) (RejectedWith DraftChanged),
    live "behavior-v1-ab8bb259855a101c" savedHistory (publish Person 1 1) (emits (published 1 1)),
    live "behavior-v1-7e8680e601fa4601" draftHistory deadline (emits deadlineSet),
    live "behavior-v1-24550c76e1b76220" draftHistory (configure 2) (emits settingsChanged),
    live "behavior-v1-bfefb14d4468d44e" draftHistory (configure 0) (RejectedWith InvalidSettings),
    live "behavior-v1-538365556608ee26" draftHistory (identity Attributed) (emits identityChanged),
    live "behavior-v1-f64751ba9b24d6ee" draftHistory (identity Confidential) (RejectedWith IdentityPolicyNotSupported),
    live "behavior-v1-499732f0f2f8476a" draftHistory open (RejectedWith NoPublishedRevision),
    live "behavior-v1-79265c5ffed33049" publishedHistory open (RejectedWith RetentionPeriodRequired),
    live "behavior-v1-496c82d1c50afd40" configuredHistory open (emits opened),
    live "behavior-v1-8e74f599c84c874a" draftHistory close (RejectedWith InstrumentNotOpen),
    -- Open
    live "behavior-v1-8dfc7d3f9f7933e5" openHistory (create Attributed) (RejectedWith InstrumentAlreadyExists),
    live "behavior-v1-79fed7444a82db73" openHistory (save 2) (emits (saved 2)),
    live "behavior-v1-14f337f9376514f7" openHistory (save 3) (RejectedWith DraftChanged),
    live "behavior-v1-2c9b0ec0fd2bf634" openHistory (publish Agent 2 1) (RejectedWith PublishRequiresPerson),
    live "behavior-v1-25c2be8cc84b0df7" openHistory (publish Person 3 1) (RejectedWith RevisionConflict),
    live "behavior-v1-d504cde4d8c8c785" openHistory (publish Person 2 2) (RejectedWith DraftChanged),
    live "behavior-v1-223d46dad7431b02" openHistory (publish Person 2 1) (emits (published 2 1)),
    live "behavior-v1-49f7d681415c521d" openHistory deadline (emits deadlineSet),
    live "behavior-v1-84bc2ad0a2852833" openHistory (configure 2) (RejectedWith SettingsFixed),
    live "behavior-v1-456689a5c9006a25" openHistory (identity Attributed) (RejectedWith IdentityPolicyFixed),
    live "behavior-v1-5e923e333a909cb4" openHistory open (NoOpWith InstrumentUnchanged),
    live "behavior-v1-68d2efdc21d3b354" openHistory close (emits closed),
    -- ClosedState
    live "behavior-v1-9f676a8681c95cf9" closedHistory (create Attributed) (RejectedWith InstrumentAlreadyExists),
    live "behavior-v1-91f9b383fd5246af" closedHistory (save 1) (RejectedWith InstrumentAlreadyClosed),
    live "behavior-v1-333c43b01606af02" closedHistory (publish Person 1 1) (RejectedWith InstrumentAlreadyClosed),
    live "behavior-v1-ed1cb45eeaa9c325" closedHistory (configure 2) (RejectedWith InstrumentAlreadyClosed),
    live "behavior-v1-53623593540702e2" closedHistory (identity Attributed) (RejectedWith InstrumentAlreadyClosed),
    live "behavior-v1-b211f11b994008cd" closedHistory open (RejectedWith InstrumentAlreadyClosed),
    live "behavior-v1-a4958248faf09b88" closedHistory deadline (RejectedWith InstrumentAlreadyClosed),
    live "behavior-v1-ffb6211bf45f6fa2" closedHistory close (NoOpWith InstrumentUnchanged),
    -- Public access
    live "behavior-v1-2d5772ebc95ac978" [] (setAccess Person) (RejectedWith InstrumentNotFound),
    live "behavior-v1-02ec5c3aaf00837e" draftHistory (setAccess Agent) (RejectedWith PublicAccessRequiresPerson),
    live "behavior-v1-66c0b8d662329bac" draftHistory (setAccess Person) (emits accessSet),
    live "behavior-v1-3c262c6fb234691a" openHistory (setAccess Agent) (RejectedWith PublicAccessRequiresPerson),
    live "behavior-v1-89b9b138ba99f7a2" openHistory (setAccess Person) (emits accessSet),
    live "behavior-v1-d207f01b7264caf9" closedHistory (setAccess Person) (RejectedWith InstrumentAlreadyClosed)
  ]

live :: Text -> [InstrumentEvent] -> InstrumentCommand -> LiveExpectation -> BehaviorWitness
live key = LiveWitness (BehaviorKey key)

emits :: InstrumentEvent -> LiveExpectation
emits event = Emits (event :| [])

draftHistory, savedHistory, publishedHistory, configuredHistory, openHistory, closedHistory :: [InstrumentEvent]
draftHistory = [created]
savedHistory = draftHistory <> [saved 1]
publishedHistory = savedHistory <> [published 1 1]
configuredHistory = publishedHistory <> [settingsChanged]
openHistory = configuredHistory <> [opened]
closedHistory = openHistory <> [closed]

save :: Natural -> InstrumentCommand
save sequenceNumber =
  ReplaceDraft (ReplaceDraftData instrumentId drafter Agent sequenceNumber representativeDefinition commandId createdAt)

saved :: Natural -> InstrumentEvent
saved sequenceNumber =
  DraftReplaced (DraftReplacedData instrumentId drafter Agent sequenceNumber representativeDefinition commandId createdAt)

publish :: SubjectKind -> Natural -> Natural -> InstrumentCommand
publish kind revisionNumber sequenceNumber =
  PublishRevision (PublishRevisionData instrumentId owner kind revisionNumber sequenceNumber representativeDefinition commandId createdAt)

published :: Natural -> Natural -> InstrumentEvent
published revisionNumber sequenceNumber =
  RevisionPublished (RevisionPublishedData instrumentId owner Person revisionNumber sequenceNumber representativeDefinition commandId createdAt)

configure :: Natural -> InstrumentCommand
configure groupSize = ChangeSettings (ChangeSettingsData instrumentId True groupSize 90 commandId createdAt)

settingsChanged :: InstrumentEvent
settingsChanged = InstrumentSettingsChanged (InstrumentSettingsChangedData instrumentId True 2 90 commandId createdAt)

identity :: IdentityPolicy -> InstrumentCommand
identity policy = ChangeIdentityPolicy (ChangeIdentityPolicyData instrumentId policy commandId createdAt)

identityChanged :: InstrumentEvent
identityChanged = InstrumentIdentityPolicyChanged (InstrumentIdentityPolicyChangedData instrumentId Attributed commandId createdAt)

sampleDeadline :: InstrumentDeadline
sampleDeadline = InstrumentDeadline (Just (UTCTime (fromGregorian 2027 1 1) 0))

open, deadline, close :: InstrumentCommand
open = OpenInstrument (OpenInstrumentData instrumentId owner sampleDeadline commandId createdAt)
deadline = SetDeadline (SetDeadlineData instrumentId sampleDeadline commandId createdAt)
close = CloseInstrument (CloseInstrumentData instrumentId owner commandId createdAt)

opened, deadlineSet, closed :: InstrumentEvent
opened = InstrumentOpened (InstrumentOpenedData instrumentId owner sampleDeadline commandId createdAt)
deadlineSet = InstrumentDeadlineSet (InstrumentDeadlineSetData instrumentId sampleDeadline commandId createdAt)
closed = InstrumentClosed (InstrumentClosedData instrumentId owner commandId createdAt)

setAccess :: SubjectKind -> InstrumentCommand
setAccess kind = SetPublicAccess (SetPublicAccessData instrumentId owner kind sampleAccess commandId createdAt)

accessSet :: InstrumentEvent
accessSet = PublicAccessSet (PublicAccessSetData instrumentId owner Person sampleAccess commandId createdAt)

sampleAccess :: PublicAccess
sampleAccess = case publicAccessFixtures of FixtureCases (_ :| (example : _)) -> snd example; FixtureCases ((_, value) :| []) -> value

create :: IdentityPolicy -> InstrumentCommand
create policy =
  CreateInstrument (CreateInstrumentData instrumentId owner drafter Agent title policy commandId createdAt)

created :: InstrumentEvent
created =
  InstrumentCreated (InstrumentCreatedData instrumentId owner drafter Agent title Attributed commandId createdAt)

instrumentId :: InstrumentId
instrumentId = either (error . show) id (parseInstrumentId "instrument_01h455vb4pex5vsknk084sn02q")

commandId :: CommandId
commandId = either (error . show) id (parseCommandId "command_01h455vb4pex5vsknk084sn02q")

owner, drafter :: SubjectRef
owner = maybe (error "invalid example owner") id (parseSubjectRef "person:owner")
drafter = maybe (error "invalid example drafter") id (parseSubjectRef "agent:drafter")

title :: InstrumentTitle
title = maybe (error "invalid example title") id (parseInstrumentTitle "Starting survey")

createdAt :: UTCTime
createdAt = UTCTime (fromGregorian 2026 12 16) 0
