module Mondo.Invitation.Timer
  ( DeadlineTimer,
    timerPurpose,
    prepareDeadlineTimer,
    scheduleDeadline,
    findTimerTarget,
    removeTimerTarget,
    cancelInvitationTimers,
  )
where

import Control.Monad (void)
import Data.Aeson (object)
import Data.Foldable (traverse_)
import Data.Functor.Contravariant ((>$<))
import Data.KindID.V7 qualified as KindId
import Data.Text (Text)
import Data.Time (UTCTime)
import Hasql.Decoders qualified as Decode
import Hasql.Encoders qualified as Encode
import Hasql.Statement (preparable)
import Hasql.Transaction qualified as Tx
import Keiro.Timer (TimerId (..), TimerRequest (..), cancelTimerTx, scheduleTimerOnceTx)
import Mondo.Generated.Nominals (InvitationId, invitationIdText, parseInvitationId)

data DeadlineTimer = DeadlineTimer !InvitationId !TimerRequest

timerPurpose :: Text
timerPurpose = "invitation-deadline"

prepareDeadlineTimer :: InvitationId -> UTCTime -> IO DeadlineTimer
prepareDeadlineTimer invitation deadline = do
  identity <- KindId.genKindID @"timer"
  pure $
    DeadlineTimer invitation $
      TimerRequest
        { timerId = TimerId (KindId.getUUID identity),
          processManagerName = timerPurpose,
          correlationId = KindId.toText identity,
          fireAt = deadline,
          payload = object [],
          traceContext = Nothing
        }

scheduleDeadline :: DeadlineTimer -> Tx.Transaction ()
scheduleDeadline (DeadlineTimer invitation scheduled) = do
  created <- scheduleTimerOnceTx scheduled
  if created
    then
      Tx.statement (invitation, scheduled) $
        preparable
          "INSERT INTO mondo.timer_targets (invitation_id, timer_id, expected_deadline) VALUES ($1,$2,$3)"
          ((fst >$< invitationParam) <> (((.timerId) . snd) >$< timerParam) <> (((.fireAt) . snd) >$< Encode.param (Encode.nonNullable Encode.timestamptz)))
          Decode.noResult
    else pure ()

findTimerTarget :: TimerId -> Tx.Transaction (Maybe (InvitationId, UTCTime))
findTimerTarget identity =
  Tx.statement identity $
    preparable
      "SELECT invitation_id, expected_deadline FROM mondo.timer_targets WHERE timer_id=$1"
      timerParam
      (Decode.rowMaybe ((,) <$> Decode.column (Decode.nonNullable (Decode.refine parseInvitationId Decode.text)) <*> Decode.column (Decode.nonNullable Decode.timestamptz)))

removeTimerTarget :: TimerId -> Tx.Transaction ()
removeTimerTarget identity =
  Tx.statement identity (preparable "DELETE FROM mondo.timer_targets WHERE timer_id=$1" timerParam Decode.noResult)

cancelInvitationTimers :: InvitationId -> Tx.Transaction ()
cancelInvitationTimers invitation = do
  identities <-
    Tx.statement invitation $
      preparable
        "DELETE FROM mondo.timer_targets WHERE invitation_id=$1 RETURNING timer_id"
        invitationParam
        (Decode.rowList (TimerId <$> Decode.column (Decode.nonNullable Decode.uuid)))
  traverse_ (void . cancelTimerTx) identities

invitationParam :: Encode.Params InvitationId
invitationParam = invitationIdText >$< Encode.param (Encode.nonNullable Encode.text)

timerParam :: Encode.Params TimerId
timerParam = (\(TimerId value) -> value) >$< Encode.param (Encode.nonNullable Encode.uuid)
