module Mondo.Removal
  ( RemovalId,
    parseRemovalId,
    removalIdText,
    mintRemovalId,
    ErasureTarget (..),
    DiscardTarget (..),
    DiscardAuthority (..),
    RemovalRequest (..),
    RemovalCause (..),
    RemovalFailure (..),
    RemovalReport (..),
    beginRemoval,
    countDiscardable,
    finishRemoval,
    pendingRemovals,
    readRemoval,
    removalDrops,
    removalExemptions,
  )
where

import Control.Monad (forM_, void, when)
import Data.Int (Int64)
import Data.KindID.V7 qualified as KindId
import Data.List (nub, sortOn)
import Data.Maybe (isNothing)
import Data.Text (Text)
import Data.Time (UTCTime)
import Hasql.Decoders qualified as Decode
import Hasql.DynamicStatements.Snippet (Snippet)
import Hasql.DynamicStatements.Snippet qualified as Sql
import Hasql.Encoders qualified as Encode
import Hasql.Transaction qualified as Tx
import Keiro.Connection (qualifyTable)
import Keiro.Schema (keiroSchema)
import Keiro.Timer (TimerId (..), cancelTimerTx)
import Kiroku.Store (KirokuStore)
import Kiroku.Store.Error (StoreError (HistoryRetentionActive))
import Kiroku.Store.Lifecycle (hardDeleteStream)
import Kiroku.Store.Transaction (runTransaction)
import Kiroku.Store.Types (StreamName (..))
import Mondo.App.Config (AppConfig (..))
import Mondo.App.Settings (Settings (..))
import Mondo.Authorization (Decision (Permit), authorizeOperator)
import Mondo.Generated.Nominals (InstrumentId, InvitationId, RemovalId, ResponseId, instrumentIdText, invitationIdText, parseInvitationId, parseRemovalId, removalIdText, responseIdText)
import Mondo.Postgres.Runner (runStore)
import Mondo.Removal.Fence (lockErasureSubject, lockRemovalTarget, lockRemovalTargets)
import Mondo.Removal.Timer (scheduleRemovalResume)
import Mondo.Subject (Caller (..), SubjectKind (Agent), SubjectRef, callerOwner, parseSubjectRef, subjectKindText, subjectRefText)
import Numeric.Natural (Natural)

-- | What the operator erases: everything of a subject, a link holder's
-- invitation, or one visitor response, for a person who asks for their
-- submission to be removed.
data ErasureTarget = EraseSubject !SubjectKind !SubjectRef | EraseLinkHolder !InvitationId | EraseVisitorResponse !ResponseId

data RemovalRequest
  = OperatorErasure !Caller !ErasureTarget
  | RespondentWithdrawal !InvitationId !ResponseId
  | PolicyRetention !InvitationId !ResponseId
  | -- A visitor response has no invitation. Its eligibility is the visitor
    -- flag on its live authority row, never the absence of a reservation.
    VisitorRetention !ResponseId
  | -- Visitor responses on one instrument that its owner, an agent acting
    -- for the owner, or the operator does not want kept, with the most one
    -- request may remove.
    VisitorDiscard !Caller !InstrumentId !DiscardTarget !Int

-- | One visitor response, or every visitor response submitted at or after
-- the start and before the end, with the count the caller expects.
data DiscardTarget = DiscardOne !ResponseId | DiscardWindow !UTCTime !UTCTime !Natural
  deriving stock (Eq, Show)

data DiscardAuthority = ByOwner | ByOwnerAgent | ByOperator
  deriving stock (Eq, Show)

data RemovalCause = Erasure | Withdrawal | Retention | Discard !DiscardAuthority
  deriving stock (Eq, Show)

data RemovalFailure
  = RemovalForbidden
  | RemovalUnavailable
  | RemovalReceiptConflict
  | -- | No visitor response with that identifier on the instrument.
    RemovalTargetMissing
  | -- | The response came from an invitation.
    RemovalNotDiscardable
  | -- | The window holds another number of responses than expected.
    RemovalCountChanged
  | -- | The window holds more responses than one request may remove.
    RemovalTooLarge
  | -- | The window's start is not before its end, or it ends in the future.
    RemovalInvalidWindow
  deriving stock (Eq, Show)

data RemovalReport = RemovalReport
  { removalId :: !RemovalId,
    cause :: !Text,
    authorizedBy :: !Text,
    instrument :: !(Maybe Text),
    startedAt :: !UTCTime,
    completedAt :: !(Maybe UTCTime),
    streamCount :: !Natural,
    waitingOnLease :: !Bool
  }
  deriving stock (Eq, Show)

data Target = Target {kind :: !Text, identifier :: !Text, invitation :: !(Maybe InvitationId)}

mintRemovalId :: IO (Either Text RemovalId)
mintRemovalId = parseRemovalId . KindId.toText <$> KindId.genKindID @"removal"

