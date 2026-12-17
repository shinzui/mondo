-- Created once by keiro-dsl. This module is application-owned; review and edit it to accept conformance changes.
module KeiroConformance.Expectations (expectedServiceConformanceFacts) where

expectedServiceConformanceFacts :: [(String, String)]
expectedServiceConformanceFacts =
  [ ("mapped-surface/aggregate-command/Instrument/Definition/Instrument command PublishRevision .definition : Definition", mappedConsequences),
    ("mapped-surface/aggregate-command/Instrument/Definition/Instrument command ReplaceDraft .definition : Definition", mappedConsequences),
    ("mapped-surface/aggregate-command/Instrument/InstrumentDeadline/Instrument command OpenInstrument .deadline : InstrumentDeadline", mappedConsequences),
    ("mapped-surface/aggregate-command/Instrument/InstrumentDeadline/Instrument command SetDeadline .deadline : InstrumentDeadline", mappedConsequences),
    ("mapped-surface/aggregate-command/Instrument/PublicAccess/Instrument command SetPublicAccess .access : PublicAccess", mappedConsequences),
    ("mapped-surface/private-event-payload/Instrument/PublicAccess/Instrument event PublicAccessSet .access : PublicAccess", mappedConsequences),
    ("mapped-surface/projection-event-consumer/catalog-projection:instrument_state_writer:Instrument/PublicAccess/Instrument event PublicAccessSet .access : PublicAccess", mappedConsequences <> authorityTarget),
    ("mapped-surface/projection-event-consumer/catalog-projection:instrument_writer:Instrument/PublicAccess/Instrument event PublicAccessSet .access : PublicAccess", mappedConsequences <> viewTarget),
    ("mapped-surface/private-event-payload/Instrument/Definition/Instrument event DraftReplaced .definition : Definition", mappedConsequences),
    ("mapped-surface/private-event-payload/Instrument/Definition/Instrument event RevisionPublished .definition : Definition", mappedConsequences),
    ("mapped-surface/private-event-payload/Instrument/InstrumentDeadline/Instrument event InstrumentDeadlineSet .deadline : InstrumentDeadline", mappedConsequences),
    ("mapped-surface/private-event-payload/Instrument/InstrumentDeadline/Instrument event InstrumentOpened .deadline : InstrumentDeadline", mappedConsequences),
    ("mapped-surface/projection-event-consumer/catalog-projection:instrument_state_writer:Instrument/Definition/Instrument event DraftReplaced .definition : Definition", mappedConsequences <> authorityTarget),
    ("mapped-surface/projection-event-consumer/catalog-projection:instrument_state_writer:Instrument/Definition/Instrument event RevisionPublished .definition : Definition", mappedConsequences <> authorityTarget),
    ("mapped-surface/projection-event-consumer/catalog-projection:instrument_state_writer:Instrument/InstrumentDeadline/Instrument event InstrumentDeadlineSet .deadline : InstrumentDeadline", mappedConsequences <> authorityTarget),
    ("mapped-surface/projection-event-consumer/catalog-projection:instrument_state_writer:Instrument/InstrumentDeadline/Instrument event InstrumentOpened .deadline : InstrumentDeadline", mappedConsequences <> authorityTarget),
    ("mapped-surface/projection-event-consumer/catalog-projection:instrument_writer:Instrument/Definition/Instrument event DraftReplaced .definition : Definition", mappedConsequences <> viewTarget),
    ("mapped-surface/projection-event-consumer/catalog-projection:instrument_writer:Instrument/Definition/Instrument event RevisionPublished .definition : Definition", mappedConsequences <> viewTarget),
    ("mapped-surface/projection-event-consumer/catalog-projection:instrument_writer:Instrument/InstrumentDeadline/Instrument event InstrumentDeadlineSet .deadline : InstrumentDeadline", mappedConsequences <> viewTarget),
    ("mapped-surface/projection-event-consumer/catalog-projection:instrument_writer:Instrument/InstrumentDeadline/Instrument event InstrumentOpened .deadline : InstrumentDeadline", mappedConsequences <> viewTarget),
    ("mapped-surface/aggregate-command/Invitation/InvitationDeadline/Invitation command ExtendDeadline .deadline : InvitationDeadline", invitationDeadlineConsequences),
    ("mapped-surface/aggregate-command/Invitation/InvitationDeadline/Invitation command InviteLinkHolder .deadline : InvitationDeadline", invitationDeadlineConsequences),
    ("mapped-surface/aggregate-command/Invitation/InvitationDeadline/Invitation command InviteSubject .deadline : InvitationDeadline", invitationDeadlineConsequences),
    ("mapped-surface/private-event-payload/Invitation/InvitationDeadline/Invitation event InvitationDeadlineExtended .deadline : InvitationDeadline", invitationDeadlineConsequences),
    ("mapped-surface/private-event-payload/Invitation/InvitationDeadline/Invitation event LinkHolderInvited .deadline : InvitationDeadline", invitationDeadlineConsequences),
    ("mapped-surface/private-event-payload/Invitation/InvitationDeadline/Invitation event SubjectInvited .deadline : InvitationDeadline", invitationDeadlineConsequences),
    ("mapped-surface/snapshot-register/Invitation/InvitationDeadline/Invitation register deadline : InvitationDeadline", invitationDeadlineConsequences),
    ("mapped-surface/projection-event-consumer/catalog-projection:invitation_authority_writer:Invitation/InvitationDeadline/Invitation event InvitationDeadlineExtended .deadline : InvitationDeadline", invitationDeadlineConsequences <> invitationAuthorityTarget),
    ("mapped-surface/projection-event-consumer/catalog-projection:invitation_authority_writer:Invitation/InvitationDeadline/Invitation event LinkHolderInvited .deadline : InvitationDeadline", invitationDeadlineConsequences <> invitationAuthorityTarget),
    ("mapped-surface/projection-event-consumer/catalog-projection:invitation_authority_writer:Invitation/InvitationDeadline/Invitation event SubjectInvited .deadline : InvitationDeadline", invitationDeadlineConsequences <> invitationAuthorityTarget),
    ("mapped-surface/projection-event-consumer/catalog-projection:invitation_view_writer:Invitation/InvitationDeadline/Invitation event InvitationDeadlineExtended .deadline : InvitationDeadline", invitationDeadlineConsequences <> invitationViewTarget),
    ("mapped-surface/projection-event-consumer/catalog-projection:invitation_view_writer:Invitation/InvitationDeadline/Invitation event LinkHolderInvited .deadline : InvitationDeadline", invitationDeadlineConsequences <> invitationViewTarget),
    ("mapped-surface/projection-event-consumer/catalog-projection:invitation_view_writer:Invitation/InvitationDeadline/Invitation event SubjectInvited .deadline : InvitationDeadline", invitationDeadlineConsequences <> invitationViewTarget),
    ("mapped-surface/aggregate-command/Invitation/LinkDigest/Invitation command InviteLinkHolder .digest : LinkDigest", invitationConsequences),
    ("mapped-surface/aggregate-command/Invitation/LinkDigest/Invitation command IssueLink .digest : LinkDigest", invitationConsequences),
    ("mapped-surface/private-event-payload/Invitation/LinkDigest/Invitation event LinkHolderInvited .digest : LinkDigest", invitationConsequences),
    ("mapped-surface/private-event-payload/Invitation/LinkDigest/Invitation event LinkIssued .digest : LinkDigest", invitationConsequences),
    ("mapped-surface/projection-event-consumer/catalog-projection:invitation_authority_writer:Invitation/LinkDigest/Invitation event LinkHolderInvited .digest : LinkDigest", invitationConsequences <> invitationAuthorityTarget),
    ("mapped-surface/projection-event-consumer/catalog-projection:invitation_authority_writer:Invitation/LinkDigest/Invitation event LinkIssued .digest : LinkDigest", invitationConsequences <> invitationAuthorityTarget),
    ("mapped-surface/projection-event-consumer/catalog-projection:invitation_view_writer:Invitation/LinkDigest/Invitation event LinkHolderInvited .digest : LinkDigest", invitationConsequences <> invitationViewTarget),
    ("mapped-surface/projection-event-consumer/catalog-projection:invitation_view_writer:Invitation/LinkDigest/Invitation event LinkIssued .digest : LinkDigest", invitationConsequences <> invitationViewTarget),
    ("mapped-surface/aggregate-command/Invitation/RecipientReference/Invitation command InviteLinkHolder .recipientReference : RecipientReference", invitationConsequences),
    ("mapped-surface/private-event-payload/Invitation/RecipientReference/Invitation event LinkHolderInvited .recipientReference : RecipientReference", invitationConsequences),
    ("mapped-surface/projection-event-consumer/catalog-projection:invitation_authority_writer:Invitation/RecipientReference/Invitation event LinkHolderInvited .recipientReference : RecipientReference", invitationConsequences <> invitationAuthorityTarget),
    ("mapped-surface/projection-event-consumer/catalog-projection:invitation_view_writer:Invitation/RecipientReference/Invitation event LinkHolderInvited .recipientReference : RecipientReference", invitationConsequences <> invitationViewTarget),
    ("mapped-surface/aggregate-command/Response/AnswerPatch/Response command SaveAnswers .answerPatch : AnswerPatch", responseConsequences),
    ("mapped-surface/private-event-payload/Response/AnswerPatch/Response event AnswersSaved .answerPatch : AnswerPatch", responseConsequences),
    ("mapped-surface/projection-event-consumer/catalog-projection:response_authority_writer:Response/AnswerPatch/Response event AnswersSaved .answerPatch : AnswerPatch", responseConsequences <> responseAuthorityTarget),
    ("mapped-surface/projection-event-consumer/catalog-projection:response_view_writer:Response/AnswerPatch/Response event AnswersSaved .answerPatch : AnswerPatch", responseConsequences <> responseViewTarget),
    ("mapped-surface/aggregate-command/Response/ResponsePathReason/Response command SubmitResponse .submittedPath : StoredResponsePath [] : ResponsePathStep .reason : ResponsePathReason", responseConsequences),
    ("mapped-surface/private-event-payload/Response/ResponsePathReason/Response event ResponseSubmitted .submittedPath : StoredResponsePath [] : ResponsePathStep .reason : ResponsePathReason", responseConsequences),
    ("mapped-surface/projection-event-consumer/catalog-projection:response_authority_writer:Response/ResponsePathReason/Response event ResponseSubmitted .submittedPath : StoredResponsePath [] : ResponsePathStep .reason : ResponsePathReason", responseConsequences <> responseAuthorityTarget),
    ("mapped-surface/projection-event-consumer/catalog-projection:response_view_writer:Response/ResponsePathReason/Response event ResponseSubmitted .submittedPath : StoredResponsePath [] : ResponsePathStep .reason : ResponsePathReason", responseConsequences <> responseViewTarget),
    ("mapped-surface/aggregate-command/Response/ResponsePathStep/Response command SubmitResponse .submittedPath : StoredResponsePath [] : ResponsePathStep", responseConsequences),
    ("mapped-surface/private-event-payload/Response/ResponsePathStep/Response event ResponseSubmitted .submittedPath : StoredResponsePath [] : ResponsePathStep", responseConsequences),
    ("mapped-surface/projection-event-consumer/catalog-projection:response_authority_writer:Response/ResponsePathStep/Response event ResponseSubmitted .submittedPath : StoredResponsePath [] : ResponsePathStep", responseConsequences <> responseAuthorityTarget),
    ("mapped-surface/projection-event-consumer/catalog-projection:response_view_writer:Response/ResponsePathStep/Response event ResponseSubmitted .submittedPath : StoredResponsePath [] : ResponsePathStep", responseConsequences <> responseViewTarget),
    ("mapped-surface/aggregate-command/Response/ResponseSubject/Response command OpenResponse .subject : ResponseSubject", responseConsequences),
    ("mapped-surface/private-event-payload/Response/ResponseSubject/Response event ResponseOpened .subject : ResponseSubject", responseConsequences),
    ("mapped-surface/projection-event-consumer/catalog-projection:response_authority_writer:Response/ResponseSubject/Response event ResponseOpened .subject : ResponseSubject", responseConsequences <> responseAuthorityTarget),
    ("mapped-surface/projection-event-consumer/catalog-projection:response_view_writer:Response/ResponseSubject/Response event ResponseOpened .subject : ResponseSubject", responseConsequences <> responseViewTarget),
    ("mapped-surface/aggregate-command/Response/RunReference/Response command OpenResponse .runReference : RunReference", responseConsequences),
    ("mapped-surface/private-event-payload/Response/RunReference/Response event ResponseOpened .runReference : RunReference", responseConsequences),
    ("mapped-surface/projection-event-consumer/catalog-projection:response_authority_writer:Response/RunReference/Response event ResponseOpened .runReference : RunReference", responseConsequences <> responseAuthorityTarget),
    ("mapped-surface/projection-event-consumer/catalog-projection:response_view_writer:Response/RunReference/Response event ResponseOpened .runReference : RunReference", responseConsequences <> responseViewTarget),
    ("mapped-surface/aggregate-command/Response/StoredResponsePath/Response command SubmitResponse .submittedPath : StoredResponsePath", responseConsequences),
    ("mapped-surface/private-event-payload/Response/StoredResponsePath/Response event ResponseSubmitted .submittedPath : StoredResponsePath", responseConsequences),
    ("mapped-surface/projection-event-consumer/catalog-projection:response_authority_writer:Response/StoredResponsePath/Response event ResponseSubmitted .submittedPath : StoredResponsePath", responseConsequences <> responseAuthorityTarget),
    ("mapped-surface/projection-event-consumer/catalog-projection:response_view_writer:Response/StoredResponsePath/Response event ResponseSubmitted .submittedPath : StoredResponsePath", responseConsequences <> responseViewTarget),
    ("mapped-surface/aggregate-command/Response/AnswerPatch/Response command SubmitVisitorResponse .answerPatch : AnswerPatch", responseConsequences),
    ("mapped-surface/aggregate-command/Response/ResponsePathReason/Response command SubmitVisitorResponse .submittedPath : StoredResponsePath [] : ResponsePathStep .reason : ResponsePathReason", responseConsequences),
    ("mapped-surface/aggregate-command/Response/ResponsePathStep/Response command SubmitVisitorResponse .submittedPath : StoredResponsePath [] : ResponsePathStep", responseConsequences),
    ("mapped-surface/aggregate-command/Response/StoredResponsePath/Response command SubmitVisitorResponse .submittedPath : StoredResponsePath", responseConsequences),
    ("mapped-surface/private-event-payload/Response/AnswerPatch/Response event VisitorResponseSubmitted .answerPatch : AnswerPatch", responseConsequences),
    ("mapped-surface/private-event-payload/Response/ResponsePathReason/Response event VisitorResponseSubmitted .submittedPath : StoredResponsePath [] : ResponsePathStep .reason : ResponsePathReason", responseConsequences),
    ("mapped-surface/private-event-payload/Response/ResponsePathStep/Response event VisitorResponseSubmitted .submittedPath : StoredResponsePath [] : ResponsePathStep", responseConsequences),
    ("mapped-surface/private-event-payload/Response/StoredResponsePath/Response event VisitorResponseSubmitted .submittedPath : StoredResponsePath", responseConsequences),
    ("mapped-surface/projection-event-consumer/catalog-projection:response_authority_writer:Response/AnswerPatch/Response event VisitorResponseSubmitted .answerPatch : AnswerPatch", responseConsequences <> responseAuthorityTarget),
    ("mapped-surface/projection-event-consumer/catalog-projection:response_authority_writer:Response/ResponsePathReason/Response event VisitorResponseSubmitted .submittedPath : StoredResponsePath [] : ResponsePathStep .reason : ResponsePathReason", responseConsequences <> responseAuthorityTarget),
    ("mapped-surface/projection-event-consumer/catalog-projection:response_authority_writer:Response/ResponsePathStep/Response event VisitorResponseSubmitted .submittedPath : StoredResponsePath [] : ResponsePathStep", responseConsequences <> responseAuthorityTarget),
    ("mapped-surface/projection-event-consumer/catalog-projection:response_authority_writer:Response/StoredResponsePath/Response event VisitorResponseSubmitted .submittedPath : StoredResponsePath", responseConsequences <> responseAuthorityTarget),
    ("mapped-surface/projection-event-consumer/catalog-projection:response_view_writer:Response/AnswerPatch/Response event VisitorResponseSubmitted .answerPatch : AnswerPatch", responseConsequences <> responseViewTarget),
    ("mapped-surface/projection-event-consumer/catalog-projection:response_view_writer:Response/ResponsePathReason/Response event VisitorResponseSubmitted .submittedPath : StoredResponsePath [] : ResponsePathStep .reason : ResponsePathReason", responseConsequences <> responseViewTarget),
    ("mapped-surface/projection-event-consumer/catalog-projection:response_view_writer:Response/ResponsePathStep/Response event VisitorResponseSubmitted .submittedPath : StoredResponsePath [] : ResponsePathStep", responseConsequences <> responseViewTarget),
    ("mapped-surface/projection-event-consumer/catalog-projection:response_view_writer:Response/StoredResponsePath/Response event VisitorResponseSubmitted .submittedPath : StoredResponsePath", responseConsequences <> responseViewTarget)
  ]

