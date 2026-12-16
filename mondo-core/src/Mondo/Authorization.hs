module Mondo.Authorization (Permission (..), Decision (..), authorize, authorizeOperator) where

import Mondo.Subject (Caller (..), SubjectKind (..), SubjectRef, callerOwner)

data Permission = Draft | Publish | Ask | ReadResults
  deriving stock (Eq, Show)

data Decision = Permit | Deny
  deriving stock (Eq, Show)

authorize :: Caller -> Permission -> SubjectRef -> Decision
authorize caller permission owner
  | callerOwner caller /= owner = Deny
  | permission == Publish && caller.kind == Agent = Deny
  | otherwise = Permit

authorizeOperator :: Caller -> Decision
authorizeOperator caller = if caller.operator then Permit else Deny