-- | Start a removal. The claim is called with the new removal, or with
-- 'Nothing' for a discard of an empty window, before anything is written;
-- when it refuses, nothing is.
beginRemoval :: RemovalId -> RemovalRequest -> (Maybe RemovalId -> Tx.Transaction Bool) -> Tx.Transaction (Either RemovalFailure (Maybe RemovalId))
beginRemoval job request claim = case request of
  OperatorErasure caller target
    | authorizeOperator caller /= Permit -> pure (Left RemovalForbidden)
    | otherwise -> erase target
  RespondentWithdrawal invitation response -> removeOne Withdrawal invitation response
  PolicyRetention invitation response -> removeOne Retention invitation response
  VisitorRetention response -> removeVisitor response
  VisitorDiscard caller instrument target limit -> discard caller instrument target limit
  where
    erase = \case
      EraseSubject kind subject -> do
        lockErasureSubject kind subject
        let filterSubject = "subject_kind=" <> Sql.param (subjectKindText kind) <> " AND subject_ref=" <> Sql.param (subjectRefText subject)
        existing <- selectRow ("SELECT removal_id FROM mondo.removal_subjects WHERE " <> filterSubject) removalColumn
        case existing of
          Just jobId -> confirmed jobId
          Nothing -> do
            invitations <- selectRows ("SELECT invitation_id FROM mondo.invitation_identity WHERE " <> filterSubject <> " ORDER BY invitation_id FOR UPDATE") invitationColumn
            startErasure invitations (Just (kind, subject))
      EraseLinkHolder invitation -> do
        known <-
          selectRow
            ("SELECT invitation_id FROM mondo.invitation_identity WHERE invitation_id=" <> Sql.param (invitationIdText invitation) <> " AND subject_ref IS NULL FOR UPDATE")
            invitationColumn
        case known of
          Just locked -> startErasure [locked] Nothing
          Nothing -> do
            existing <-
              selectRow
                ("SELECT removal_id FROM mondo.removal_streams WHERE target_kind='invitation' AND target_id=" <> Sql.param (invitationIdText invitation))
                removalColumn
            maybe (pure (Right Nothing)) confirmed existing
      -- The same lock order as a discard and visitor retention. Any other
      -- identifier, or a response already being removed, has no target
      -- data to erase.
      EraseVisitorResponse response -> do
        let reply = responseIdText response
        lockRemovalTarget reply
        live <-
          selectRow
            ( "SELECT live.response_id FROM mondo.response_state live WHERE live.response_id="
                <> Sql.param reply
                <> " AND live.visitor AND live.state='submitted'"
                <> " AND NOT EXISTS (SELECT 1 FROM mondo.removal_streams pending WHERE pending.target_kind='response' AND pending.target_id=live.response_id)"
                <> " FOR UPDATE OF live"
            )
            (column Decode.text)
        case live of
          Just _ -> create Erasure [Target "response" reply Nothing] [] Nothing Nothing
          Nothing -> pure (Right Nothing)

    startErasure [] Nothing = pure (Right Nothing)
    startErasure invitations subject = do
      targets <- fmap concat (traverse invitationTargets invitations)
      prior <- fmap concat (traverse dependenciesFor invitations)
      receipts <- maybe (pure False) hasSubjectReceipts subject
      if null targets && not receipts
        then pure (Right Nothing)
        else create Erasure targets prior subject Nothing

    confirmed jobId = do
      accepted <- claim (Just jobId)
      pure (if accepted then Right (Just jobId) else Left RemovalReceiptConflict)

    removeOne cause invitation response = do
      let invite = invitationIdText invitation
          reply = responseIdText response
      valid <-
        selectRow
          ( "SELECT identity.invitation_id FROM mondo.invitation_identity identity JOIN mondo.response_identity reservation USING (invitation_id)"
              <> " JOIN mondo.response_state live ON (live.response_id,live.instrument_id,live.revision)=(reservation.response_id,reservation.instrument_id,reservation.revision)"
              <> " WHERE identity.invitation_id="
              <> Sql.param invite
              <> " AND live.response_id="
              <> Sql.param reply
              <> (if cause == Retention then " AND live.retention_due_at<=clock_timestamp()" else mempty)
              <> " FOR UPDATE OF identity"
          )
          invitationColumn
      case valid of
        Just _ -> create cause [Target "response" reply (Just invitation)] [] Nothing Nothing
        Nothing -> pure (Right Nothing)

    -- Recheck under the row lock: still a visitor's, still submitted and due.
    -- The target's lock comes before its row's, as in a discard.
    removeVisitor response = do
      let reply = responseIdText response
      lockRemovalTarget reply
      valid <-
        selectRow
          ( "SELECT response_id FROM mondo.response_state WHERE response_id="
              <> Sql.param reply
              <> " AND visitor AND state='submitted' AND retention_due_at<=clock_timestamp() FOR UPDATE"
          )
          (column Decode.text)
      case valid of
        Just _ -> create Retention [Target "response" reply Nothing] [] Nothing Nothing
        Nothing -> pure (Right Nothing)

    -- The instrument's row first, so that no submission for it commits
    -- while the targets are chosen; then the targets' locks in identifier
    -- order; then their rows, rechecked. Visitor retention takes a target's
    -- lock before its row's, so the two cannot wait on each other.
    discard caller instrument target limit = do
      serving <- authorityServing
      owner <-
        selectRow
          ("SELECT owner_subject FROM mondo.instrument_state WHERE instrument_id=" <> Sql.param (instrumentIdText instrument) <> " FOR UPDATE")
          (column Decode.text)
      case (serving, owner >>= parseSubjectRef) of
        (False, _) -> pure (Left RemovalUnavailable)
        (_, Nothing) -> pure (Left RemovalForbidden)
        (_, Just ownerRef) -> case discardAuthority caller ownerRef of
          Nothing -> pure (Left RemovalForbidden)
          Just authority -> case target of
            DiscardOne response -> discardOne instrument authority response
            DiscardWindow from to expected -> discardWindow instrument authority from to expected limit

    discardOne instrument authority response = do
      let reply = responseIdText response
      lockRemovalTarget reply
      live <-
        selectRow
          ( "SELECT live.visitor, live.state='submitted' AND live.retention_due_at>clock_timestamp() FROM mondo.response_state live WHERE live.response_id="
              <> Sql.param reply
              <> " AND live.instrument_id="
              <> Sql.param (instrumentIdText instrument)
              <> " AND NOT EXISTS (SELECT 1 FROM mondo.removal_streams pending WHERE pending.target_kind='response' AND pending.target_id=live.response_id)"
              <> " FOR UPDATE OF live"
          )
          ((,) <$> column Decode.bool <*> column Decode.bool)
      case live of
        Just (True, True) -> create (Discard authority) [Target "response" reply Nothing] [] Nothing (Just instrument)
        Just (False, _) -> pure (Left RemovalNotDiscardable)
        _ -> pure (Left RemovalTargetMissing)

    discardWindow instrument authority from to expected limit = do
      valid <- validWindow from to
      if not valid
        then pure (Left RemovalInvalidWindow)
        else do
          let eligible = discardable instrument from to
          candidates <- selectRows (eligible <> " ORDER BY live.response_id LIMIT " <> Sql.param (fromIntegral limit + 1 :: Int64)) (column Decode.text)
          if length candidates > limit
            then pure (Left RemovalTooLarge)
            else do
              lockRemovalTargets candidates
              locked <- selectRows (eligible <> " AND live.response_id=ANY(" <> textArray candidates <> ") ORDER BY live.response_id FOR UPDATE OF live") (column Decode.text)
              if fromIntegral (length locked) /= expected
                then pure (Left RemovalCountChanged)
                else
                  if null locked
                    then do
                      accepted <- claim Nothing
                      pure (if accepted then Right Nothing else Left RemovalReceiptConflict)
                    else create (Discard authority) [Target "response" reply Nothing | reply <- locked] [] Nothing (Just instrument)

    create cause targets prior subject scope = do
      let jobName = removalIdText job
          (causeName, authority) = causeDetails cause
      lockRemovalTargets (map (.identifier) targets)
      accepted <- claim (Just job)
      if not accepted
        then pure (Left RemovalReceiptConflict)
        else do
          execute $
            "INSERT INTO mondo.removal_audit (removal_id,cause,authorized_by,instrument_id) VALUES ("
              <> Sql.param jobName
              <> ","
              <> Sql.param causeName
              <> ","
              <> Sql.param authority
              <> ","
              <> Sql.param (fmap instrumentIdText scope)
              <> ")"
          -- Every target of a kind shares the category's head, so the
          -- worklist is written in one statement whatever its size.
          heads <- traverse (\kind -> (,) kind <$> sourceHead kind) (nub (map (.kind) targets))
          let positionOf target = maybe 0 id (lookup target.kind heads)
              ordered = sortOn (.identifier) targets
          execute $
            "INSERT INTO mondo.removal_streams (removal_id,target_kind,target_id,invitation_id,through_position) SELECT "
              <> Sql.param jobName
              <> ",item.kind,item.identifier,item.invitation,item.position FROM unnest("
              <> textArray (map (.kind) ordered)
              <> ","
              <> textArray (map (.identifier) ordered)
              <> ","
              <> Sql.encoderAndParam (Encode.nonNullable (Encode.foldableArray (Encode.nullable Encode.text))) (map (fmap invitationIdText . (.invitation)) ordered)
              <> ","
              <> Sql.encoderAndParam (Encode.nonNullable (Encode.foldableArray (Encode.nonNullable Encode.int8))) (map positionOf ordered)
              <> ") AS item(kind,identifier,invitation,position)"
          forM_ prior $ \dependency ->
            execute $
              "INSERT INTO mondo.removal_dependencies VALUES (" <> Sql.param jobName <> "," <> Sql.param (removalIdText dependency) <> ") ON CONFLICT DO NOTHING"
          forM_ subject $ \(kind, reference) ->
            execute $
              "INSERT INTO mondo.removal_subjects VALUES (" <> Sql.param jobName <> "," <> Sql.param (subjectKindText kind) <> "," <> Sql.param (subjectRefText reference) <> ")"
          suppress job cause
          scheduleRemovalResume job
          pure (Right (Just job))

