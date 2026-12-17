# Domain lifecycles

## Instrument

```mermaid
stateDiagram-v2
    [*] --> InstrumentMissing
    InstrumentMissing --> InstrumentDraft : CreateInstrument / InstrumentCreated<br/>u: (keep)<br/>g: (CreateInstrument &amp;&amp; CreateInstrument.identityPolicy.IdentityPolicy == &quot;attributed&quot;)
    InstrumentMissing --> InstrumentMissing : CreateInstrument / ε<br/>u: (keep)<br/>g: (CreateInstrument &amp;&amp; !(CreateInstrument.identityPolicy.IdentityPolicy == &quot;attributed&quot;))
    InstrumentMissing --> InstrumentMissing : ReplaceDraft / ε<br/>u: (keep)<br/>g: ReplaceDraft
    InstrumentMissing --> InstrumentMissing : PublishRevision / ε<br/>u: (keep)<br/>g: PublishRevision
    InstrumentMissing --> InstrumentMissing : ChangeSettings / ε<br/>u: (keep)<br/>g: ChangeSettings
    InstrumentMissing --> InstrumentMissing : ChangeIdentityPolicy / ε<br/>u: (keep)<br/>g: ChangeIdentityPolicy
    InstrumentMissing --> InstrumentMissing : OpenInstrument / ε<br/>u: (keep)<br/>g: OpenInstrument
    InstrumentMissing --> InstrumentMissing : SetDeadline / ε<br/>u: (keep)<br/>g: SetDeadline
    InstrumentMissing --> InstrumentMissing : CloseInstrument / ε<br/>u: (keep)<br/>g: CloseInstrument
    InstrumentMissing --> InstrumentMissing : SetPublicAccess / ε<br/>u: (keep)<br/>g: SetPublicAccess
    InstrumentDraft --> InstrumentDraft : CreateInstrument / ε<br/>u: (keep)<br/>g: CreateInstrument
    InstrumentDraft --> InstrumentDraft : ReplaceDraft / DraftReplaced<br/>u: draftSequence := ReplaceDraft.draftSequence, (keep)<br/>g: (ReplaceDraft &amp;&amp; ReplaceDraft.draftSequence == (draftSequence + 1))
    InstrumentDraft --> InstrumentDraft : ReplaceDraft / ε<br/>u: (keep)<br/>g: (ReplaceDraft &amp;&amp; !(ReplaceDraft.draftSequence == (draftSequence + 1)))
    InstrumentDraft --> InstrumentDraft : PublishRevision / ε<br/>u: (keep)<br/>g: (PublishRevision &amp;&amp; !(PublishRevision.publisherKind.SubjectKind == &quot;person&quot;))
    InstrumentDraft --> InstrumentDraft : PublishRevision / ε<br/>u: (keep)<br/>g: (PublishRevision &amp;&amp; (PublishRevision.publisherKind.SubjectKind == &quot;person&quot; &amp;&amp; !(PublishRevision.revisionNumber == (revisionNumber + 1))))
    InstrumentDraft --> InstrumentDraft : PublishRevision / ε<br/>u: (keep)<br/>g: (PublishRevision &amp;&amp; ((PublishRevision.publisherKind.SubjectKind == &quot;person&quot; &amp;&amp; PublishRevision.revisionNumber == (revisionNumber + 1)) &amp;&amp; draftSequence == 0))
    InstrumentDraft --> InstrumentDraft : PublishRevision / ε<br/>u: (keep)<br/>g: (PublishRevision &amp;&amp; (((PublishRevision.publisherKind.SubjectKind == &quot;person&quot; &amp;&amp; PublishRevision.revisionNumber == (revisionNumber + 1)) &amp;&amp; draftSequence ＞ 0) &amp;&amp; !(PublishRevision.draftSequence == draftSequence)))
    InstrumentDraft --> InstrumentDraft : PublishRevision / RevisionPublished<br/>u: revisionNumber := PublishRevision.revisionNumber, (keep)<br/>g: (PublishRevision &amp;&amp; (((PublishRevision.publisherKind.SubjectKind == &quot;person&quot; &amp;&amp; PublishRevision.revisionNumber == (revisionNumber + 1)) &amp;&amp; draftSequence ＞ 0) &amp;&amp; PublishRevision.draftSequence == draftSequence))
    InstrumentDraft --> InstrumentDraft : SetDeadline / InstrumentDeadlineSet<br/>u: (keep)<br/>g: SetDeadline
    InstrumentDraft --> InstrumentDraft : ChangeSettings / InstrumentSettingsChanged<br/>u: retentionDays := ChangeSettings.retentionDays, (keep)<br/>g: (ChangeSettings &amp;&amp; ChangeSettings.minimumGroupSize ＞ 0)
    InstrumentDraft --> InstrumentDraft : ChangeSettings / ε<br/>u: (keep)<br/>g: (ChangeSettings &amp;&amp; ChangeSettings.minimumGroupSize == 0)
    InstrumentDraft --> InstrumentDraft : ChangeIdentityPolicy / InstrumentIdentityPolicyChanged<br/>u: (keep)<br/>g: (ChangeIdentityPolicy &amp;&amp; ChangeIdentityPolicy.identityPolicy.IdentityPolicy == &quot;attributed&quot;)
    InstrumentDraft --> InstrumentDraft : ChangeIdentityPolicy / ε<br/>u: (keep)<br/>g: (ChangeIdentityPolicy &amp;&amp; !(ChangeIdentityPolicy.identityPolicy.IdentityPolicy == &quot;attributed&quot;))
    InstrumentDraft --> InstrumentDraft : OpenInstrument / ε<br/>u: (keep)<br/>g: (OpenInstrument &amp;&amp; revisionNumber == 0)
    InstrumentDraft --> InstrumentDraft : OpenInstrument / ε<br/>u: (keep)<br/>g: (OpenInstrument &amp;&amp; (revisionNumber ＞ 0 &amp;&amp; retentionDays == 0))
    InstrumentDraft --> InstrumentOpen : OpenInstrument / InstrumentOpened<br/>u: (keep)<br/>g: (OpenInstrument &amp;&amp; (revisionNumber ＞ 0 &amp;&amp; retentionDays ＞ 0))
    InstrumentDraft --> InstrumentDraft : SetPublicAccess / ε<br/>u: (keep)<br/>g: (SetPublicAccess &amp;&amp; !(SetPublicAccess.actorKind.SubjectKind == &quot;person&quot;))
    InstrumentDraft --> InstrumentDraft : SetPublicAccess / PublicAccessSet<br/>u: (keep)<br/>g: (SetPublicAccess &amp;&amp; SetPublicAccess.actorKind.SubjectKind == &quot;person&quot;)
    InstrumentDraft --> InstrumentDraft : CloseInstrument / ε<br/>u: (keep)<br/>g: CloseInstrument
    InstrumentOpen --> InstrumentOpen : CreateInstrument / ε<br/>u: (keep)<br/>g: CreateInstrument
    InstrumentOpen --> InstrumentOpen : ReplaceDraft / DraftReplaced<br/>u: draftSequence := ReplaceDraft.draftSequence, (keep)<br/>g: (ReplaceDraft &amp;&amp; ReplaceDraft.draftSequence == (draftSequence + 1))
    InstrumentOpen --> InstrumentOpen : ReplaceDraft / ε<br/>u: (keep)<br/>g: (ReplaceDraft &amp;&amp; !(ReplaceDraft.draftSequence == (draftSequence + 1)))
    InstrumentOpen --> InstrumentOpen : PublishRevision / ε<br/>u: (keep)<br/>g: (PublishRevision &amp;&amp; !(PublishRevision.publisherKind.SubjectKind == &quot;person&quot;))
    InstrumentOpen --> InstrumentOpen : PublishRevision / ε<br/>u: (keep)<br/>g: (PublishRevision &amp;&amp; (PublishRevision.publisherKind.SubjectKind == &quot;person&quot; &amp;&amp; !(PublishRevision.revisionNumber == (revisionNumber + 1))))
    InstrumentOpen --> InstrumentOpen : PublishRevision / ε<br/>u: (keep)<br/>g: (PublishRevision &amp;&amp; ((PublishRevision.publisherKind.SubjectKind == &quot;person&quot; &amp;&amp; PublishRevision.revisionNumber == (revisionNumber + 1)) &amp;&amp; !(PublishRevision.draftSequence == draftSequence)))
    InstrumentOpen --> InstrumentOpen : PublishRevision / RevisionPublished<br/>u: revisionNumber := PublishRevision.revisionNumber, (keep)<br/>g: (PublishRevision &amp;&amp; ((PublishRevision.publisherKind.SubjectKind == &quot;person&quot; &amp;&amp; PublishRevision.revisionNumber == (revisionNumber + 1)) &amp;&amp; PublishRevision.draftSequence == draftSequence))
    InstrumentOpen --> InstrumentOpen : SetDeadline / InstrumentDeadlineSet<br/>u: (keep)<br/>g: SetDeadline
    InstrumentOpen --> InstrumentOpen : ChangeSettings / ε<br/>u: (keep)<br/>g: ChangeSettings
    InstrumentOpen --> InstrumentOpen : ChangeIdentityPolicy / ε<br/>u: (keep)<br/>g: ChangeIdentityPolicy
    InstrumentOpen --> InstrumentOpen : OpenInstrument / ε<br/>u: (keep)<br/>g: OpenInstrument
    InstrumentOpen --> InstrumentOpen : SetPublicAccess / ε<br/>u: (keep)<br/>g: (SetPublicAccess &amp;&amp; !(SetPublicAccess.actorKind.SubjectKind == &quot;person&quot;))
    InstrumentOpen --> InstrumentOpen : SetPublicAccess / PublicAccessSet<br/>u: (keep)<br/>g: (SetPublicAccess &amp;&amp; SetPublicAccess.actorKind.SubjectKind == &quot;person&quot;)
    InstrumentOpen --> InstrumentClosedState : CloseInstrument / InstrumentClosed<br/>u: (keep)<br/>g: CloseInstrument
    InstrumentClosedState --> InstrumentClosedState : CreateInstrument / ε<br/>u: (keep)<br/>g: CreateInstrument
    InstrumentClosedState --> InstrumentClosedState : ReplaceDraft / ε<br/>u: (keep)<br/>g: ReplaceDraft
    InstrumentClosedState --> InstrumentClosedState : PublishRevision / ε<br/>u: (keep)<br/>g: PublishRevision
    InstrumentClosedState --> InstrumentClosedState : ChangeSettings / ε<br/>u: (keep)<br/>g: ChangeSettings
    InstrumentClosedState --> InstrumentClosedState : ChangeIdentityPolicy / ε<br/>u: (keep)<br/>g: ChangeIdentityPolicy
    InstrumentClosedState --> InstrumentClosedState : OpenInstrument / ε<br/>u: (keep)<br/>g: OpenInstrument
    InstrumentClosedState --> InstrumentClosedState : SetDeadline / ε<br/>u: (keep)<br/>g: SetDeadline
    InstrumentClosedState --> InstrumentClosedState : CloseInstrument / ε<br/>u: (keep)<br/>g: CloseInstrument
    InstrumentClosedState --> InstrumentClosedState : SetPublicAccess / ε<br/>u: (keep)<br/>g: SetPublicAccess
```

