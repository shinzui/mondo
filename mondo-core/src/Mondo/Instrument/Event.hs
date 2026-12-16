module Mondo.Instrument.Event
  ( instrumentEventCodec,
    instrumentEventStream,
    instrumentCategory,
    instrumentDomainCommandHandler,
    validateStoredInstrumentEvent,
    InstrumentEventStream,
    InstrumentEventStreamDef,
    InstrumentEvent (..),
    InstrumentCreatedData (..),
    InstrumentCommand (..),
    CreateInstrumentData (..),
  )
where

import Data.Text (Text)
import Keiki.Core (HsPred)
import Keiro.Codec (Codec (..))
import Keiro.Command (DomainCommandHandler (..))
import Keiro.EventStream (EventStream (..))
import Keiro.EventStream.Validate (mkEventStreamOrThrow)
import Mondo.Generated.Nominals
  ( InstrumentNoOp,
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
validateStoredInstrumentEvent event@(InstrumentCreated created) = do
  _ <- parseInstrumentId (instrumentIdText created.instrumentId)
  _ <- parseCommandId (commandIdText created.commandId)
  pure event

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