-- | Who may discard: the operator, the instrument's owner, or an agent
-- acting for the owner. The audit records which role, never who.
discardAuthority :: Caller -> SubjectRef -> Maybe DiscardAuthority
discardAuthority caller owner
  | authorizeOperator caller == Permit = Just ByOperator
  | callerOwner caller /= owner = Nothing
  | caller.kind == Agent = Just ByOwnerAgent
  | otherwise = Just ByOwner

-- | The instrument and response authority must be serving, not rebuilding,
-- when targets are chosen from them.
authorityServing :: Tx.Transaction Bool
authorityServing =
  scalar Decode.bool $
    "SELECT count(*)=2 AND coalesce(bool_and(locked.reads_allowed),false) FROM (SELECT reads_allowed FROM "
      <> Sql.sql (qualifyTable keiroSchema "keiro_projection_rebuild_groups")
      <> " WHERE group_id IN ('instrument_authority','response_authority') ORDER BY group_id FOR SHARE) AS locked"

validWindow :: UTCTime -> UTCTime -> Tx.Transaction Bool
validWindow from to =
  scalar Decode.bool ("SELECT " <> Sql.param from <> "::timestamptz<" <> Sql.param to <> "::timestamptz AND " <> Sql.param to <> "::timestamptz<=clock_timestamp()")

