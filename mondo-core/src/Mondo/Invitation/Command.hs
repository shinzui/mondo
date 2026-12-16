module Mondo.Invitation.Command
  ( module Mondo.Invitation.Generated.Domain,
    InvitationId,
    CommandId,
    InvitationNoOp (..),
    InvitationRejection (..),
    invitationIdText,
    parseInvitationId,
    invitationCategory,
    invitationEventCodec,
    mintInvitationId,
    invitationCommandIdentity,
    InvitationDecision (..),
    runInvitationCommand,
  )
where

import Data.Foldable (traverse_)
import Data.KindID.V7 qualified as KindId
import Data.Text (Text)
import Hasql.Transaction qualified as Tx
import Keiro.Codec (Codec)
import Keiro.Command (DomainCommandOutcome (..), DomainDecision (..))
import Keiro.Command qualified as Command
import Keiro.Projection
  ( DomainProjectionCommandOutcome (..),
    GuardedCatalogOutcome (..),
    runDomainCommandWithCatalogProjectionsGuarded,
  )
import Keiro.Stream qualified as Stream
import Kiroku.Store.Error (StoreError)
import Mondo.App.Config (AppConfig (..))
import Mondo.Generated.Nominals
import Mondo.Generated.ProjectionCatalog (invitationAuthorityWriterProjectionSet)
import Mondo.Integration.Producer (enqueueInvitationFact, prepareInvitationFact)
import Mondo.Invitation.Generated.Codec (invitationCodec)
import Mondo.Invitation.Generated.Domain
import Mondo.Invitation.Generated.EventStream (invitationCategory, invitationDomainCommandHandler)
import Mondo.Invitation.Timer (prepareDeadlineTimer, scheduleDeadline)
import Mondo.Invitation.Types (deadlineTime)
import Mondo.Postgres.Runner (runStore)

data InvitationDecision refusal
  = InvitationAccepted
  | InvitationNoChange !InvitationNoOp
  | InvitationRefused !InvitationRejection
  | InvitationGuardRefused !refusal
  | InvitationStoreFailed !StoreError
  | InvitationUnavailable
  deriving stock (Eq, Show)

mintInvitationId :: IO (Either Text InvitationId)
mintInvitationId = parseInvitationId . KindId.toText <$> KindId.genKindID @"invitation"

invitationEventCodec :: Codec InvitationEvent
invitationEventCodec = invitationCodec

invitationCommandIdentity :: InvitationCommand -> (InvitationId, CommandId)
invitationCommandIdentity = \case
  InviteSubject command -> (command.invitationId, command.commandId)
  InviteLinkHolder command -> (command.invitationId, command.commandId)
  IssueLink command -> (command.invitationId, command.commandId)
  RevokeLink command -> (command.invitationId, command.commandId)
  RevokeInvitation command -> (command.invitationId, command.commandId)
  ExtendDeadline command -> (command.invitationId, command.commandId)
  DeclineInvitation command -> (command.invitationId, command.commandId)
  ExpireInvitation command -> (command.invitationId, command.commandId)
  ExpireInvitationOnClose command -> (command.invitationId, command.commandId)

runInvitationCommand :: AppConfig -> InvitationCommand -> Tx.Transaction (Either refusal ()) -> IO (InvitationDecision refusal)
runInvitationCommand config command precondition =
  prepareInvitationFact command >>= \case
    Left _ -> pure InvitationUnavailable
    Right fact -> runWithFact fact
  where
    runWithFact fact = do
      timer <- traverse (prepareDeadlineTimer (fst (invitationCommandIdentity command))) $ case command of
        InviteSubject payload -> deadlineTime payload.deadline
        InviteLinkHolder payload -> deadlineTime payload.deadline
        ExtendDeadline payload -> deadlineTime payload.deadline
        _ -> Nothing
      let options = Command.defaultRunCommandOptions {Command.tracer = Just config.tracer, Command.metrics = Just config.metrics}
          target = Stream.entityStream invitationCategory (invitationIdText (fst (invitationCommandIdentity command)))
          appendGuard =
            precondition >>= \case
              Left refusal -> pure (Left refusal)
              Right () -> do
                traverse_ scheduleDeadline timer
                traverse_ enqueueInvitationFact fact
                pure (Right ())
      result <-
        runStore config.store $
          runDomainCommandWithCatalogProjectionsGuarded
            options
            invitationDomainCommandHandler
            target
            command
            config.catalog
            invitationAuthorityWriterProjectionSet
            (const appendGuard)
      pure $ case result of
        Right (Right (CatalogCommandOutcome (DomainProjectionCommandApplied outcome))) -> case outcome.decision of
          DomainAccepted _ -> InvitationAccepted
          DomainRejected refusal -> InvitationRefused refusal
          DomainNoOp outcomeCode -> InvitationNoChange outcomeCode
        Right (Right (PreconditionRefused refusal)) -> InvitationGuardRefused refusal
        Left problem -> InvitationStoreFailed problem
        _ -> InvitationUnavailable
