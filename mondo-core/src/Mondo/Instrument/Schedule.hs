module Mondo.Instrument.Schedule (InstrumentDeadline (..)) where

import Data.Time (UTCTime)
import Keiki.Shape (CanonicalTypeName (..))

newtype InstrumentDeadline = InstrumentDeadline {deadlineTime :: Maybe UTCTime}
  deriving stock (Eq, Show)

instance CanonicalTypeName InstrumentDeadline where
  canonicalTypeName _ = "mondo.InstrumentDeadline.v1"
