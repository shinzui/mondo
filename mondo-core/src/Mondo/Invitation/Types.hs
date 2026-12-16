module Mondo.Invitation.Types
  ( InvitationDeadline (..),
    invitationDeadline,
    deadlineTime,
    LinkDigest (..),
    RecipientReference (..),
  )
where

import Data.Aeson (FromJSON, ToJSON)
import Data.ByteString (ByteString)
import Data.Text (Text)
import Data.Time (UTCTime (..), diffTimeToPicoseconds, fromGregorian, picosecondsToDiffTime)
import GHC.Generics (Generic)
import Keiki.Shape (CanonicalTypeName (..))

data InvitationDeadline = InvitationDeadline
  { enabled :: !Bool,
    instant :: !UTCTime
  }
  deriving stock (Eq, Generic, Show)
  deriving anyclass (FromJSON, ToJSON)

invitationDeadline :: Maybe UTCTime -> InvitationDeadline
invitationDeadline = maybe (InvitationDeadline False epoch) (InvitationDeadline True . toMicroseconds)
  where
    epoch = UTCTime (fromGregorian 1970 1 1) 0
    -- PostgreSQL timestamps and timer targets share microsecond precision.
    toMicroseconds (UTCTime day offset) =
      UTCTime day (picosecondsToDiffTime ((diffTimeToPicoseconds offset `quot` 1000000) * 1000000))

deadlineTime :: InvitationDeadline -> Maybe UTCTime
deadlineTime deadline
  | deadline.enabled = Just deadline.instant
  | otherwise = Nothing

instance CanonicalTypeName InvitationDeadline where
  canonicalTypeName _ = "mondo.InvitationDeadline.v1"

newtype LinkDigest = LinkDigest {digestBytes :: ByteString}
  deriving stock (Eq)

instance Show LinkDigest where
  show _ = "LinkDigest <redacted>"

instance CanonicalTypeName LinkDigest where
  canonicalTypeName _ = "mondo.LinkDigest.v1"

newtype RecipientReference = RecipientReference {recipientText :: Maybe Text}
  deriving stock (Eq)

instance Show RecipientReference where
  show _ = "RecipientReference <redacted>"

instance CanonicalTypeName RecipientReference where
  canonicalTypeName _ = "mondo.RecipientReference.v1"
