module Mondo.Bindings
  ( subjectRefBinding,
    subjectRefFixtures,
    instrumentTitleBinding,
    instrumentTitleFixtures,
    deadlineBinding,
    deadlineFixtures,
  )
where

import Data.Aeson (Value (String))
import Data.List.NonEmpty (NonEmpty (..))
import Data.Time (UTCTime (..), fromGregorian)
import Keiro.Codec.Nominal (NominalBinding (..), NominalFixture (..), NominalFixtureCases (..))
import Keiro.Codec.Structural (FixtureCases (..), StructuralBinding (..))
import Mondo.Instrument.Schedule (InstrumentDeadline (..))
import Mondo.Instrument.Title (InstrumentTitle, instrumentTitleBinding)
import Mondo.Subject (SubjectRef, subjectRefBinding)

subjectRefFixtures :: NominalFixtureCases SubjectRef
subjectRefFixtures = NominalFixtureCases (person :| [agent])
  where
    person = NominalFixture "person subject" (String "person:owner") (nominalFromRepresentation subjectRefBinding "person:owner")
    agent = NominalFixture "agent subject" (String "agent:drafter") (nominalFromRepresentation subjectRefBinding "agent:drafter")

instrumentTitleFixtures :: NominalFixtureCases InstrumentTitle
instrumentTitleFixtures = NominalFixtureCases (title :| [])
  where
    title = NominalFixture "Unicode title" (String "進捗 check") (nominalFromRepresentation instrumentTitleBinding "進捗 check")

deadlineBinding :: StructuralBinding InstrumentDeadline (Maybe UTCTime)
deadlineBinding = StructuralBinding (.deadlineTime) InstrumentDeadline

deadlineFixtures :: FixtureCases InstrumentDeadline
deadlineFixtures =
  FixtureCases $
    ("no deadline", InstrumentDeadline Nothing)
      :| [("configured deadline", InstrumentDeadline (Just (UTCTime (fromGregorian 2027 1 1) 0)))]