mappedConsequences :: String
mappedConsequences =
  "consumer-build:Instrument,"
    <> "consumer-build:catalog-projection:instrument_state_writer:Instrument,"
    <> "consumer-build:catalog-projection:instrument_writer:Instrument,"
    <> "private-event-history:Instrument,"
    <> "projection-handler-review:catalog-projection:instrument_state_writer:Instrument,"
    <> "projection-handler-review:catalog-projection:instrument_writer:Instrument,"
    <> "projection-rebuild:catalog-projection:instrument_state_writer:Instrument:instrument_authority,"
    <> "projection-rebuild:catalog-projection:instrument_writer:Instrument:instrument_views"

authorityTarget :: String
authorityTarget = ";projection-operation:group=instrument_authority;targets=instrument_drafts,instrument_state,question_domains,revisions;read-models=instrument_state_lookup;replayable=yes"

viewTarget :: String
viewTarget = ";projection-operation:group=instrument_views;targets=instruments;read-models=instrument_view;replayable=yes"

invitationConsequences :: String
invitationConsequences = invitationConsumer <> invitationProjection

invitationDeadlineConsequences :: String
invitationDeadlineConsequences = invitationConsumer <> "snapshot-hydration:Invitation," <> invitationProjection

invitationConsumer :: String
invitationConsumer =
  "consumer-build:Invitation,"
    <> "consumer-build:catalog-projection:invitation_authority_writer:Invitation,"
    <> "consumer-build:catalog-projection:invitation_view_writer:Invitation,"
    <> "private-event-history:Invitation,"

