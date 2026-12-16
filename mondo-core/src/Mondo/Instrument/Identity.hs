module Mondo.Instrument.Identity
  ( InstrumentId,
    parseInstrumentId,
    instrumentIdText,
    IdentityPolicy (..),
    InstrumentRejection (..),
    parseIdentityPolicy,
    identityPolicyText,
  )
where

import Data.List (find)
import Data.Text (Text)
import Mondo.Generated.Nominals
  ( IdentityPolicy (..),
    InstrumentId,
    InstrumentRejection (..),
    identityPolicyText,
    instrumentIdText,
    parseInstrumentId,
  )

parseIdentityPolicy :: Text -> Maybe IdentityPolicy
parseIdentityPolicy raw = find ((== raw) . identityPolicyText) [minBound .. maxBound]
