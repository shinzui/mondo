module Main (main) where

import Mondo.Authorization (Decision (..), Permission (..), authorize, authorizeOperator)
import Mondo.Subject (Caller (..), SubjectKind (..), parseSubjectRef)
import Test.Tasty (defaultMain, testGroup)
import Test.Tasty.HUnit (assertFailure, testCase, (@?=))

main :: IO ()
main =
  defaultMain $
    testGroup
      "Instrument authorization"
      [ testCase "delegation permits draft and ask for that owner" $
          withCaller $ \caller owner stranger -> do
            authorize caller Draft owner @?= Permit
            authorize caller Ask owner @?= Permit
            authorize caller ReadResults stranger @?= Deny,
        testCase "operators do not inherit publication or ownership" $
          withCaller $ \caller owner stranger -> do
            authorizeOperator caller @?= Permit
            authorize caller Publish owner @?= Deny
            authorize caller Draft stranger @?= Deny
      ]
  where
    withCaller check =
      case (parseSubjectRef "agent", parseSubjectRef "owner", parseSubjectRef "stranger") of
        (Just agent, Just owner, Just stranger) -> check (Caller agent Agent (Just owner) True) owner stranger
        _ -> assertFailure "Test subjects must parse."