-- | The visitor responses a discard of the window would choose: submitted,
-- not yet due for retention and not already being removed.
discardable :: InstrumentId -> UTCTime -> UTCTime -> Snippet
discardable instrument from to =
  "SELECT live.response_id FROM mondo.response_state live WHERE live.instrument_id="
    <> Sql.param (instrumentIdText instrument)
    <> " AND live.visitor AND live.state='submitted' AND live.retention_due_at>clock_timestamp()"
    <> " AND live.submitted_at>="
    <> Sql.param from
    <> " AND live.submitted_at<"
    <> Sql.param to
    <> " AND NOT EXISTS (SELECT 1 FROM mondo.removal_streams pending WHERE pending.target_kind='response' AND pending.target_id=live.response_id)"

-- | How many responses a discard of the window would remove now, or
-- 'Nothing' for a window that does not start before it ends or that ends in
-- the future. Nothing is locked: a discard states this count, and is
-- refused if the window then holds another.
countDiscardable :: InstrumentId -> UTCTime -> UTCTime -> Tx.Transaction (Maybe Natural)
countDiscardable instrument from to = do
  valid <- validWindow from to
  if not valid
    then pure Nothing
    else Just . fromIntegral <$> scalar Decode.int8 ("SELECT count(*) FROM (" <> discardable instrument from to <> ") eligible")

textArray :: [Text] -> Snippet
textArray = Sql.encoderAndParam (Encode.nonNullable (Encode.foldableArray (Encode.nonNullable Encode.text)))

hasSubjectReceipts :: (SubjectKind, SubjectRef) -> Tx.Transaction Bool
hasSubjectReceipts (kind, reference) =
  scalar Decode.bool $
    "SELECT EXISTS (SELECT 1 FROM mondo.command_receipts WHERE actor_kind="
      <> Sql.param (subjectKindText kind)
      <> " AND actor_subject="
      <> Sql.param (subjectRefText reference)
      <> ")"

invitationTargets :: InvitationId -> Tx.Transaction [Target]
invitationTargets invitation = do
  let identity = invitationIdText invitation
  response <-
    selectRow
      ("SELECT response_id FROM mondo.response_identity WHERE invitation_id=" <> Sql.param identity <> " AND response_id IS NOT NULL")
      (column Decode.text)
  pure (Target "invitation" identity (Just invitation) : [Target "response" reply (Just invitation) | Just reply <- [response]])

dependenciesFor :: InvitationId -> Tx.Transaction [RemovalId]
dependenciesFor invitation =
  selectRows
    ("SELECT DISTINCT removal_id FROM mondo.removal_streams WHERE invitation_id=" <> Sql.param (invitationIdText invitation))
    removalColumn