## Invitation

```mermaid
stateDiagram-v2
    [*] --> InvitationMissing
    InvitationMissing --> InvitationIssued : InviteSubject / SubjectInvited<br/>u: deadline := InviteSubject.deadline, (keep)<br/>g: InviteSubject
    InvitationMissing --> InvitationIssued : InviteLinkHolder / LinkHolderInvited<br/>u: activeLink := True, lastLinkNumber := InviteLinkHolder.linkNumber, linkHolder := True, deadline := InviteLinkHolder.deadline, (keep)<br/>g: (InviteLinkHolder &amp;&amp; InviteLinkHolder.linkNumber == 1)
    InvitationMissing --> InvitationMissing : InviteLinkHolder / ε<br/>u: (keep)<br/>g: (InviteLinkHolder &amp;&amp; !(InviteLinkHolder.linkNumber == 1))
    InvitationMissing --> InvitationMissing : IssueLink / ε<br/>u: (keep)<br/>g: IssueLink
    InvitationMissing --> InvitationMissing : RevokeLink / ε<br/>u: (keep)<br/>g: RevokeLink
    InvitationMissing --> InvitationMissing : RevokeInvitation / ε<br/>u: (keep)<br/>g: RevokeInvitation
    InvitationMissing --> InvitationMissing : ExtendDeadline / ε<br/>u: (keep)<br/>g: ExtendDeadline
    InvitationMissing --> InvitationMissing : DeclineInvitation / ε<br/>u: (keep)<br/>g: DeclineInvitation
    InvitationMissing --> InvitationMissing : ExpireInvitation / ε<br/>u: (keep)<br/>g: ExpireInvitation
    InvitationMissing --> InvitationMissing : ExpireInvitationOnClose / ε<br/>u: (keep)<br/>g: ExpireInvitationOnClose
    InvitationIssued --> InvitationIssued : InviteSubject / ε<br/>u: (keep)<br/>g: InviteSubject
    InvitationIssued --> InvitationIssued : InviteLinkHolder / ε<br/>u: (keep)<br/>g: InviteLinkHolder
    InvitationIssued --> InvitationIssued : IssueLink / ε<br/>u: (keep)<br/>g: (IssueLink &amp;&amp; linkHolder == False)
    InvitationIssued --> InvitationIssued : IssueLink / ε<br/>u: (keep)<br/>g: (IssueLink &amp;&amp; (linkHolder == True &amp;&amp; !(IssueLink.linkNumber == (lastLinkNumber + 1))))
    InvitationIssued --> InvitationIssued : IssueLink / LinkIssued<br/>u: activeLink := True, lastLinkNumber := IssueLink.linkNumber, (keep)<br/>g: (IssueLink &amp;&amp; (linkHolder == True &amp;&amp; IssueLink.linkNumber == (lastLinkNumber + 1)))
    InvitationIssued --> InvitationIssued : RevokeLink / LinkRevoked<br/>u: activeLink := False, (keep)<br/>g: (RevokeLink &amp;&amp; (activeLink == True &amp;&amp; RevokeLink.linkNumber == lastLinkNumber))
    InvitationIssued --> InvitationIssued : RevokeLink / ε<br/>u: (keep)<br/>g: (RevokeLink &amp;&amp; (activeLink == False &#124;&#124; !(RevokeLink.linkNumber == lastLinkNumber)))
    InvitationIssued --> InvitationRevokedState : RevokeInvitation / InvitationRevoked<br/>u: activeLink := False, (keep)<br/>g: RevokeInvitation
    InvitationIssued --> InvitationIssued : ExtendDeadline / InvitationDeadlineExtended<br/>u: deadline := ExtendDeadline.deadline, (keep)<br/>g: (ExtendDeadline &amp;&amp; (((deadline./enabled == True &amp;&amp; ExtendDeadline.deadline./enabled == True) &amp;&amp; ExtendDeadline.changedAt ＜ deadline./instant) &amp;&amp; ExtendDeadline.deadline./instant ＞ deadline./instant))
    InvitationIssued --> InvitationIssued : ExtendDeadline / ε<br/>u: (keep)<br/>g: (ExtendDeadline &amp;&amp; (((deadline./enabled == False &#124;&#124; ExtendDeadline.deadline./enabled == False) &#124;&#124; ExtendDeadline.changedAt ＞= deadline./instant) &#124;&#124; ExtendDeadline.deadline./instant ＜= deadline./instant))
    InvitationIssued --> InvitationDeclinedState : DeclineInvitation / InvitationDeclined<br/>u: activeLink := False, (keep)<br/>g: DeclineInvitation
    InvitationIssued --> InvitationExpiredState : ExpireInvitation / InvitationExpired<br/>u: activeLink := False, (keep)<br/>g: (ExpireInvitation &amp;&amp; ((deadline./enabled == True &amp;&amp; ExpireInvitation.expectedDeadline == deadline./instant) &amp;&amp; ExpireInvitation.changedAt ＞= deadline./instant))
    InvitationIssued --> InvitationIssued : ExpireInvitation / ε<br/>u: (keep)<br/>g: (ExpireInvitation &amp;&amp; ((deadline./enabled == False &#124;&#124; !(ExpireInvitation.expectedDeadline == deadline./instant)) &#124;&#124; ExpireInvitation.changedAt ＜ deadline./instant))
    InvitationIssued --> InvitationExpiredState : ExpireInvitationOnClose / InvitationExpiredOnClose<br/>u: activeLink := False, (keep)<br/>g: ExpireInvitationOnClose
    InvitationDeclinedState --> InvitationDeclinedState : InviteSubject / ε<br/>u: (keep)<br/>g: InviteSubject
    InvitationDeclinedState --> InvitationDeclinedState : InviteLinkHolder / ε<br/>u: (keep)<br/>g: InviteLinkHolder
    InvitationDeclinedState --> InvitationDeclinedState : IssueLink / ε<br/>u: (keep)<br/>g: IssueLink
    InvitationDeclinedState --> InvitationDeclinedState : RevokeLink / ε<br/>u: (keep)<br/>g: RevokeLink
    InvitationDeclinedState --> InvitationDeclinedState : RevokeInvitation / ε<br/>u: (keep)<br/>g: RevokeInvitation
    InvitationDeclinedState --> InvitationDeclinedState : ExtendDeadline / ε<br/>u: (keep)<br/>g: ExtendDeadline
    InvitationDeclinedState --> InvitationDeclinedState : DeclineInvitation / ε<br/>u: (keep)<br/>g: DeclineInvitation
    InvitationDeclinedState --> InvitationDeclinedState : ExpireInvitation / ε<br/>u: (keep)<br/>g: ExpireInvitation
    InvitationDeclinedState --> InvitationDeclinedState : ExpireInvitationOnClose / ε<br/>u: (keep)<br/>g: ExpireInvitationOnClose
    InvitationRevokedState --> InvitationRevokedState : InviteSubject / ε<br/>u: (keep)<br/>g: InviteSubject
    InvitationRevokedState --> InvitationRevokedState : InviteLinkHolder / ε<br/>u: (keep)<br/>g: InviteLinkHolder
    InvitationRevokedState --> InvitationRevokedState : IssueLink / ε<br/>u: (keep)<br/>g: IssueLink
    InvitationRevokedState --> InvitationRevokedState : RevokeLink / ε<br/>u: (keep)<br/>g: RevokeLink
    InvitationRevokedState --> InvitationRevokedState : RevokeInvitation / ε<br/>u: (keep)<br/>g: RevokeInvitation
    InvitationRevokedState --> InvitationRevokedState : ExtendDeadline / ε<br/>u: (keep)<br/>g: ExtendDeadline
    InvitationRevokedState --> InvitationRevokedState : DeclineInvitation / ε<br/>u: (keep)<br/>g: DeclineInvitation
    InvitationRevokedState --> InvitationRevokedState : ExpireInvitation / ε<br/>u: (keep)<br/>g: ExpireInvitation
    InvitationRevokedState --> InvitationRevokedState : ExpireInvitationOnClose / ε<br/>u: (keep)<br/>g: ExpireInvitationOnClose
    InvitationExpiredState --> InvitationExpiredState : InviteSubject / ε<br/>u: (keep)<br/>g: InviteSubject
    InvitationExpiredState --> InvitationExpiredState : InviteLinkHolder / ε<br/>u: (keep)<br/>g: InviteLinkHolder
    InvitationExpiredState --> InvitationExpiredState : IssueLink / ε<br/>u: (keep)<br/>g: IssueLink
    InvitationExpiredState --> InvitationExpiredState : RevokeLink / ε<br/>u: (keep)<br/>g: RevokeLink
    InvitationExpiredState --> InvitationExpiredState : RevokeInvitation / ε<br/>u: (keep)<br/>g: RevokeInvitation
    InvitationExpiredState --> InvitationExpiredState : ExtendDeadline / ε<br/>u: (keep)<br/>g: ExtendDeadline
    InvitationExpiredState --> InvitationExpiredState : DeclineInvitation / ε<br/>u: (keep)<br/>g: DeclineInvitation
    InvitationExpiredState --> InvitationExpiredState : ExpireInvitation / ε<br/>u: (keep)<br/>g: ExpireInvitation
    InvitationExpiredState --> InvitationExpiredState : ExpireInvitationOnClose / ε<br/>u: (keep)<br/>g: ExpireInvitationOnClose
```

