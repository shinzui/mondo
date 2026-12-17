module Mondo.Removal.Fence (lockRemovalTarget, lockRemovalTargets, lockErasureSubject, subjectPendingErasure, projectLiveTarget) where

import Control.Monad (void, when)
import Data.List (sort)
import Data.Text (Text)
import Hasql.Decoders qualified as Decode
import Hasql.DynamicStatements.Snippet qualified as Sql
import Hasql.Encoders qualified as Encode
import Hasql.Transaction qualified as Tx
import Keiro.Connection (qualifyTable)
import Kiroku.Store.Types (EventId (..), RecordedEvent (..))
import Mondo.Subject (SubjectKind, SubjectRef, subjectKindText, subjectRefText)

lockRemovalTarget :: Text -> Tx.Transaction ()
lockRemovalTarget identifier = lock ("mondo:remove:" <> identifier)

-- | Lock many targets in one statement, in identifier order, so that a
-- removal of thousands of targets takes them in the same order as any other
-- removal and as many round trips as one. Each lock is the one
-- 'lockRemovalTarget' takes.
lockRemovalTargets :: [Text] -> Tx.Transaction ()
lockRemovalTargets [] = pure ()
lockRemovalTargets identifiers =
  void $
    Tx.statement () $
      Sql.toStatement
        ( "SELECT count(pg_advisory_xact_lock(hashtextextended('mondo:remove:'||target.identifier,0))) FROM (SELECT item.identifier FROM unnest("
            <> Sql.encoderAndParam (Encode.nonNullable (Encode.foldableArray (Encode.nonNullable Encode.text))) (sort identifiers)
            <> ") WITH ORDINALITY AS item(identifier,position) ORDER BY item.position) target"
        )
        (Decode.singleRow (Decode.column (Decode.nonNullable Decode.int8)))

lockErasureSubject :: SubjectKind -> SubjectRef -> Tx.Transaction ()
lockErasureSubject kind subject = lock ("mondo:erase:" <> subjectKindText kind <> ":" <> subjectRefText subject)

lock :: Text -> Tx.Transaction ()
lock key =
  void $
    Tx.statement () $
      Sql.toStatement
        ("SELECT true FROM pg_advisory_xact_lock(hashtextextended(" <> Sql.param key <> ",0))")
        (Decode.singleRow (Decode.column (Decode.nonNullable Decode.bool)))

subjectPendingErasure :: SubjectKind -> SubjectRef -> Tx.Transaction Bool
subjectPendingErasure kind subject =
  Tx.statement () $
    Sql.toStatement
      ( "SELECT EXISTS (SELECT 1 FROM mondo.removal_subjects WHERE subject_kind="
          <> Sql.param (subjectKindText kind)
          <> " AND subject_ref="
          <> Sql.param (subjectRefText subject)
          <> ")"
      )
      (Decode.singleRow (Decode.column (Decode.nonNullable Decode.bool)))

projectLiveTarget :: Text -> RecordedEvent -> Tx.Transaction () -> Tx.Transaction ()
projectLiveTarget identifier event write = do
  lockRemovalTarget identifier
  let EventId eventId = event.eventId
  visible <-
    Tx.statement () $
      Sql.toStatement
        ( "SELECT EXISTS (SELECT 1 FROM "
            <> Sql.sql (qualifyTable "kiroku" "events")
            <> " WHERE event_id="
            <> Sql.param eventId
            <> ")"
            <> " AND NOT EXISTS (SELECT 1 FROM mondo.removal_streams WHERE target_id="
            <> Sql.param identifier
            <> ")"
        )
        (Decode.singleRow (Decode.column (Decode.nonNullable Decode.bool)))
  when visible write