-- | Which of a job's targets a drop covers: all of them when the job
-- starts, or one batch while the worker deletes their streams.
data Scope = Whole | Batch [Text]

suppress :: RemovalId -> RemovalCause -> Tx.Transaction ()
suppress job cause = do
  execute $
    "UPDATE mondo.response_identity SET response_id=NULL,instrument_id=NULL,revision=NULL WHERE response_id IN (" <> targetsOf "response" job Whole <> ")"
  blockFacts job cause
  forM_ removalDrops $ \(table, remove) ->
    when (table `elem` immediate && (cause /= Withdrawal || table /= "response_state")) (remove Whole job)
  where
    immediate = ["command_receipts", "invitation_identity", "invitation_links", "response_identity", "response_state", "timer_targets"]

-- Parent receipts survive as a scoped refusal until their retry window ends.
-- Deleting the parent would allow an interrupted batch to recreate an erased member.
dropReceipts :: Scope -> RemovalId -> Tx.Transaction ()
dropReceipts scope job = do
  -- A visitor's key is spent, not deleted: it keeps only its instrument
  -- scope, lookup digest and expiry, so a retry conflicts until the key
  -- expires and can never recover or recreate the removed response.
  execute $
    "UPDATE mondo.command_receipts SET suppressed=true,resource_id=NULL,command_id=NULL,committed_position=NULL,fingerprint=NULL,fingerprint_key_id=NULL"
      <> " WHERE actor_kind='visitor' AND resource_id IN ("
      <> targetsOf "response" job scope
      <> ")"
  execute $
    "UPDATE mondo.command_receipts SET suppressed=true WHERE command_id IN (SELECT parent_command_id FROM mondo.invitation_receipt_members"
      <> " WHERE invitation_id IN ("
      <> targetsOf "invitation" job scope
      <> "))"
  dropReceiptMembers scope job
  execute $
    "DELETE FROM mondo.command_receipts receipt WHERE resource_id IN ("
      <> targetsOf "response" job scope
      <> ")"
      <> " OR resource_id IN ("
      <> targetsOf "invitation" job scope
      <> ")"
      <> " OR (actor_kind='link' AND actor_subject IN ("
      <> targetsOf "invitation" job scope
      <> "))"
      <> " OR EXISTS (SELECT 1 FROM mondo.removal_subjects subject WHERE subject.removal_id="
      <> Sql.param (removalIdText job)
      <> " AND (subject.subject_kind,subject.subject_ref)=(receipt.actor_kind,receipt.actor_subject))"

dropReceiptMembers :: Scope -> RemovalId -> Tx.Transaction ()
dropReceiptMembers scope job =
  execute $
    "DELETE FROM mondo.invitation_receipt_members member WHERE member.parent_command_id IN ("
      <> " SELECT affected.parent_command_id FROM mondo.invitation_receipt_members affected WHERE affected.invitation_id IN ("
      <> targetsOf "invitation" job scope
      <> "))"

dropTimers :: Scope -> RemovalId -> Tx.Transaction ()
dropTimers scope job = do
  timers <-
    selectRows
      ( "DELETE FROM mondo.timer_targets WHERE invitation_id IN ("
          <> targetsOf "invitation" job scope
          <> ")"
          <> " OR response_id IN ("
          <> targetsOf "response" job scope
          <> ") RETURNING timer_id"
      )
      (TimerId <$> column Decode.uuid)
  forM_ timers (void . cancelTimerTx)

dropFacts :: Scope -> RemovalId -> Tx.Transaction ()
dropFacts scope job = execute ("DELETE FROM mondo.fact_deliveries delivery WHERE " <> affectedFacts job scope)

affectedFacts :: RemovalId -> Scope -> Snippet
affectedFacts job scope =
  "invitation_id IN ("
    <> targetsOf "invitation" job scope
    <> ")"
    <> " OR response_id IN ("
    <> targetsOf "response" job scope
    <> ")"
    <> " OR EXISTS (SELECT 1 FROM mondo.removal_subjects subject WHERE subject.removal_id="
    <> Sql.param (removalIdText job)
    <> " AND (subject.subject_kind,subject.subject_ref)=(delivery.recipient_kind,delivery.recipient_subject))"

blockFacts :: RemovalId -> RemovalCause -> Tx.Transaction ()
blockFacts job cause = do
  execute ("UPDATE mondo.fact_deliveries delivery SET blocked_for_removal=true WHERE " <> affectedFacts job Whole)
  when (cause == Erasure) $
    execute $
      "UPDATE mondo.removal_notices SET disposition='erasure_priority' WHERE disposition='pending' AND removal_id IN ("
        <> "SELECT removal_notice FROM mondo.fact_deliveries delivery WHERE "
        <> affectedFacts job Whole
        <> ")"