## Response

```mermaid
stateDiagram-v2
    [*] --> ResponseMissing
    ResponseMissing --> ResponseInProgress : OpenResponse / ResponseOpened<br/>u: (keep)<br/>g: (OpenResponse &amp;&amp; OpenResponse.revisionNumber ＞ 0)
    ResponseMissing --> ResponseMissing : OpenResponse / ε<br/>u: (keep)<br/>g: (OpenResponse &amp;&amp; OpenResponse.revisionNumber == 0)
    ResponseMissing --> ResponseSubmittedState : SubmitVisitorResponse / VisitorResponseSubmitted<br/>u: (keep)<br/>g: (SubmitVisitorResponse &amp;&amp; SubmitVisitorResponse.revisionNumber ＞ 0)
    ResponseMissing --> ResponseMissing : SubmitVisitorResponse / ε<br/>u: (keep)<br/>g: (SubmitVisitorResponse &amp;&amp; SubmitVisitorResponse.revisionNumber == 0)
    ResponseMissing --> ResponseMissing : SaveAnswers / ε<br/>u: (keep)<br/>g: SaveAnswers
    ResponseMissing --> ResponseMissing : SubmitResponse / ε<br/>u: (keep)<br/>g: SubmitResponse
    ResponseMissing --> ResponseMissing : ExpireResponse / ε<br/>u: (keep)<br/>g: ExpireResponse
    ResponseMissing --> ResponseMissing : WithdrawResponse / ε<br/>u: (keep)<br/>g: WithdrawResponse
    ResponseInProgress --> ResponseInProgress : OpenResponse / ε<br/>u: (keep)<br/>g: OpenResponse
    ResponseInProgress --> ResponseInProgress : SubmitVisitorResponse / ε<br/>u: (keep)<br/>g: SubmitVisitorResponse
    ResponseInProgress --> ResponseInProgress : SaveAnswers / AnswersSaved<br/>u: saveCount := (saveCount + 1), (keep)<br/>g: (SaveAnswers &amp;&amp; SaveAnswers.expectedSaveCount == saveCount)
    ResponseInProgress --> ResponseInProgress : SaveAnswers / ε<br/>u: (keep)<br/>g: (SaveAnswers &amp;&amp; !(SaveAnswers.expectedSaveCount == saveCount))
    ResponseInProgress --> ResponseSubmittedState : SubmitResponse / ResponseSubmitted<br/>u: (keep)<br/>g: (SubmitResponse &amp;&amp; SubmitResponse.expectedSaveCount == saveCount)
    ResponseInProgress --> ResponseInProgress : SubmitResponse / ε<br/>u: (keep)<br/>g: (SubmitResponse &amp;&amp; !(SubmitResponse.expectedSaveCount == saveCount))
    ResponseInProgress --> ResponseExpiredState : ExpireResponse / ResponseExpired<br/>u: (keep)<br/>g: ExpireResponse
    ResponseInProgress --> ResponseWithdrawnState : WithdrawResponse / ResponseWithdrawn<br/>u: (keep)<br/>g: WithdrawResponse
    ResponseSubmittedState --> ResponseSubmittedState : SubmitVisitorResponse / ε<br/>u: (keep)<br/>g: SubmitVisitorResponse
    ResponseSubmittedState --> ResponseSubmittedState : OpenResponse / ε<br/>u: (keep)<br/>g: OpenResponse
    ResponseSubmittedState --> ResponseSubmittedState : SaveAnswers / ε<br/>u: (keep)<br/>g: SaveAnswers
    ResponseSubmittedState --> ResponseSubmittedState : SubmitResponse / ε<br/>u: (keep)<br/>g: (SubmitResponse &amp;&amp; SubmitResponse.expectedSaveCount == saveCount)
    ResponseSubmittedState --> ResponseSubmittedState : SubmitResponse / ε<br/>u: (keep)<br/>g: (SubmitResponse &amp;&amp; !(SubmitResponse.expectedSaveCount == saveCount))
    ResponseSubmittedState --> ResponseSubmittedState : ExpireResponse / ε<br/>u: (keep)<br/>g: ExpireResponse
    ResponseSubmittedState --> ResponseWithdrawnState : WithdrawResponse / ResponseWithdrawn<br/>u: (keep)<br/>g: WithdrawResponse
    ResponseExpiredState --> ResponseExpiredState : SubmitVisitorResponse / ε<br/>u: (keep)<br/>g: SubmitVisitorResponse
    ResponseExpiredState --> ResponseExpiredState : OpenResponse / ε<br/>u: (keep)<br/>g: OpenResponse
    ResponseExpiredState --> ResponseExpiredState : SaveAnswers / ε<br/>u: (keep)<br/>g: SaveAnswers
    ResponseExpiredState --> ResponseExpiredState : SubmitResponse / ε<br/>u: (keep)<br/>g: SubmitResponse
    ResponseExpiredState --> ResponseExpiredState : ExpireResponse / ε<br/>u: (keep)<br/>g: ExpireResponse
    ResponseExpiredState --> ResponseExpiredState : WithdrawResponse / ε<br/>u: (keep)<br/>g: WithdrawResponse
    ResponseWithdrawnState --> ResponseWithdrawnState : SubmitVisitorResponse / ε<br/>u: (keep)<br/>g: SubmitVisitorResponse
    ResponseWithdrawnState --> ResponseWithdrawnState : OpenResponse / ε<br/>u: (keep)<br/>g: OpenResponse
    ResponseWithdrawnState --> ResponseWithdrawnState : SaveAnswers / ε<br/>u: (keep)<br/>g: SaveAnswers
    ResponseWithdrawnState --> ResponseWithdrawnState : SubmitResponse / ε<br/>u: (keep)<br/>g: SubmitResponse
    ResponseWithdrawnState --> ResponseWithdrawnState : ExpireResponse / ε<br/>u: (keep)<br/>g: ExpireResponse
    ResponseWithdrawnState --> ResponseWithdrawnState : WithdrawResponse / ε<br/>u: (keep)<br/>g: WithdrawResponse
```
