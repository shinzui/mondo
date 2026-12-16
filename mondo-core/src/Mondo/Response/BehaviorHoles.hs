module Mondo.Response.BehaviorHoles (behaviorWitnesses) where

import Data.List.NonEmpty (NonEmpty (..))
import Data.Time (UTCTime (..), fromGregorian)
import Keiro.Codec.Structural (FixtureCases (..))
import Mondo.Generated.Nominals
import Mondo.Response.Fixtures (answerPatchFixtures, pathFixtures)
import Mondo.Response.Generated.BehaviorContract
import Mondo.Response.Generated.Domain
import Mondo.Response.Identity (ResponseSubject (..), RunReference (..))
import Mondo.Response.Path (AnswerPatch, Path)
import Mondo.Subject (parseSubjectRef)
import Numeric.Natural (Natural)

behaviorWitnesses :: [BehaviorWitness]
behaviorWitnesses =
  [ LiveWitness (BehaviorKey "behavior-v1-34305c7da9c27c72") [] (open 1) (Emits (opened :| [])),
    LiveWitness (BehaviorKey "behavior-v1-df91390d1afe7fed") [] (open 0) (RejectedWith InvalidResponseRevision),
    -- InProgress
    LiveWitness (BehaviorKey "behavior-v1-2f963b331f57f8c8") [opened] (open 1) (NoOpWith ResponseUnchanged),
    LiveWitness (BehaviorKey "behavior-v1-afda34071ac8c98d") [] (save 0) (RejectedWith ResponseNotFound),
    LiveWitness (BehaviorKey "behavior-v1-b71dd65b58bdd000") [opened] (save 0) (Emits (saved :| [])),
    LiveWitness (BehaviorKey "behavior-v1-6a5bcb05dbf26afa") [opened, saved] (save 0) (RejectedWith ResponseChanged),
    LiveWitness (BehaviorKey "behavior-v1-25c42ca9b6be3a1a") [] (submit 1) (RejectedWith ResponseNotFound),
    LiveWitness (BehaviorKey "behavior-v1-f4c984653c437ab8") [opened, saved] (submit 1) (Emits (submitted :| [])),
    LiveWitness (BehaviorKey "behavior-v1-accec04051b6105d") [opened, saved] (submit 0) (RejectedWith ResponseChanged),
    LiveWitness (BehaviorKey "behavior-v1-2b1ba04763f52eab") [] expire (NoOpWith ResponseUnchanged),
    LiveWitness (BehaviorKey "behavior-v1-2ddb5b7ae24e69ea") [opened] expire (Emits (expired :| [])),
    -- SubmittedState
    LiveWitness (BehaviorKey "behavior-v1-5c0eca43c63f2f18") submittedHistory (open 1) (NoOpWith ResponseUnchanged),
    LiveWitness (BehaviorKey "behavior-v1-6d025c2009fff2de") submittedHistory (save 0) (RejectedWith ResponseEnded),
    LiveWitness (BehaviorKey "behavior-v1-d99160658eba3cb4") submittedHistory (submit 1) (NoOpWith ResponseUnchanged),
    LiveWitness (BehaviorKey "behavior-v1-bd5eda7fd8f51055") submittedHistory (submit 0) (RejectedWith ResponseChanged),
    LiveWitness (BehaviorKey "behavior-v1-ad4e36e456fdd93f") submittedHistory expire (NoOpWith ResponseUnchanged),
    -- ExpiredState
    LiveWitness (BehaviorKey "behavior-v1-1583e6534fc157a9") [opened, expired] (open 1) (RejectedWith ResponseEnded),
    LiveWitness (BehaviorKey "behavior-v1-8c247d5e186aa286") [opened, expired] (save 0) (RejectedWith ResponseEnded),
    LiveWitness (BehaviorKey "behavior-v1-f81a886ad9704cb9") [opened, expired] (submit 1) (RejectedWith ResponseEnded),
    LiveWitness (BehaviorKey "behavior-v1-3cfd1a5145bd76a7") [opened, expired] expire (NoOpWith ResponseUnchanged)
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

submit :: Natural -> ResponseCommand
submit count = SubmitResponse (SubmitResponseData response path count command at)

submitted :: ResponseEvent
submitted = ResponseSubmitted (ResponseSubmittedData response path 1 command at)

submittedHistory :: [ResponseEvent]
submittedHistory = [opened, saved, submitted]

expire :: ResponseCommand
expire = ExpireResponse (ExpireResponseData response command at)

expired :: ResponseEvent
expired = ResponseExpired (ResponseExpiredData response command at)

path :: Path
path = case pathFixtures of FixtureCases ((_, value) :| _) -> value
