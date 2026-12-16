module Mondo.Instrument.Command
  ( CreateDecision (..),
    prepareCreate,
    applyCreateInstrument,
    instrumentAuthorityProjection,
  )
where

import Data.KindID.V7 qualified as KindId
import Data.Text (Text)
import Data.Time (UTCTime)
import Hasql.Transaction qualified as Tx
import Keiro.Command (DomainCommandOutcome (..), DomainDecision (..))
import Keiro.Command qualified as Command
import Keiro.Projection
  ( DomainProjectionCommandOutcome (..),
    GuardedCatalogOutcome (..),
    runDomainCommandWithCatalogProjectionsGuarded,
  )
import Keiro.Projection.Catalog (ProjectionSet)
import Keiro.Stream qualified as Stream
import Mondo.App.Config (AppConfig (..))
import Mondo.Generated.Nominals (InstrumentRejection, parseCommandId, parseInstrumentId)
import Mondo.Generated.ProjectionCatalog (instrumentStateWriterProjectionSet)
import Mondo.Instrument.Event
import Mondo.Instrument.Identity (IdentityPolicy, instrumentIdText)
import Mondo.Instrument.Title (InstrumentTitle)
import Mondo.Postgres.Runner (runStore)
import Mondo.Subject (Caller (..), callerOwner)

data CreateDecision
  = Created
  | CreationRefused !InstrumentRejection
  | ReceiptAlreadyClaimed
  | CreateUnavailable
  deriving stock (Eq, Show)

prepareCreate :: Caller -> InstrumentTitle -> IdentityPolicy -> UTCTime -> IO (Either Text CreateInstrumentData)
prepareCreate caller title policy now = do
  rawInstrument <- KindId.toText <$> KindId.genKindID @"instrument"
  rawCommand <- KindId.toText <$> KindId.genKindID @"command"
  pure $ do
    instrument <- parseInstrumentId rawInstrument
    command <- parseCommandId rawCommand
    pure (CreateInstrumentData instrument (callerOwner caller) caller.subject caller.kind title policy command now)

instrumentAuthorityProjection :: ProjectionSet InstrumentEvent
instrumentAuthorityProjection = instrumentStateWriterProjectionSet

applyCreateInstrument :: AppConfig -> CreateInstrumentData -> Tx.Transaction (Either () ()) -> IO CreateDecision
applyCreateInstrument config prepared claim = do
  let options = Command.defaultRunCommandOptions {Command.tracer = Just config.tracer, Command.metrics = Just config.metrics}
      target = Stream.entityStream instrumentCategory (instrumentIdText prepared.instrumentId)
  result <-
    runStore config.store $
      runDomainCommandWithCatalogProjectionsGuarded
        options
        instrumentDomainCommandHandler
        target
        (CreateInstrument prepared)
        config.catalog
        instrumentAuthorityProjection
        (const claim)
  pure $ case result of
    Right (Right (CatalogCommandOutcome (DomainProjectionCommandApplied outcome))) ->
      case outcome.decision of
        DomainAccepted _ -> Created
        DomainRejected refusal -> CreationRefused refusal
        DomainNoOp _ -> CreateUnavailable
    Right (Right (PreconditionRefused ())) -> ReceiptAlreadyClaimed
    _ -> CreateUnavailable
