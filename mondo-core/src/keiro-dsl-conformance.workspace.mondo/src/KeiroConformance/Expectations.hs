-- Created once by keiro-dsl. This module is application-owned; review and edit it to accept conformance changes.
module KeiroConformance.Expectations (expectedServiceConformanceFacts) where

expectedServiceConformanceFacts :: [(String, String)]
expectedServiceConformanceFacts =
  [ ("mapped-surface/aggregate-command/Instrument/Definition/Instrument command PublishRevision .definition : Definition", mappedConsequences),
    ("mapped-surface/aggregate-command/Instrument/Definition/Instrument command ReplaceDraft .definition : Definition", mappedConsequences),
    ("mapped-surface/aggregate-command/Instrument/InstrumentDeadline/Instrument command OpenInstrument .deadline : InstrumentDeadline", mappedConsequences),
    ("mapped-surface/aggregate-command/Instrument/InstrumentDeadline/Instrument command SetDeadline .deadline : InstrumentDeadline", mappedConsequences),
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
    ("mapped-surface/projection-event-consumer/catalog-projection:instrument_writer:Instrument/InstrumentDeadline/Instrument event InstrumentOpened .deadline : InstrumentDeadline", mappedConsequences <> viewTarget)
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
