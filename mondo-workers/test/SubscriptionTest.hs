module Main (main) where

import Mondo.Instrument.Projection (InstrumentSubscription (..), resolveInstrumentSubscription)
import Test.Tasty (defaultMain)
import Test.Tasty.HUnit (assertFailure, testCase, (@?=))

main :: IO ()
main =
  defaultMain $
    testCase "the worker consumes the registered Instrument subscription" $
      case resolveInstrumentSubscription of
        Right subscription -> subscription.name @?= "mondo-instrument-projection"
        Left _ -> assertFailure "The generated projection catalog could not resolve the subscription."
