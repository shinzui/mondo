module Mondo.Removal
  ( RemovalId,
    parseRemovalId,
    removalIdText,
    mintRemovalId,
    ErasureTarget (..),
    RemovalRequest (..),
    RemovalCause (..),
    RemovalFailure (..),
    RemovalReport (..),
    beginRemoval,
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
import Data.List (sortOn)
import Data.Maybe (isNothing)
import Data.Text (Text)
import Data.Time (UTCTime)
import Hasql.Decoders qualified as Decode
import Hasql.DynamicStatements.Snippet (Snippet)
import Hasql.DynamicStatements.Snippet qualified as Sql
import Hasql.Transaction qualified as Tx
import Keiro.Connection (qualifyTable)
import Keiro.Timer (TimerId (..), cancelTimerTx)
import Kiroku.Store (KirokuStore)
import Kiroku.Store.Error (StoreError (HistoryRetentionActive))
import Kiroku.Store.Lifecycle (hardDeleteStream)
import Kiroku.Store.Transaction (runTransaction)
import Kiroku.Store.Types (StreamName (..))
import Mondo.App.Config (AppConfig (..))
import Mondo.App.Settings (Settings (..))
import Mondo.Authorization (Decision (Permit), authorizeOperator)
import Mondo.Generated.Nominals (InvitationId, RemovalId, ResponseId, invitationIdText, parseInvitationId, parseRemovalId, removalIdText, responseIdText)
import Mondo.Postgres.Runner (runStore)
import Mondo.Removal.Fence (lockErasureSubject, lockRemovalTarget)
import Mondo.Removal.Timer (scheduleRemovalResume)
import Mondo.Subject (Caller, SubjectKind, SubjectRef, subjectKindText, subjectRefText)
import Numeric.Natural (Natural)

data ErasureTarget = EraseSubject !SubjectKind !SubjectRef | EraseLinkHolder !InvitationId

data RemovalRequest
  = OperatorErasure !Caller !ErasureTarget
  | RespondentWithdrawal !InvitationId !ResponseId
  | PolicyRetention !InvitationId !ResponseId
  | -- A visitor response has no invitation. Its eligibility is the visitor
    -- flag on its live authority row, never the absence of a reservation.
    VisitorRetention !ResponseId

data RemovalCause = Erasure | Withdrawal | Retention
  deriving stock (Eq, Show)

data RemovalFailure = RemovalForbidden | RemovalUnavailable | RemovalReceiptConflict
  deriving stock (Eq, Show)

data RemovalReport = RemovalReport
  { removalId :: !RemovalId,
    cause :: !Text,
    startedAt :: !UTCTime,
    completedAt :: !(Maybe UTCTime),
    streamCount :: !Natural,
    waitingOnLease :: !Bool
  }
  deriving stock (Eq, Show)

data Target = Target {kind :: !Text, identifier :: !Text, invitation :: !(Maybe InvitationId)}

mintRemovalId :: IO (Either Text RemovalId)
mintRemovalId = parseRemovalId . KindId.toText <$> KindId.genKindID @"removal"

beginRemoval :: RemovalId -> RemovalRequest -> (RemovalId -> Tx.Transaction Bool) -> Tx.Transaction (Either RemovalFailure (Maybe RemovalId))
beginRemoval job request claim = case request of
  OperatorErasure caller target
    | authorizeOperator caller /= Permit -> pure (Left RemovalForbidden)
    | otherwise -> erase target
  RespondentWithdrawal invitation response -> removeOne Withdrawal invitation response
  PolicyRetention invitation response -> removeOne Retention invitation response
  VisitorRetention response -> removeVisitor response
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

    startErasure [] Nothing = pure (Right Nothing)
    startErasure invitations subject = do
      targets <- fmap concat (traverse invitationTargets invitations)
      prior <- fmap concat (traverse dependenciesFor invitations)
      receipts <- maybe (pure False) hasSubjectReceipts subject
      if null targets && not receipts
        then pure (Right Nothing)
        else create Erasure targets prior subject

    confirmed jobId = do
      accepted <- claim jobId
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
        Just _ -> create cause [Target "response" reply (Just invitation)] [] Nothing
        Nothing -> pure (Right Nothing)

    -- Recheck under the row lock: still a visitor's, still submitted and due.
    removeVisitor response = do
      let reply = responseIdText response
      valid <-
        selectRow
          ( "SELECT response_id FROM mondo.response_state WHERE response_id="
              <> Sql.param reply
              <> " AND visitor AND state='submitted' AND retention_due_at<=clock_timestamp() FOR UPDATE"
          )
          (column Decode.text)
      case valid of
        Just _ -> create Retention [Target "response" reply Nothing] [] Nothing
        Nothing -> pure (Right Nothing)

    create cause targets prior subject = do
      let jobName = removalIdText job
          (causeName, authority) = causeDetails cause
      forM_ (sortOn (.identifier) targets) (lockRemovalTarget . (.identifier))
      accepted <- claim job
      if not accepted
        then pure (Left RemovalReceiptConflict)
        else do
          execute $
            "INSERT INTO mondo.removal_audit (removal_id,cause,authorized_by) VALUES ("
              <> Sql.param jobName
              <> ","
              <> Sql.param causeName
              <> ","
              <> Sql.param authority
              <> ")"
          forM_ targets $ \target -> do
            position <- sourceHead target.kind
            execute $
              "INSERT INTO mondo.removal_streams (removal_id,target_kind,target_id,invitation_id,through_position) VALUES ("
                <> Sql.param jobName
                <> ","
                <> Sql.param target.kind
                <> ","
                <> Sql.param target.identifier
                <> ","
                <> Sql.param (fmap invitationIdText target.invitation)
                <> ","
                <> Sql.param position
                <> ")"
          forM_ prior $ \dependency ->
            execute $
              "INSERT INTO mondo.removal_dependencies VALUES (" <> Sql.param jobName <> "," <> Sql.param (removalIdText dependency) <> ") ON CONFLICT DO NOTHING"
          forM_ subject $ \(kind, reference) ->
            execute $
              "INSERT INTO mondo.removal_subjects VALUES (" <> Sql.param jobName <> "," <> Sql.param (subjectKindText kind) <> "," <> Sql.param (subjectRefText reference) <> ")"
          suppress job cause
          scheduleRemovalResume job
          pure (Right (Just job))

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

suppress :: RemovalId -> RemovalCause -> Tx.Transaction ()
suppress job cause = do
  execute $
    "UPDATE mondo.response_identity SET response_id=NULL,instrument_id=NULL,revision=NULL WHERE response_id IN (" <> targetsOf "response" job <> ")"
  blockFacts job cause
  forM_ removalDrops $ \(table, remove) ->
    when (table `elem` immediate && (cause /= Withdrawal || table /= "response_state")) (remove job)
  where
    immediate = ["command_receipts", "invitation_identity", "invitation_links", "response_identity", "response_state", "timer_targets"]

-- Parent receipts survive as a scoped refusal until their retry window ends.
-- Deleting the parent would allow an interrupted batch to recreate an erased member.
dropReceipts :: RemovalId -> Tx.Transaction ()
dropReceipts job = do
  -- A visitor's key is spent, not deleted: it keeps only its instrument
  -- scope, lookup digest and expiry, so a retry conflicts until the key
  -- expires and can never recover or recreate the removed response.
  execute $
    "UPDATE mondo.command_receipts SET suppressed=true,resource_id=NULL,command_id=NULL,committed_position=NULL,fingerprint=NULL,fingerprint_key_id=NULL"
      <> " WHERE actor_kind='visitor' AND resource_id IN ("
      <> targetsOf "response" job
      <> ")"
  execute $
    "UPDATE mondo.command_receipts SET suppressed=true WHERE command_id IN (SELECT parent_command_id FROM mondo.invitation_receipt_members"
      <> " WHERE invitation_id IN ("
      <> targetsOf "invitation" job
      <> "))"
  dropReceiptMembers job
  execute $
    "DELETE FROM mondo.command_receipts receipt WHERE resource_id IN ("
      <> targetsOf "response" job
      <> ")"
      <> " OR resource_id IN ("
      <> targetsOf "invitation" job
      <> ")"
      <> " OR (actor_kind='link' AND actor_subject IN ("
      <> targetsOf "invitation" job
      <> "))"
      <> " OR EXISTS (SELECT 1 FROM mondo.removal_subjects subject WHERE subject.removal_id="
      <> Sql.param (removalIdText job)
      <> " AND (subject.subject_kind,subject.subject_ref)=(receipt.actor_kind,receipt.actor_subject))"

dropReceiptMembers :: RemovalId -> Tx.Transaction ()
dropReceiptMembers job =
  execute $
    "DELETE FROM mondo.invitation_receipt_members member WHERE member.parent_command_id IN ("
      <> " SELECT affected.parent_command_id FROM mondo.invitation_receipt_members affected WHERE affected.invitation_id IN ("
      <> targetsOf "invitation" job
      <> "))"

dropTimers :: RemovalId -> Tx.Transaction ()
dropTimers job = do
  timers <-
    selectRows
      ( "DELETE FROM mondo.timer_targets WHERE invitation_id IN ("
          <> targetsOf "invitation" job
          <> ")"
          <> " OR response_id IN ("
          <> targetsOf "response" job
          <> ") RETURNING timer_id"
      )
      (TimerId <$> column Decode.uuid)
  forM_ timers (void . cancelTimerTx)

dropFacts :: RemovalId -> Tx.Transaction ()
dropFacts job = execute ("DELETE FROM mondo.fact_deliveries delivery WHERE " <> affectedFacts job)

affectedFacts :: RemovalId -> Snippet
affectedFacts job =
  "invitation_id IN ("
    <> targetsOf "invitation" job
    <> ")"
    <> " OR response_id IN ("
    <> targetsOf "response" job
    <> ")"
    <> " OR EXISTS (SELECT 1 FROM mondo.removal_subjects subject WHERE subject.removal_id="
    <> Sql.param (removalIdText job)
    <> " AND (subject.subject_kind,subject.subject_ref)=(delivery.recipient_kind,delivery.recipient_subject))"

blockFacts :: RemovalId -> RemovalCause -> Tx.Transaction ()
blockFacts job cause = do
  execute ("UPDATE mondo.fact_deliveries delivery SET blocked_for_removal=true WHERE " <> affectedFacts job)
  when (cause == Erasure) $
    execute $
      "UPDATE mondo.removal_notices SET disposition='erasure_priority' WHERE disposition='pending' AND removal_id IN ("
        <> "SELECT removal_notice FROM mondo.fact_deliveries delivery WHERE "
        <> affectedFacts job
        <> ")"

-- The order also serves as the FK-safe cleanup order. Keep every application
-- table on this list or give its exemption an explicit reason.
removalDrops :: [(Text, RemovalId -> Tx.Transaction ())]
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
    rowDrop table kind key = (table, \job -> execute ("DELETE FROM " <> Sql.sql (qualifyTable "mondo" table) <> " WHERE " <> Sql.sql key <> " IN (" <> targetsOf kind job <> ")"))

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
    ("public_intake_counts", "Intake counts name an instrument and an hour and no respondent; removing a response never lowers the day's admissions.")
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
              drops job
              Just
                <$> selectRows
                  ( "SELECT target_kind,target_id,invitation_id FROM mondo.removal_streams WHERE removal_id="
                      <> Sql.param jobName
                      <> " AND NOT deleted ORDER BY target_kind DESC,target_id LIMIT 100"
                  )
                  targetRow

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
      <> affectedFacts job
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

drops :: RemovalId -> Tx.Transaction ()
drops job = do
  ids <-
    selectRows
      ("SELECT target_id FROM mondo.removal_streams WHERE removal_id=" <> Sql.param (removalIdText job) <> " ORDER BY target_id")
      (column Decode.text)
  forM_ ids lockRemovalTarget
  forM_ removalDrops (\(_, remove) -> remove job)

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
          if not absent
            then pure False
            else do
              drops job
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
    ( "SELECT audit.removal_id,audit.cause,audit.started_at,audit.completed_at,"
        <> " coalesce(audit.verified_count,(SELECT count(*) FROM mondo.removal_streams work WHERE work.removal_id=audit.removal_id)),"
        <> " EXISTS (SELECT 1 FROM mondo.removal_streams work WHERE work.removal_id=audit.removal_id AND work.waiting_on_lease)"
        <> " FROM mondo.removal_audit audit WHERE audit.removal_id="
        <> Sql.param (removalIdText job)
    )
    ( RemovalReport
        <$> removalColumn
        <*> column Decode.text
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

targetsOf :: Text -> RemovalId -> Snippet
targetsOf kind job = "SELECT target_id FROM mondo.removal_streams WHERE target_kind=" <> Sql.param kind <> " AND removal_id=" <> Sql.param (removalIdText job)

causeDetails :: RemovalCause -> (Text, Text)
causeDetails Erasure = ("erasure", "operator")
causeDetails Withdrawal = ("withdrawal", "respondent")
causeDetails Retention = ("retention", "retention-policy")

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
