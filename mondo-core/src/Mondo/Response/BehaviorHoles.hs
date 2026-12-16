module Mondo.Response.BehaviorHoles (behaviorWitnesses) where

import Data.List.NonEmpty (NonEmpty (..))
import Data.Time (UTCTime (..), fromGregorian)
import Mondo.Generated.Nominals
import Mondo.Response.Generated.BehaviorContract
import Mondo.Response.Generated.Domain
import Mondo.Response.Identity (ResponseSubject (..), RunReference (..))
import Mondo.Subject (parseSubjectRef)
import Numeric.Natural (Natural)

behaviorWitnesses :: [BehaviorWitness]
behaviorWitnesses =
  [ LiveWitness (BehaviorKey "behavior-v1-34305c7da9c27c72") [] (open 1) (Emits (opened :| [])),
    LiveWitness (BehaviorKey "behavior-v1-df91390d1afe7fed") [] (open 0) (RejectedWith InvalidResponseRevision),
    LiveWitness (BehaviorKey "behavior-v1-2f963b331f57f8c8") [opened] (open 1) (NoOpWith ResponseUnchanged)
  ]

open :: Natural -> ResponseCommand
open revision =
  OpenResponse (OpenResponseData response instrument revision Attributed PersonRespondent subject ViaApi run command at)

opened :: ResponseEvent
opened = ResponseOpened (ResponseOpenedData response instrument 1 Attributed PersonRespondent subject ViaApi run command at)

response :: ResponseId
response = either (error . show) id (parseResponseId "response_01h455vb4pex5vsknk084sn02q")

instrument :: InstrumentId
instrument = either (error . show) id (parseInstrumentId "instrument_01h455vb4pex5vsknk084sn02q")

command :: CommandId
command = either (error . show) id (parseCommandId "command_01h455vb4pex5vsknk084sn02q")

subject :: ResponseSubject
subject = ResponseSubject (parseSubjectRef "person:respondent")

run :: RunReference
run = RunReference Nothing

at :: UTCTime
at = UTCTime (fromGregorian 2026 12 16) 0
