module Mondo.Response.Identity
  ( ResponseId,
    parseResponseId,
    responseIdText,
    RespondentKind (..),
    respondentKindText,
    CollectionMode (..),
    collectionModeText,
    parseCollectionMode,
    ResponseSubject (..),
    RunReference (..),
    parseRunReference,
  )
where

import Data.Char (isPrint)
import Data.List (find)
import Data.Text (Text)
import Data.Text qualified as Text
import Keiki.Shape (CanonicalTypeName (..))
import Mondo.Generated.Nominals
import Mondo.Subject (SubjectRef)

newtype ResponseSubject = ResponseSubject {reference :: Maybe SubjectRef}
  deriving stock (Eq)

instance Show ResponseSubject where
  show _ = "ResponseSubject <redacted>"

instance CanonicalTypeName ResponseSubject where
  canonicalTypeName _ = "mondo.ResponseSubject.v1"

newtype RunReference = RunReference {value :: Maybe Text}
  deriving stock (Eq)

instance Show RunReference where
  show _ = "RunReference <redacted>"

instance CanonicalTypeName RunReference where
  canonicalTypeName _ = "mondo.RunReference.v1"

parseRunReference :: Maybe Text -> Maybe RunReference
parseRunReference Nothing = Just (RunReference Nothing)
parseRunReference reference@(Just value)
  | not (Text.null (Text.strip value)) && Text.length value <= 256 && Text.all isPrint value =
      Just (RunReference reference)
  | otherwise = Nothing

parseCollectionMode :: Text -> Maybe CollectionMode
parseCollectionMode raw = find ((== raw) . collectionModeText) [minBound .. maxBound]
