module Mondo.Response.Fold
  ( ResponseHistory (..),
    loadResponseHistory,
  )
where

import Control.Monad (foldM)
import Data.Foldable (toList)
import Data.Map.Strict qualified as Map
import Keiro.Codec (Codec (..))
import Keiro.Stream (streamName)
import Kiroku.Store.Read (readStreamForward)
import Kiroku.Store.Types (RecordedEvent (..), StreamVersion (..))
import Mondo.App.Config (AppConfig (..))
import Mondo.Postgres.Runner (runStore)
import Mondo.Response.Command
import Mondo.Response.Path
import Mondo.Response.Reservation (ResponseRecord (..), ResponseState (..))
import Numeric.Natural (Natural)

data ResponseHistory = ResponseHistory
  { opening :: !ResponseOpenedData,
    answers :: !AnswerBook,
    saveCount :: !Natural,
    recordedState :: !ResponseState,
    submittedPath :: !(Maybe Path)
  }
  deriving stock (Eq)

-- The inline state captures the number of committed saves and whether a
-- terminal event followed them. Read only that prefix and check all versions.
loadResponseHistory :: AppConfig -> ResponseRecord -> IO (Maybe ResponseHistory)
loadResponseHistory _ response | response.state == Withdrawn = pure Nothing
loadResponseHistory config response = do
  outcome <- runStore config.store (page (StreamVersion 0) Nothing)
  pure (either (const Nothing) id outcome)
  where
    end = 1 + fromIntegral response.saveCount + if response.state == InProgress then 0 else 1
    stream = streamName (responseStreamFor response.responseId)

    page cursor@(StreamVersion seen) folded
      | seen >= end = pure (folded >>= verifyHistory)
      | otherwise = do
          result <- readStreamForward stream cursor (fromIntegral (min 128 (end - seen)))
          case toList result of
            [] -> pure Nothing
            next : rest -> case foldM incorporate (seen, folded) (next : rest) of
              Left () -> pure Nothing
              Right (lastVersion, current) -> page (StreamVersion lastVersion) current

    verifyHistory history
      | history.opening.responseId == response.responseId
          && history.opening.instrumentId == response.instrumentId
          && history.opening.revisionNumber == response.revision
          && history.saveCount == response.saveCount
          && history.recordedState == response.state =
          Just history
      | otherwise = Nothing

    incorporate (previous, folded) recorded =
      let StreamVersion version = recorded.streamVersion
       in if previous + 1 /= version
            then Left ()
            else case (folded, responseEventCodec.decode recorded.eventType recorded.payload) of
              (Nothing, Right (ResponseOpened opened)) -> Right (version, Just (ResponseHistory opened Map.empty 0 InProgress Nothing))
              (Just history, Right (AnswersSaved saved))
                | history.recordedState == InProgress && saved.expectedSaveCount == history.saveCount ->
                    Right (version, Just history {answers = applyPatch history.answers saved.answerPatch, saveCount = history.saveCount + 1})
              (Just history, Right (ResponseSubmitted submitted))
                | history.recordedState == InProgress && submitted.expectedSaveCount == history.saveCount ->
                    Right (version, Just history {recordedState = Submitted, submittedPath = Just submitted.submittedPath})
              (Just history, Right (ResponseExpired _))
                | history.recordedState == InProgress -> Right (version, Just history {recordedState = Expired})
              _ -> Left ()
