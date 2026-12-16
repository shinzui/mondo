module Main (main) where

import Control.Monad (forM_, unless)
import Data.Aeson (Key, Value (..), object, (.=))
import Data.Aeson.KeyMap qualified as KeyMap
import Data.Either (isLeft, isRight)
import Data.Text qualified as Text
import Keiro.Codec (Codec (..), EventType (..))
import Mondo.Generated.Conformance (runServiceBehaviorChecks, runServiceConformanceChecks)
import Mondo.Instrument.Event (InstrumentEvent, instrumentEventCodec)
import Mondo.Instrument.Identity (parseInstrumentId)
import Mondo.Instrument.Title (parseInstrumentTitle)
import Mondo.Subject (parseSubjectRef)
import System.Exit (exitFailure)

main :: IO ()
main = do
  generated <- runServiceConformanceChecks
  behavior <- runServiceBehaviorChecks
  let checks =
        generated
          <> behavior
          <> [ ("subjects reject an empty value", parseSubjectRef "" == Nothing),
               ("subjects reject control characters", parseSubjectRef "person:\nowner" == Nothing),
               ("subjects reject oversized values", parseSubjectRef (Text.replicate 257 "x") == Nothing),
               ("titles reject blank input", parseInstrumentTitle "   " == Nothing),
               ("titles reject control characters", parseInstrumentTitle "line\nbreak" == Nothing),
               ("instrument IDs reject the wrong prefix", isLeft (parseInstrumentId "command_01h455vb4pex5vsknk084sn02q")),
               ("instrument IDs reject noncanonical text", isLeft (parseInstrumentId "instrument_01H455VB4PEX5VSKNK084SN02Q")),
               ("instrument IDs reject UUIDs outside version 7", isLeft (parseInstrumentId "instrument_00000000000000000000000000")),
               ("stored events decode both valid identifiers", isRight (decodeCreated [])),
               ("stored events reject a wrong instrument prefix", isLeft (decodeCreated [("instrumentId", String "command_01h455vb4pex5vsknk084sn02q")])),
               ("stored events reject noncanonical instrument IDs", isLeft (decodeCreated [("instrumentId", String "instrument_01H455VB4PEX5VSKNK084SN02Q")])),
               ("stored events reject non-v7 command IDs", isLeft (decodeCreated [("commandId", String "command_00000000000000000000000000")]))
             ]
  forM_ checks $ \(label, passed) -> putStrLn ((if passed then "PASS " else "FAIL ") <> label)
  unless (all snd checks) exitFailure

decodeCreated :: [(Key, Value)] -> Either Text.Text InstrumentEvent
decodeCreated overrides =
  instrumentEventCodec.decode (EventType "InstrumentCreated") $
    object
      ( KeyMap.toList $
          KeyMap.union (KeyMap.fromList overrides) $
            KeyMap.fromList
              [ "instrumentId" .= String "instrument_01h455vb4pex5vsknk084sn02q",
                "owner" .= String "person:owner",
                "drafter" .= String "person:owner",
                "drafterKind" .= String "person",
                "title" .= String "Survey",
                "identityPolicy" .= String "attributed",
                "commandId" .= String "command_01h455vb4pex5vsknk084sn02q",
                "createdAt" .= String "2026-12-16T00:00:00Z"
              ]
      )
