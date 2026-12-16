module Mondo.Subject
  ( SubjectRef,
    parseSubjectRef,
    subjectRefText,
    SubjectKind (..),
    subjectKindText,
    subjectRefBinding,
  )
where

import Data.Char (isPrint)
import Data.Text (Text)
import Data.Text qualified as Text
import Keiro.Codec.Nominal (NominalBinding (..))
import Mondo.Generated.Nominals (SubjectKind (..), subjectKindText)

newtype SubjectRef = SubjectRef Text
  deriving stock (Eq, Ord, Show)

parseSubjectRef :: Text -> Maybe SubjectRef
parseSubjectRef raw
  | not (Text.null raw) && Text.length raw <= 256 && Text.all isPrint raw =
      Just (SubjectRef raw)
  | otherwise = Nothing

subjectRefText :: SubjectRef -> Text
subjectRefText (SubjectRef raw) = raw

-- The nominal codec must be total. Untrusted subject references enter
-- through parseSubjectRef before they become command inputs.
subjectRefBinding :: NominalBinding SubjectRef Text
subjectRefBinding = NominalBinding subjectRefText SubjectRef