-- The order also serves as the FK-safe cleanup order. Keep every application
-- table on this list or give its exemption an explicit reason.
removalDrops :: [(Text, Scope -> RemovalId -> Tx.Transaction ())]
removalDrops =
  [ ("command_receipts", dropReceipts),
    ("invitation_receipt_members", dropReceiptMembers),
    ("fact_deliveries", dropFacts),
    ("timer_targets", dropTimers),
    rowDrop "response_answers" "response" "response_id",
    rowDrop "response_path_steps" "response" "response_id",
    rowDrop "responses" "response" "response_id",
    rowDrop "response_state" "response" "response_id",
    rowDrop "response_identity" "invitation" "invitation_id",
    rowDrop "invitation_links" "invitation" "invitation_id",
    rowDrop "invitations" "invitation" "invitation_id",
    rowDrop "invitation_identity" "invitation" "invitation_id"
  ]
  where
    rowDrop table kind key = (table, \scope job -> execute ("DELETE FROM " <> Sql.sql (qualifyTable "mondo" table) <> " WHERE " <> Sql.sql key <> " IN (" <> targetsOf kind job scope <> ")"))

removalExemptions :: [(Text, Text)]
removalExemptions =
  [ ("instruments", "Instrument records are retained when an owner is erased."),
    ("instrument_state", "Instrument authority is retained."),
    ("instrument_drafts", "Authored work is retained."),
    ("revisions", "Published definitions are retained."),
    ("question_domains", "Published question domains are retained."),
    ("removal_audit", "The audit keeps no target or subject keys."),
    ("removal_notices", "The delivery disposition retains only a removal identifier."),
    ("removal_streams", "Temporary identifiers disappear at verified completion."),
    ("removal_subjects", "The temporary erasure scope disappears at verified completion."),
    ("removal_dependencies", "Temporary prerequisites hold only removal identifiers."),
    ("public_intake_counts", "Intake counts name an instrument and an hour and no respondent; removing a response never lowers the day's admissions."),
    ("public_rate_usage", "Rate usage contains temporary network and client pseudonyms with no form, response or respondent identifier. Periodic cleanup removes old batches.")
  ]

finishRemoval :: AppConfig -> KirokuStore -> RemovalId -> IO (Either RemovalFailure Bool)
finishRemoval config destructive job = do
  targets <- runStore config.store (runTransaction prepare)
  case targets of
    Left _ -> pure (Left RemovalUnavailable)
    Right Nothing -> pure (Right False)
    Right (Just work) -> delete work
  where
    jobName = removalIdText job

    prepare = do
      open <-
        scalar Decode.bool $
          "SELECT EXISTS (SELECT 1 FROM mondo.removal_audit WHERE removal_id=" <> Sql.param jobName <> " AND completed_at IS NULL)"
      if not open
        then pure Nothing
        else do
          resolveNotice config job
          ready <- removalReady job
          if not ready
            then pure Nothing
            else do
              -- One batch at a time: drop the application rows of the next
              -- hundred targets and then delete their streams. Every target
              -- stays fenced until the whole job completes.
              batch <-
                selectRows
                  ( "SELECT target_kind,target_id,invitation_id FROM mondo.removal_streams WHERE removal_id="
                      <> Sql.param jobName
                      <> " AND NOT deleted ORDER BY target_kind DESC,target_id LIMIT "
                      <> Sql.param (fromIntegral batchSize :: Int64)
                  )
                  targetRow
              drops (Batch (map (.identifier) batch)) job
              pure (Just batch)

    delete [] = do
      outcome <- runStore config.store (runTransaction (completeRemoval job))
      pure (either (const (Left RemovalUnavailable)) Right outcome)
    delete (target : rest) = do
      outcome <- runStore destructive (hardDeleteStream (StreamName (target.kind <> "-" <> target.identifier)))
      case outcome of
        Left HistoryRetentionActive {} -> mark target False True (pure (Right False))
        Left _ -> pure (Left RemovalUnavailable)
        Right _ -> mark target True False (delete rest)

    mark target deleted lease next = do
      saved <-
        runStore config.store $
          runTransaction $
            execute $
              "UPDATE mondo.removal_streams SET deleted="
                <> Sql.param deleted
                <> ",waiting_on_lease="
                <> Sql.param lease
                <> " WHERE removal_id="
                <> Sql.param jobName
                <> " AND target_id="
                <> Sql.param target.identifier
                <> " AND NOT deleted"
      either (const (pure (Left RemovalUnavailable))) (const next) saved

