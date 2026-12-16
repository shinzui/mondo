module Mondo.Subject
  ( SubjectRef,
    parseSubjectRef,
    subjectRefText,
    SubjectKind (..),
    Caller (..),
    callerOwner,
    subjectKindText,
    subjectRefBinding,
  )
where

import Data.Char (isPrint)
import Data.Maybe (fromMaybe)
import Data.Text (Text)
import Data.Text qualified as Text
import Keiki.Shape (CanonicalTypeName (..))
import Keiro.Codec.Nominal (NominalBinding (..))
import Mondo.Generated.Nominals (SubjectKind (..), subjectKindText)

newtype SubjectRef = SubjectRef Text
  deriving stock (Eq, Ord, Show)

instance CanonicalTypeName SubjectRef where
  canonicalTypeName _ = "mondo.SubjectRef.v1"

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

-- The token adapter verifies the caller and supplies delegation independently
-- of the command input. Authority can compare the resulting owner uniformly.
data Caller = Caller
  { subject :: !SubjectRef,
    kind :: !SubjectKind,
    delegatedOwner :: !(Maybe SubjectRef),
    operator :: !Bool
  }
  deriving stock (Eq, Show)

callerOwner :: Caller -> SubjectRef
callerOwner caller = fromMaybe caller.subject caller.delegatedOwner
