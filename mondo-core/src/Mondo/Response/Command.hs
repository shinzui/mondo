module Mondo.Response.Command
  ( module Mondo.Response.Generated.Domain,
    ResponseRejection (..),
    ResponseNoOp (..),
    ResponseDecision (..),
    mintResponseId,
    runResponseCommand,
    responseStreamFor,
    responseEventCodec,
  )
where

import Data.KindID.V7 qualified as KindId
import Data.Text (Text)
import Hasql.Transaction qualified as Tx
import Keiro.Codec (Codec)
import Keiro.Command (DomainCommandOutcome (..), DomainDecision (..))
import Keiro.Command qualified as Command
import Keiro.Projection (DomainProjectionCommandOutcome (..), GuardedCatalogOutcome (..), runDomainCommandWithCatalogProjectionsGuarded)
import Keiro.Stream qualified as Stream
import Mondo.App.Config (AppConfig (..))
import Mondo.Generated.Nominals (ResponseNoOp (..), ResponseRejection (..))
import Mondo.Generated.ProjectionCatalog (responseAuthorityWriterProjectionSet)
import Mondo.Postgres.Runner (runStore)
import Mondo.Response.Generated.Codec (responseCodec)
import Mondo.Response.Generated.Domain
import Mondo.Response.Generated.EventStream
import Mondo.Response.Identity

data ResponseDecision refusal
  = ResponseAccepted
  | ResponseSilent !ResponseNoOp
  | ResponseRefused !ResponseRejection
  | ResponseGuardRefused !refusal
  | ResponseUnavailable
  deriving stock (Eq, Show)

mintResponseId :: IO (Either Text ResponseId)
mintResponseId = parseResponseId . KindId.toText <$> KindId.genKindID @"response"

responseStreamFor :: ResponseId -> Stream.Stream ResponseEventStreamDef
responseStreamFor = Stream.entityStream responseCategory . responseIdText

responseEventCodec :: Codec ResponseEvent
responseEventCodec = responseCodec

runResponseCommand :: AppConfig -> ResponseCommand -> Tx.Transaction (Either refusal ()) -> IO (ResponseDecision refusal)
runResponseCommand config cmd guard = do
  let options = Command.defaultRunCommandOptions {Command.tracer = Just config.tracer, Command.metrics = Just config.metrics}
      response = case cmd of
        OpenResponse payload -> payload.responseId
        SaveAnswers payload -> payload.responseId
        SubmitResponse payload -> payload.responseId
        SubmitVisitorResponse payload -> payload.responseId
        ExpireResponse payload -> payload.responseId
        WithdrawResponse payload -> payload.responseId
  result <-
    runStore config.store $
      runDomainCommandWithCatalogProjectionsGuarded
        options
        responseDomainCommandHandler
        (responseStreamFor response)
        cmd
        config.catalog
        responseAuthorityWriterProjectionSet
        (const guard)
  pure $ case result of
    Right (Right (CatalogCommandOutcome (DomainProjectionCommandApplied outcome))) -> case outcome.decision of
      DomainAccepted _ -> ResponseAccepted
      DomainRejected refusal -> ResponseRefused refusal
      DomainNoOp silent -> ResponseSilent silent
    Right (Right (PreconditionRefused refusal)) -> ResponseGuardRefused refusal
    _ -> ResponseUnavailable
