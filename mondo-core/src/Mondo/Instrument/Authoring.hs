module Mondo.Instrument.Authoring
  ( AuthoringRequest (..),
    AuthoringError (..),
    AcceptedResource (..),
    runAuthoring,
    loadOwnedAuthority,
    loadAcceptedPublicAccess,
  )
where

import Data.Foldable (toList)
import Data.Int (Int64)
import Data.List.NonEmpty qualified as NonEmpty
import Data.Time (getCurrentTime)
import Hasql.Transaction qualified as Tx
import Keiro.Codec (Codec (..))
import Keiro.Stream (streamName)
import Keiro.Stream qualified as Stream
import Kiroku.Store.Read (readStreamForward)
import Kiroku.Store.Transaction (runTransaction)
import Kiroku.Store.Types (RecordedEvent (..), StreamVersion (..))
import Mondo.App.Config (AppConfig (..))
import Mondo.App.Settings (Settings (..))
import Mondo.Authorization (Decision (..), Permission (..), authorize)
import Mondo.Generated.Nominals (CommandId)
import Mondo.Instrument.Command (CommandDecision (..), mintCommandId, runInstrumentCommand)
import Mondo.Instrument.Definition
import Mondo.Instrument.Event
import Mondo.Instrument.Identity
import Mondo.Instrument.Persistence
import Mondo.Instrument.PublicAccess (PublicAccess, ValidPublicAccess, validPublicAccess)
import Mondo.Instrument.Schedule (InstrumentDeadline (..))
import Mondo.Integration.Producer (enqueueInstrumentFact, prepareInstrumentFact)
import Mondo.Postgres.Runner (runStore)
import Mondo.Subject (Caller (..), SubjectKind (..))
import Numeric.Natural (Natural)

data AuthoringRequest
  = SaveDraft !Definition
  | PublishDraft !Natural !Natural
  | ConfigureInstrument !Bool !Natural !(Maybe Natural)
  | SetIdentityPolicy !IdentityPolicy
  | BeginInstrument !InstrumentDeadline
  | ChangeDefaultDeadline !InstrumentDeadline
  | EndInstrument
  | ConfigurePublicAccess !ValidPublicAccess
  deriving stock (Eq, Show)

data AcceptedResource
  = AcceptedDraft !Natural
  | AcceptedRevision !Natural
  | AcceptedInstrument
  | AcceptedPublicAccess
  deriving stock (Eq, Show)

data AuthoringError
  = AuthoringNotFound
  | HumanPublisherRequired
  | RejectedByInstrument !InstrumentRejection
  | InvalidDefinition ![DefinitionProblem]
  | InvalidDeadline
  | InvalidAuthoringValue
  | MatchingKeyClaimed
  | AuthoringUnavailable
  deriving stock (Eq, Show)

loadOwnedAuthority :: AppConfig -> Caller -> Permission -> InstrumentId -> IO (Either AuthoringError InstrumentAuthority)
loadOwnedAuthority config caller permission instrument = do
  result <- runStore config.store (runTransaction (loadAuthority instrument))
  pure $ case result of
    Right (Just authority)
      | authorize caller Draft authority.owner == Deny -> Left AuthoringNotFound
      | permission == Publish && caller.kind == Agent -> Left HumanPublisherRequired
      | authorize caller permission authority.owner == Permit -> Right authority
    Right _ -> Left AuthoringNotFound
    Left _ -> Left AuthoringUnavailable

runAuthoring ::
  AppConfig ->
  Caller ->
  InstrumentId ->
  AuthoringRequest ->
  (CommandId -> AcceptedResource -> Tx.Transaction (Either AuthoringError ())) ->
  IO (Either AuthoringError AcceptedResource)
