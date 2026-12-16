module Mondo.Instrument.Command
  ( CreateDecision (..),
    CommandDecision (..),
    mintCommandId,
    runInstrumentCommand,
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
import Mondo.Generated.Nominals (CommandId, InstrumentRejection, parseCommandId, parseInstrumentId)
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

data CommandDecision refusal
  = CommandAccepted
  | CommandUnchanged
  | CommandRefused !InstrumentRejection
  | CommandGuardRefused !refusal
  | CommandUnavailable
  deriving stock (Eq, Show)

mintCommandId :: IO (Either Text CommandId)
mintCommandId = parseCommandId . KindId.toText <$> KindId.genKindID @"command"

prepareCreate :: Caller -> InstrumentTitle -> IdentityPolicy -> UTCTime -> IO (Either Text CreateInstrumentData)
prepareCreate caller title policy now = do
  rawInstrument <- KindId.toText <$> KindId.genKindID @"instrument"
  identifier <- mintCommandId
  pure $ do
    instrument <- parseInstrumentId rawInstrument
    command <- identifier
    pure (CreateInstrumentData instrument (callerOwner caller) caller.subject caller.kind title policy command now)

instrumentAuthorityProjection :: ProjectionSet InstrumentEvent
instrumentAuthorityProjection = instrumentStateWriterProjectionSet

applyCreateInstrument :: AppConfig -> CreateInstrumentData -> Tx.Transaction (Either () ()) -> IO CreateDecision
applyCreateInstrument config prepared claim =
  runInstrumentCommand config (CreateInstrument prepared) claim >>= \case
    CommandAccepted -> pure Created
    CommandRefused refusal -> pure (CreationRefused refusal)
    CommandGuardRefused () -> pure ReceiptAlreadyClaimed
    _ -> pure CreateUnavailable

runInstrumentCommand :: AppConfig -> InstrumentCommand -> Tx.Transaction (Either refusal ()) -> IO (CommandDecision refusal)
runInstrumentCommand config command claim = do
  let options = Command.defaultRunCommandOptions {Command.tracer = Just config.tracer, Command.metrics = Just config.metrics}
      target = Stream.entityStream instrumentCategory (instrumentIdText (fst (instrumentCommandIdentity command)))
  result <-
    runStore config.store $
      runDomainCommandWithCatalogProjectionsGuarded
        options
        instrumentDomainCommandHandler
        target
        command
        config.catalog
        instrumentAuthorityProjection
        (const claim)
  pure $ case result of
    Right (Right (CatalogCommandOutcome (DomainProjectionCommandApplied outcome))) ->
      case outcome.decision of
        DomainAccepted _ -> CommandAccepted
        DomainRejected refusal -> CommandRefused refusal
        DomainNoOp _ -> CommandUnchanged
    Right (Right (PreconditionRefused refusal)) -> CommandGuardRefused refusal
    _ -> CommandUnavailable
