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
import Mondo.Instrument.Schedule (InstrumentDeadline (..))
import Mondo.Instrument.Title (InstrumentTitle, instrumentTitleBinding)
import Mondo.Invitation.Types (InvitationDeadline (..), LinkDigest (..), RecipientReference (..), invitationDeadline)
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
