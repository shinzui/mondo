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
    InstrumentOpen --> InstrumentClosedState : CloseInstrument / InstrumentClosed<br/>u: (keep)<br/>g: CloseInstrument
    InstrumentClosedState --> InstrumentClosedState : CreateInstrument / ε<br/>u: (keep)<br/>g: CreateInstrument
    InstrumentClosedState --> InstrumentClosedState : ReplaceDraft / ε<br/>u: (keep)<br/>g: ReplaceDraft
    InstrumentClosedState --> InstrumentClosedState : PublishRevision / ε<br/>u: (keep)<br/>g: PublishRevision
    InstrumentClosedState --> InstrumentClosedState : ChangeSettings / ε<br/>u: (keep)<br/>g: ChangeSettings
    InstrumentClosedState --> InstrumentClosedState : ChangeIdentityPolicy / ε<br/>u: (keep)<br/>g: ChangeIdentityPolicy
    InstrumentClosedState --> InstrumentClosedState : OpenInstrument / ε<br/>u: (keep)<br/>g: OpenInstrument
    InstrumentClosedState --> InstrumentClosedState : SetDeadline / ε<br/>u: (keep)<br/>g: SetDeadline
    InstrumentClosedState --> InstrumentClosedState : CloseInstrument / ε<br/>u: (keep)<br/>g: CloseInstrument
```
