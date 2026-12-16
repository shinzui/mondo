module Mondo.Response.Participation (Participation (..), participation, participationOn, participationText) where

import Data.Text (Text)
import Mondo.Response.Reservation qualified as Response

data Participation = NotStarted | InProgress | Submitted | Expired | Unavailable
  deriving stock (Eq, Show)

participation :: Response.Reservation -> Participation
participation Response.Unreserved = participationOn False Nothing
participation (Response.Reserved response) = participationOn True (Just response.state)
participation Response.Spent = participationOn True Nothing
participation Response.ReservationUnavailable = participationOn True Nothing

participationOn :: Bool -> Maybe Response.ResponseState -> Participation
participationOn False _ = NotStarted
participationOn True (Just Response.InProgress) = InProgress
participationOn True (Just Response.Submitted) = Submitted
participationOn True (Just Response.Expired) = Expired
participationOn True (Just Response.Withdrawn) = Unavailable
participationOn True Nothing = Unavailable

participationText :: Participation -> Text
participationText = \case
  NotStarted -> "not_started"
  InProgress -> "in_progress"
  Submitted -> "submitted"
  Expired -> "expired"
  Unavailable -> "unavailable"