runAuthoring config caller instrument request claim = do
  owned <- loadOwnedAuthority config caller permission instrument
  case owned of
    Left failure -> pure (Left failure)
    Right authority -> do
      now <- getCurrentTime
      identifier <- mintCommandId
      case identifier of
        Left _ -> pure (Left AuthoringUnavailable)
        Right cmdId -> do
          prepared <- prepare authority cmdId now
          case prepared of
            Left failure -> pure (Left failure)
            Right (command, resource, guard) -> do
              fact <- prepareInstrumentFact command
              case fact of
                Left _ -> pure (Left AuthoringUnavailable)
                Right pending -> do
                  outcome <- runInstrumentCommand config command $ do
                    checked <- guard
                    case checked of
                      Left failure -> pure (Left failure)
                      Right () -> do
                        claimed <- claim cmdId resource
                        case claimed of
                          Left failure -> pure (Left failure)
                          Right () -> do
                            enqueued <- maybe (pure True) enqueueInstrumentFact pending
                            pure (if enqueued then Right () else Left AuthoringUnavailable)
                  pure $ case outcome of
                    CommandAccepted -> Right resource
                    CommandUnchanged -> Right resource
                    CommandGuardRefused failure -> Left failure
                    CommandRefused rejection -> Left (RejectedByInstrument rejection)
                    CommandUnavailable -> Left AuthoringUnavailable
  where
    permission = case request of
      SaveDraft _ -> Draft
      PublishDraft {} -> Publish
      ConfigurePublicAccess _ -> Publish
      _ -> Ask

    prepare authority cmdId now = case request of
      SaveDraft definition ->
        let sequenceNumber = authority.currentDraft + 1
            hardErrors =
              filter (\problem -> problem.code == "too_many_questions" || problem.code == "too_many_options") $
                either NonEmpty.toList (const []) (validateDefinition config.settings.limits authority.identityPolicy definition)
         in pure $
              if not (null hardErrors)
                then Left (InvalidDefinition hardErrors)
                else
                  if fitsBigint sequenceNumber
                    then Right (ReplaceDraft (ReplaceDraftData instrument caller.subject caller.kind sequenceNumber definition cmdId now), AcceptedDraft sequenceNumber, pure (Right ()))
                    else Left InvalidAuthoringValue
      PublishDraft sequenceNumber current -> preparePublish authority cmdId now sequenceNumber current
      ConfigureInstrument voluntary groupSize retention ->
        pure $
          if not (fitsBigint groupSize && all (\days -> days > 0 && fitsBigint days) retention)
            then Left InvalidAuthoringValue
            else admit (ChangeSettings (ChangeSettingsData instrument voluntary groupSize (maybe 0 id retention) cmdId now))
      SetIdentityPolicy policy -> pure (admit (ChangeIdentityPolicy (ChangeIdentityPolicyData instrument policy cmdId now)))
      BeginInstrument deadline ->
        pure $ withDeadline now deadline (OpenInstrument (OpenInstrumentData instrument caller.subject deadline cmdId now))
      ChangeDefaultDeadline deadline ->
        pure $ withDeadline now deadline (SetDeadline (SetDeadlineData instrument deadline cmdId now))
      EndInstrument -> pure (admit (CloseInstrument (CloseInstrumentData instrument caller.subject cmdId now)))
      ConfigurePublicAccess valid ->
        pure (Right (SetPublicAccess (SetPublicAccessData instrument caller.subject caller.kind (validPublicAccess valid) cmdId now), AcceptedPublicAccess, pure (Right ())))

    preparePublish authority cmdId now sequenceNumber current
      | authority.state == "closed" = pure (Left (RejectedByInstrument InstrumentAlreadyClosed))
      | authority.currentRevision /= current = pure (Left (RejectedByInstrument RevisionConflict))
      | authority.currentDraft == 0 = pure (Left (RejectedByInstrument DraftRequired))
      | authority.currentDraft /= sequenceNumber = pure (Left (RejectedByInstrument DraftChanged))
      | not (fitsBigint (current + 1)) = pure (Left InvalidAuthoringValue)
      | otherwise = do
          saved <- runStore config.store (runTransaction (loadDraft instrument sequenceNumber))
          pure $ case saved of
            Right (Just draft) -> do
              _ <- validatePublication authority draft.definition
              Right
                ( PublishRevision (PublishRevisionData instrument caller.subject caller.kind (current + 1) sequenceNumber draft.definition cmdId now),
                  AcceptedRevision (current + 1),
                  checkPublication sequenceNumber current draft.definition
                )
            _ -> Left AuthoringUnavailable

    checkPublication sequenceNumber current expected = do
      authority <- loadAuthority instrument
      draft <- loadDraft instrument sequenceNumber
      case (authority, draft) of
        (Just live, Just saved)
          | live.currentRevision /= current -> pure (Left (RejectedByInstrument RevisionConflict))
          | live.currentDraft /= sequenceNumber || saved.definition /= expected -> pure (Left (RejectedByInstrument DraftChanged))
          | otherwise -> case validatePublication live expected of
              Left failure -> pure (Left failure)
              Right valid -> do
                changed <- changedQuestionDomains instrument valid
                pure (if null changed then Right () else Left (InvalidDefinition changed))
        _ -> pure (Left AuthoringUnavailable)

    validatePublication authority =
      either (Left . InvalidDefinition . NonEmpty.toList) Right . validateDefinition config.settings.limits authority.identityPolicy

    admit command = Right (command, AcceptedInstrument, pure (Right ()))
    withDeadline now deadline command
      | all (> now) deadline.deadlineTime = admit command
      | otherwise = Left InvalidDeadline

-- | The settings a given accepted command stored. A retried request returns
-- what it set even after a later change replaced it.
loadAcceptedPublicAccess :: AppConfig -> InstrumentId -> CommandId -> IO (Either AuthoringError PublicAccess)
loadAcceptedPublicAccess config instrument command = do
  outcome <- runStore config.store (page (StreamVersion 0))
  pure (either (const (Left AuthoringUnavailable)) id outcome)
  where
    stream = streamName (Stream.entityStream instrumentCategory (instrumentIdText instrument))
    page cursor = do
      batch <- toList <$> readStreamForward stream cursor 128
      case [event.access | Right (PublicAccessSet event) <- map decodeRecorded batch, event.commandId == command] of
        found : _ -> pure (Right found)
        []
          | null batch -> pure (Left AuthoringUnavailable)
          | otherwise -> page (last batch).streamVersion
    decodeRecorded recorded = instrumentEventCodec.decode recorded.eventType recorded.payload

fitsBigint :: Natural -> Bool
fitsBigint value = value <= fromIntegral (maxBound :: Int64)