removalReady :: RemovalId -> Tx.Transaction Bool
removalReady job =
  scalar Decode.bool $
    "SELECT NOT EXISTS (SELECT 1 FROM mondo.removal_dependencies prerequisite JOIN mondo.removal_audit audit"
      <> " ON audit.removal_id=prerequisite.requires_removal WHERE prerequisite.removal_id="
      <> Sql.param (removalIdText job)
      <> " AND audit.completed_at IS NULL)"
      <> " AND NOT EXISTS (SELECT 1 FROM mondo.removal_streams target WHERE target.removal_id="
      <> Sql.param (removalIdText job)
      <> " AND target.through_position>coalesce((SELECT min(checkpoint.checkpoint_position) FROM "
      <> Sql.sql (qualifyTable "kiroku" "subscription_checkpoints_v1")
      <> " checkpoint WHERE checkpoint.subscription_name=CASE target.target_kind WHEN 'invitation' THEN 'mondo-invitation-view' ELSE 'mondo-response-view' END),0))"
      <> " AND NOT EXISTS (SELECT 1 FROM mondo.removal_notices WHERE disposition='pending' AND removal_id="
      <> Sql.param (removalIdText job)
      <> ")"
      <> " AND NOT EXISTS (SELECT 1 FROM mondo.fact_deliveries delivery WHERE delivery.sending_until>statement_timestamp() AND ("
      <> affectedFacts job Whole
      <> "))"

resolveNotice :: AppConfig -> RemovalId -> Tx.Transaction ()
resolveNotice config job =
  execute $
    "UPDATE mondo.removal_notices SET disposition="
      <> Sql.param disposition
      <> " WHERE disposition='pending' AND removal_id="
      <> Sql.param (removalIdText job)
      <> if disabled then mempty else " AND deliver_until<=statement_timestamp()"
  where
    disabled = isNothing config.settings.webhookUrl
    disposition :: Text
    disposition = if disabled then "disabled" else "budget_exhausted"

-- | The most targets one step of a removal deletes.
batchSize :: Int
batchSize = 100

-- | Drop the application rows of the targets in scope, under their locks.
-- An empty batch drops only what the job names by subject.
drops :: Scope -> RemovalId -> Tx.Transaction ()
drops scope job = do
  case scope of
    Batch ids -> lockRemovalTargets ids
    Whole -> pure ()
  forM_ removalDrops (\(_, remove) -> remove scope job)

-- | Targets of the job that still have a row in an application table that
-- names them, at most one batch. A batch dropped every such row before its
-- streams were deleted, so this finds none unless something wrote one back.
leftoverTargets :: RemovalId -> Tx.Transaction [Text]
leftoverTargets job =
  selectRows
    ( "SELECT target.target_id FROM mondo.removal_streams target WHERE target.removal_id="
        <> Sql.param (removalIdText job)
        <> " AND CASE target.target_kind WHEN 'response' THEN "
        <> anyRow [("response_answers", "response_id"), ("response_path_steps", "response_id"), ("responses", "response_id"), ("response_state", "response_id"), ("timer_targets", "response_id"), ("fact_deliveries", "response_id"), ("command_receipts", "resource_id")]
        <> " ELSE "
        <> anyRow [("response_identity", "invitation_id"), ("invitation_links", "invitation_id"), ("invitations", "invitation_id"), ("invitation_identity", "invitation_id"), ("timer_targets", "invitation_id"), ("fact_deliveries", "invitation_id"), ("invitation_receipt_members", "invitation_id"), ("command_receipts", "resource_id")]
        <> " END ORDER BY target.target_id LIMIT "
        <> Sql.param (fromIntegral batchSize :: Int64)
    )
    (column Decode.text)
  where
    anyRow tables =
      "(" <> mconcat (zipWith (\separator (table, key) -> separator <> "EXISTS (SELECT 1 FROM " <> Sql.sql (qualifyTable "mondo" table) <> " WHERE " <> Sql.sql key <> "=target.target_id)") ("" : repeat " OR ") tables) <> ")"

completeRemoval :: RemovalId -> Tx.Transaction Bool
completeRemoval job = do
  active <-
    selectRow
      ("SELECT removal_id FROM mondo.removal_audit WHERE removal_id=" <> Sql.param jobName <> " AND completed_at IS NULL FOR UPDATE")
      removalColumn
  case active of
    Nothing -> pure False
    Just _ -> do
      count <-
        scalar Decode.int8 $
          "SELECT count(*) FROM mondo.removal_streams WHERE removal_id=" <> Sql.param jobName <> " AND NOT deleted"
      if count > 0
        then pure False
        else do
          absent <-
            scalar Decode.bool $
              "SELECT NOT EXISTS (SELECT 1 FROM mondo.removal_streams target JOIN "
                <> Sql.sql (qualifyTable "kiroku" "streams")
                <> " streams ON streams.stream_name=target.target_kind||'-'||target.target_id WHERE target.removal_id="
                <> Sql.param jobName
                <> ")"
          leftovers <- if absent then leftoverTargets job else pure []
          case (absent, leftovers) of
            (False, _) -> pure False
            (True, _ : _) -> do
              -- Send them through another batch before completing.
              execute ("UPDATE mondo.removal_streams SET deleted=false WHERE removal_id=" <> Sql.param jobName <> " AND target_id=ANY(" <> textArray leftovers <> ")")
              pure False
            (True, []) -> do
              drops (Batch []) job
              resumeTimers <-
                selectRows
                  ("DELETE FROM mondo.timer_targets WHERE removal_id=" <> Sql.param jobName <> " RETURNING timer_id")
                  (TimerId <$> column Decode.uuid)
              forM_ resumeTimers (void . cancelTimerTx)
              execute $
                "UPDATE mondo.removal_audit SET completed_at=statement_timestamp(),verified_count=(SELECT count(*) FROM mondo.removal_streams WHERE removal_id="
                  <> Sql.param jobName
                  <> ") WHERE removal_id="
                  <> Sql.param jobName
              forM_ ["removal_streams", "removal_subjects", "removal_dependencies"] $ \table ->
                execute ("DELETE FROM " <> Sql.sql (qualifyTable "mondo" table) <> " WHERE removal_id=" <> Sql.param jobName)
              pure True
  where
    jobName = removalIdText job

