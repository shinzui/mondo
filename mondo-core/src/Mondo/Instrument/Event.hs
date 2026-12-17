module Mondo.Instrument.Event
  ( instrumentEventCodec,
    instrumentEventStream,
    instrumentCategory,
    instrumentDomainCommandHandler,
    validateStoredInstrumentEvent,
    instrumentCommandIdentity,
    instrumentEventIdentity,
    InstrumentEventStream,
    InstrumentEventStreamDef,
    InstrumentEvent (..),
    InstrumentCommand (..),
    CreateInstrumentData (..),
    InstrumentCreatedData (..),
    ReplaceDraftData (..),
    PublishRevisionData (..),
    ChangeSettingsData (..),
    ChangeIdentityPolicyData (..),
    OpenInstrumentData (..),
    SetDeadlineData (..),
    CloseInstrumentData (..),
    SetPublicAccessData (..),
    PublicAccessSetData (..),
  )
where

import Data.Text (Text)
import Keiki.Core (HsPred)
import Keiro.Codec (Codec (..))
import Keiro.Command (DomainCommandHandler (..))
import Keiro.EventStream (EventStream (..))
import Keiro.EventStream.Validate (mkEventStreamOrThrow)
import Mondo.Generated.Nominals
  ( CommandId,
    InstrumentId,
    InstrumentNoOp,
    InstrumentRejection,
    commandIdText,
    instrumentIdText,
    parseCommandId,
    parseInstrumentId,
  )
import Mondo.Instrument.Generated.Codec qualified as GeneratedCodec
import Mondo.Instrument.Generated.Domain
import Mondo.Instrument.Generated.EventStream (InstrumentEventStream, InstrumentEventStreamDef, instrumentCategory)
import Mondo.Instrument.Generated.EventStream qualified as Generated

-- The DSL's generated history decoder keeps a legacy admission path. This
-- service has no legacy IDs, so its persisted input uses the same UUIDv7
-- constraints as the HTTP and command boundaries.
instrumentEventCodec :: Codec InstrumentEvent
instrumentEventCodec =
  GeneratedCodec.instrumentCodec
    { decode = \kind value -> GeneratedCodec.parseInstrumentEvent kind value >>= validateStoredInstrumentEvent
    }

validateStoredInstrumentEvent :: InstrumentEvent -> Either Text InstrumentEvent
validateStoredInstrumentEvent event = do
  let (instrument, command) = instrumentEventIdentity event
  _ <- parseInstrumentId (instrumentIdText instrument)
  _ <- parseCommandId (commandIdText command)
  pure event

instrumentEventIdentity :: InstrumentEvent -> (InstrumentId, CommandId)
instrumentEventIdentity = \case
  InstrumentCreated event -> (event.instrumentId, event.commandId)
  DraftReplaced event -> (event.instrumentId, event.commandId)
  RevisionPublished event -> (event.instrumentId, event.commandId)
  InstrumentSettingsChanged event -> (event.instrumentId, event.commandId)
  InstrumentIdentityPolicyChanged event -> (event.instrumentId, event.commandId)
  InstrumentOpened event -> (event.instrumentId, event.commandId)
  InstrumentDeadlineSet event -> (event.instrumentId, event.commandId)
  InstrumentClosed event -> (event.instrumentId, event.commandId)
  PublicAccessSet event -> (event.instrumentId, event.commandId)

instrumentCommandIdentity :: InstrumentCommand -> (InstrumentId, CommandId)
instrumentCommandIdentity = \case
  CreateInstrument command -> (command.instrumentId, command.commandId)
  ReplaceDraft command -> (command.instrumentId, command.commandId)
  PublishRevision command -> (command.instrumentId, command.commandId)
  ChangeSettings command -> (command.instrumentId, command.commandId)
  ChangeIdentityPolicy command -> (command.instrumentId, command.commandId)
  OpenInstrument command -> (command.instrumentId, command.commandId)
  SetDeadline command -> (command.instrumentId, command.commandId)
  CloseInstrument command -> (command.instrumentId, command.commandId)
  SetPublicAccess command -> (command.instrumentId, command.commandId)

instrumentEventStream :: InstrumentEventStream
instrumentEventStream =
  mkEventStreamOrThrow "Instrument" Generated.instrumentEventStreamDef {eventCodec = instrumentEventCodec}

instrumentDomainCommandHandler ::
  DomainCommandHandler
    (HsPred InstrumentRegs InstrumentCommand)
    InstrumentRegs
    InstrumentVertex
    InstrumentCommand
    InstrumentEvent
    InstrumentRejection
    InstrumentNoOp
instrumentDomainCommandHandler =
  Generated.instrumentDomainCommandHandler {eventStream = instrumentEventStream}
