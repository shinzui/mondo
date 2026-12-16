module Mondo.Response.BehaviorHoles (behaviorWitnesses) where

import Data.List.NonEmpty (NonEmpty (..))
import Data.Time (UTCTime (..), fromGregorian)
import Keiro.Codec.Structural (FixtureCases (..))
import Mondo.Generated.Nominals
import Mondo.Response.Fixtures (answerPatchFixtures)
import Mondo.Response.Generated.BehaviorContract
import Mondo.Response.Generated.Domain
import Mondo.Response.Identity (ResponseSubject (..), RunReference (..))
import Mondo.Response.Path (AnswerPatch)
import Mondo.Subject (parseSubjectRef)
import Numeric.Natural (Natural)

behaviorWitnesses :: [BehaviorWitness]
behaviorWitnesses =
  [ LiveWitness (BehaviorKey "behavior-v1-34305c7da9c27c72") [] (open 1) (Emits (opened :| [])),
    LiveWitness (BehaviorKey "behavior-v1-df91390d1afe7fed") [] (open 0) (RejectedWith InvalidResponseRevision),
    LiveWitness (BehaviorKey "behavior-v1-2f963b331f57f8c8") [opened] (open 1) (NoOpWith ResponseUnchanged),
    LiveWitness (BehaviorKey "behavior-v1-afda34071ac8c98d") [] (save 0) (RejectedWith ResponseNotFound),
    LiveWitness (BehaviorKey "behavior-v1-b71dd65b58bdd000") [opened] (save 0) (Emits (saved :| [])),
    LiveWitness (BehaviorKey "behavior-v1-6a5bcb05dbf26afa") [opened, saved] (save 0) (RejectedWith ResponseChanged)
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

save :: Natural -> ResponseCommand
save count = SaveAnswers (SaveAnswersData response patch count command at)

saved :: ResponseEvent
saved = AnswersSaved (AnswersSavedData response patch 0 command at)

patch :: AnswerPatch
patch = case answerPatchFixtures of FixtureCases ((_, value) :| _) -> value