pendingRemovals :: Tx.Transaction [RemovalId]
pendingRemovals = selectRows "SELECT removal_id FROM mondo.removal_audit WHERE completed_at IS NULL ORDER BY started_at,removal_id LIMIT 100" removalColumn

readRemoval :: RemovalId -> Tx.Transaction (Maybe RemovalReport)
readRemoval job =
  selectRow
    ( "SELECT audit.removal_id,audit.cause,audit.authorized_by,audit.instrument_id,audit.started_at,audit.completed_at,"
        <> " coalesce(audit.verified_count,(SELECT count(*) FROM mondo.removal_streams work WHERE work.removal_id=audit.removal_id)),"
        <> " EXISTS (SELECT 1 FROM mondo.removal_streams work WHERE work.removal_id=audit.removal_id AND work.waiting_on_lease)"
        <> " FROM mondo.removal_audit audit WHERE audit.removal_id="
        <> Sql.param (removalIdText job)
    )
    ( RemovalReport
        <$> removalColumn
        <*> column Decode.text
        <*> column Decode.text
        <*> Decode.column (Decode.nullable Decode.text)
        <*> column Decode.timestamptz
        <*> Decode.column (Decode.nullable Decode.timestamptz)
        <*> (fromIntegral <$> column Decode.int8)
        <*> column Decode.bool
    )

sourceHead :: Text -> Tx.Transaction Int64
sourceHead kind =
  scalar Decode.int8 $
    "SELECT coalesce(max(stream_version),0) FROM "
      <> Sql.sql (qualifyTable "kiroku" "stream_events")
      <> " WHERE stream_id=0 AND category="
      <> Sql.param kind

targetsOf :: Text -> RemovalId -> Scope -> Snippet
targetsOf kind job scope =
  "SELECT target_id FROM mondo.removal_streams WHERE target_kind="
    <> Sql.param kind
    <> " AND removal_id="
    <> Sql.param (removalIdText job)
    <> case scope of
      Whole -> mempty
      Batch ids -> " AND target_id=ANY(" <> textArray ids <> ")"

causeDetails :: RemovalCause -> (Text, Text)
causeDetails Erasure = ("erasure", "operator")
causeDetails Withdrawal = ("withdrawal", "respondent")
causeDetails Retention = ("retention", "retention-policy")
causeDetails (Discard ByOwner) = ("discard", "owner")
causeDetails (Discard ByOwnerAgent) = ("discard", "owner-agent")
causeDetails (Discard ByOperator) = ("discard", "operator")

targetRow :: Decode.Row Target
targetRow = Target <$> column Decode.text <*> column Decode.text <*> Decode.column (Decode.nullable (Decode.refine parseInvitationId Decode.text))

invitationColumn :: Decode.Row InvitationId
invitationColumn = column (Decode.refine parseInvitationId Decode.text)

removalColumn :: Decode.Row RemovalId
removalColumn = column (Decode.refine parseRemovalId Decode.text)

column :: Decode.Value a -> Decode.Row a
column = Decode.column . Decode.nonNullable

scalar :: Decode.Value a -> Snippet -> Tx.Transaction a
scalar decoder statement = Tx.statement () (Sql.toStatement statement (Decode.singleRow (column decoder)))

selectRow :: Snippet -> Decode.Row a -> Tx.Transaction (Maybe a)
selectRow statement decoder = Tx.statement () (Sql.toStatement statement (Decode.rowMaybe decoder))

selectRows :: Snippet -> Decode.Row a -> Tx.Transaction [a]
selectRows statement decoder = Tx.statement () (Sql.toStatement statement (Decode.rowList decoder))

execute :: Snippet -> Tx.Transaction ()
execute statement = Tx.statement () (Sql.toStatement statement Decode.noResult)
