module Mondo.Results.Policy
  ( Disclosure,
    disclosurePolicy,
    allowsGroup,
    allowsBreakdown,
    disclosedCount,
    ProgressTotals (..),
    progressTotals,
    canListInvitations,
  )
where

import Mondo.Instrument.Identity (IdentityPolicy (..))
import Numeric.Natural (Natural)

newtype Disclosure = Disclosure {minimumGroupSize :: Natural}
  deriving stock (Eq, Show)

-- Possession of this value permits attributed individual reads. Aggregate
-- readers also apply the threshold to the group and each visible breakdown.
disclosurePolicy :: IdentityPolicy -> Natural -> Maybe Disclosure
disclosurePolicy Attributed minimumSize = Just (Disclosure (max 1 minimumSize))
disclosurePolicy Confidential _ = Nothing
disclosurePolicy Anonymous _ = Nothing

allowsGroup :: Disclosure -> Natural -> Bool
allowsGroup disclosure size = size >= disclosure.minimumGroupSize

allowsBreakdown :: Disclosure -> [Natural] -> Bool
allowsBreakdown disclosure = all (\count -> count == 0 || allowsGroup disclosure count)

disclosedCount :: Disclosure -> Natural -> Maybe Natural
disclosedCount disclosure count
  | allowsBreakdown disclosure [count] = Just count
  | otherwise = Nothing

data ProgressTotals = ProgressTotals
  { asked :: !(Maybe Natural),
    started :: !(Maybe Natural),
    submitted :: !(Maybe Natural),
    notSubmitted :: !(Maybe Natural),
    visitorSubmissions :: !(Maybe Natural)
  }
  deriving stock (Eq, Show)

-- | The first three totals count invitations only: a visitor was not asked.
-- Visitor submissions are a separate total under the same group rule.
progressTotals :: Disclosure -> Bool -> Natural -> Natural -> Natural -> Natural -> ProgressTotals
progressTotals disclosure voluntary asked started submitted visitors
  | voluntary = ProgressTotals Nothing Nothing (Just submitted) (disclosedCount disclosure (asked - submitted)) visitorTotal
  | canListInvitations disclosure voluntary asked started submitted = ProgressTotals (Just asked) (Just started) (Just submitted) Nothing visitorTotal
  | otherwise = ProgressTotals Nothing Nothing Nothing Nothing visitorTotal
  where
    visitorTotal = disclosedCount disclosure visitors

-- Voluntary pages contain only submitters. A fixed-audience page would
-- reconstruct each partition, so apply the same check used by its totals.
canListInvitations :: Disclosure -> Bool -> Natural -> Natural -> Natural -> Bool
canListInvitations disclosure voluntary asked started submitted =
  voluntary || allowsBreakdown disclosure [asked - started, started - submitted, submitted]
