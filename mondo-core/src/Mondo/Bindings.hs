module Mondo.Bindings
  ( subjectRefBinding,
    subjectRefFixtures,
    instrumentTitleBinding,
    instrumentTitleFixtures,
  )
where

import Data.Aeson (Value (String))
import Data.List.NonEmpty (NonEmpty (..))
import Keiro.Codec.Nominal (NominalBinding (..), NominalFixture (..), NominalFixtureCases (..))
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
