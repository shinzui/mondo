# Domain lifecycles

## Instrument

```mermaid
stateDiagram-v2
    [*] --> InstrumentMissing
    InstrumentMissing --> InstrumentDraft : CreateInstrument / InstrumentCreated<br/>u: (keep)<br/>g: (CreateInstrument &amp;&amp; CreateInstrument.identityPolicy.IdentityPolicy == &quot;attributed&quot;)
    InstrumentMissing --> InstrumentMissing : CreateInstrument / ε<br/>u: (keep)<br/>g: (CreateInstrument &amp;&amp; !(CreateInstrument.identityPolicy.IdentityPolicy == &quot;attributed&quot;))
    InstrumentDraft --> InstrumentDraft : CreateInstrument / ε<br/>u: (keep)<br/>g: CreateInstrument
```