invitationProjection :: String
invitationProjection =
  "projection-handler-review:catalog-projection:invitation_authority_writer:Invitation,"
    <> "projection-handler-review:catalog-projection:invitation_view_writer:Invitation,"
    <> "projection-rebuild:catalog-projection:invitation_authority_writer:Invitation:invitation_authority,"
    <> "projection-rebuild:catalog-projection:invitation_view_writer:Invitation:invitation_views"

invitationAuthorityTarget :: String
invitationAuthorityTarget = ";projection-operation:group=invitation_authority;targets=invitation_identity,invitation_links;read-models=;replayable=yes"

invitationViewTarget :: String
invitationViewTarget = ";projection-operation:group=invitation_views;targets=invitations;read-models=invitation_view;replayable=yes"

responseConsequences :: String
responseConsequences =
  "consumer-build:Response,"
    <> "consumer-build:catalog-projection:response_authority_writer:Response,"
    <> "consumer-build:catalog-projection:response_view_writer:Response,"
    <> "private-event-history:Response,"
    <> "projection-handler-review:catalog-projection:response_authority_writer:Response,"
    <> "projection-handler-review:catalog-projection:response_view_writer:Response,"
    <> "projection-rebuild:catalog-projection:response_authority_writer:Response:response_authority,"
    <> "projection-rebuild:catalog-projection:response_view_writer:Response:response_views"

responseAuthorityTarget :: String
responseAuthorityTarget = ";projection-operation:group=response_authority;targets=response_state;read-models=;replayable=yes"

responseViewTarget :: String
responseViewTarget = ";projection-operation:group=response_views;targets=response_answers,response_path_steps,responses;read-models=response_view;replayable=yes"
