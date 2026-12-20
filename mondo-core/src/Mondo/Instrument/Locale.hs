module Mondo.Instrument.Locale
  ( Locale (..),
    localeTag,
    parseLocale,
    supportedLocales,
  )
where

import Data.List (find)
import Data.Text (Text)

data Locale = English | Japanese
  deriving stock (Bounded, Enum, Eq, Ord, Show)

localeTag :: Locale -> Text
localeTag English = "en"
localeTag Japanese = "ja"

parseLocale :: Text -> Maybe Locale
parseLocale tag = find ((== tag) . localeTag) supportedLocales

supportedLocales :: [Locale]
supportedLocales = [minBound .. maxBound]
