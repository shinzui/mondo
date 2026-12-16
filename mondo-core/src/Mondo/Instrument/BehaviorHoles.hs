module Mondo.Instrument.BehaviorHoles (behaviorWitnesses) where

import Data.List.NonEmpty (NonEmpty (..))
import Data.Time.Calendar (fromGregorian)
import Data.Time.Clock (UTCTime (..))
import Mondo.Generated.Nominals
import Mondo.Instrument.Generated.BehaviorContract
import Mondo.Instrument.Generated.Domain
import Mondo.Instrument.Title (InstrumentTitle, parseInstrumentTitle)
import Mondo.Subject (SubjectRef, parseSubjectRef)

behaviorWitnesses :: [BehaviorWitness]
behaviorWitnesses =
  [ LiveWitness
      (BehaviorKey "behavior-v1-34f95b08d6c69f1d")
      []
      (create Confidential)
      (RejectedWith IdentityPolicyNotSupported),
    LiveWitness
      (BehaviorKey "behavior-v1-84a053b566bea44a")
      []
      (create Attributed)
      (Emits (created :| [])),
    LiveWitness
      (BehaviorKey "behavior-v1-e84c5172efff895d")
      [created]
      (create Attributed)
      (RejectedWith InstrumentAlreadyExists)
  ]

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
