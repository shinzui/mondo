module Mondo.Bindings
  ( subjectRefBinding,
    subjectRefFixtures,
    instrumentTitleBinding,
    instrumentTitleFixtures,
    deadlineBinding,
    deadlineFixtures,
    initialInvitationDeadline,
    invitationDeadlineBinding,
    invitationDeadlineFixtures,
    linkDigestBinding,
    linkDigestFixtures,
    recipientReferenceBinding,
    recipientReferenceFixtures,
    responseSubjectBinding,
    responseSubjectFixtures,
    runReferenceBinding,
    runReferenceFixtures,
    responsePathReasonBinding,
    responsePathStepBinding,
    responsePathBinding,
  )
where

import Data.Aeson (Value (String))
import Data.ByteString (ByteString)
import Data.ByteString qualified as Bytes
import Data.List.NonEmpty (NonEmpty (..))
import Data.Text (Text)
import Data.Time (UTCTime (..), fromGregorian)
import Keiro.Codec.Nominal (NominalBinding (..), NominalFixture (..), NominalFixtureCases (..))
import Keiro.Codec.Structural (FixtureCases (..), StructuralBinding (..))
import Mondo.Generated.Structural.Shape.InvitationDeadline qualified as Shape
import Mondo.Generated.Structural.Shape.ResponsePathReason qualified as PathReasonShape
import Mondo.Generated.Structural.Shape.ResponsePathStep qualified as PathStepShape
import Mondo.Generated.Structural.Shape.StoredResponsePath (StoredResponsePathShape)
import Mondo.Instrument.Schedule (InstrumentDeadline (..))
import Mondo.Instrument.Title (InstrumentTitle, instrumentTitleBinding)
import Mondo.Invitation.Types (InvitationDeadline (..), LinkDigest (..), RecipientReference (..), invitationDeadline)
import Mondo.Response.Identity (ResponseSubject (..), RunReference (..))
import Mondo.Response.Path (Path (..), PathReason (..), PathStep (..))
import Mondo.Subject (SubjectRef, parseSubjectRef, subjectRefBinding)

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

initialInvitationDeadline :: InvitationDeadline
initialInvitationDeadline = invitationDeadline Nothing

invitationDeadlineBinding :: StructuralBinding InvitationDeadline Shape.InvitationDeadlineShape
invitationDeadlineBinding =
  StructuralBinding
    (\(InvitationDeadline enabled instant) -> Shape.InvitationDeadline enabled instant)
    (\(Shape.InvitationDeadline enabled instant) -> InvitationDeadline enabled instant)

invitationDeadlineFixtures :: FixtureCases InvitationDeadline
invitationDeadlineFixtures =
  FixtureCases
    ( ("no invitation deadline", initialInvitationDeadline)
        :| [("dated invitation", invitationDeadline (Just (UTCTime (fromGregorian 2027 1 1) 0)))]
    )

linkDigestBinding :: StructuralBinding LinkDigest ByteString
linkDigestBinding = StructuralBinding (.digestBytes) LinkDigest

linkDigestFixtures :: FixtureCases LinkDigest
linkDigestFixtures =
  FixtureCases (("SHA-256 digest with leading zero", LinkDigest (Bytes.pack [0 .. 31])) :| [])

recipientReferenceBinding :: StructuralBinding RecipientReference (Maybe Text)
recipientReferenceBinding = StructuralBinding (.recipientText) RecipientReference

recipientReferenceFixtures :: FixtureCases RecipientReference
recipientReferenceFixtures =
  FixtureCases
    ( ("no recipient reference", RecipientReference Nothing)
        :| [("caller-defined Unicode reference", RecipientReference (Just "招待 10"))]
    )

responseSubjectBinding :: StructuralBinding ResponseSubject (Maybe SubjectRef)
responseSubjectBinding = StructuralBinding (.reference) ResponseSubject

responseSubjectFixtures :: FixtureCases ResponseSubject
responseSubjectFixtures =
  FixtureCases
    (("link holder", ResponseSubject Nothing) :| [("signed-in respondent", ResponseSubject (parseSubjectRef "person:respondent"))])

runReferenceBinding :: StructuralBinding RunReference (Maybe Text)
runReferenceBinding = StructuralBinding (.value) RunReference

runReferenceFixtures :: FixtureCases RunReference
runReferenceFixtures =
  FixtureCases
    (("no run reference", RunReference Nothing) :| [("caller-defined run reference", RunReference (Just "fixture-run-1"))])

responsePathReasonBinding :: StructuralBinding PathReason PathReasonShape.ResponsePathReasonShape
responsePathReasonBinding = StructuralBinding reasonToShape reasonFromShape

reasonToShape :: PathReason -> PathReasonShape.ResponsePathReasonShape
reasonToShape = \case
  Unconditional -> PathReasonShape.Unconditional
  ConditionMet -> PathReasonShape.ConditionMet
  ConditionNotMet -> PathReasonShape.ConditionNotMet

reasonFromShape :: PathReasonShape.ResponsePathReasonShape -> PathReason
reasonFromShape = \case
  PathReasonShape.Unconditional -> Unconditional
  PathReasonShape.ConditionMet -> ConditionMet
  PathReasonShape.ConditionNotMet -> ConditionNotMet

responsePathStepBinding :: StructuralBinding PathStep PathStepShape.ResponsePathStepShape
responsePathStepBinding = StructuralBinding pathStepToShape pathStepFromShape

pathStepToShape :: PathStep -> PathStepShape.ResponsePathStepShape
pathStepToShape (PathStep question asked reason) = PathStepShape.ResponsePathStep question asked (reasonToShape reason)

pathStepFromShape :: PathStepShape.ResponsePathStepShape -> PathStep
pathStepFromShape (PathStepShape.ResponsePathStep question asked reason) = PathStep question asked (reasonFromShape reason)

responsePathBinding :: StructuralBinding Path StoredResponsePathShape
responsePathBinding = StructuralBinding (map pathStepToShape . (.steps)) (Path . map pathStepFromShape)
