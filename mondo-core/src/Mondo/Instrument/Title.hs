module Mondo.Instrument.Title
  ( InstrumentTitle,
    parseInstrumentTitle,
    instrumentTitleText,
    instrumentTitleBinding,
  )
where

import Data.Char (isPrint, isSpace)
import Data.Text (Text)
import Data.Text qualified as Text
import Keiro.Codec.Nominal (NominalBinding (..))

newtype InstrumentTitle = InstrumentTitle Text
  deriving stock (Eq, Ord, Show)

parseInstrumentTitle :: Text -> Maybe InstrumentTitle
parseInstrumentTitle raw
  | Text.all isPrint raw && Text.any (not . isSpace) raw = Just (InstrumentTitle raw)
  | otherwise = Nothing

instrumentTitleText :: InstrumentTitle -> Text
instrumentTitleText (InstrumentTitle raw) = raw

instrumentTitleBinding :: NominalBinding InstrumentTitle Text
instrumentTitleBinding = NominalBinding instrumentTitleText InstrumentTitle
