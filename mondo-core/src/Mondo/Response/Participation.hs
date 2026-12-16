module Mondo.Response.Participation (Participation (..), participation, participationText) where

import Data.Text (Text)
import Mondo.Response.Reservation qualified as Response

data Participation = NotStarted | InProgress | Submitted | Expired | Unavailable
  deriving stock (Eq, Show)

participation :: Response.Reservation -> Participation
participation Response.Unreserved = NotStarted
participation (Response.Reserved response) = case response.state of
  Response.InProgress -> InProgress
  Response.Submitted -> Submitted
  Response.Expired -> Expired
participation Response.ReservationUnavailable = Unavailable

participationText :: Participation -> Text
participationText = \case
  NotStarted -> "not_started"
  InProgress -> "in_progress"
  Submitted -> "submitted"
  Expired -> "expired"
  Unavailable -> "unavailable"
