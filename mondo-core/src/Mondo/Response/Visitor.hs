-- | A visitor's submission to a public instrument.
--
-- A visitor has no account and no invitation. Eligibility is the
-- instrument's own public marking and open state, rechecked under a lock in
-- the transaction that appends the response. One accepted submission is one
-- command that creates one response stream, already submitted.
module Mondo.Response.Visitor
  ( PublicForm (..),
    PublicFormRefusal (..),
    readPublicForm,
    VisitorSubmission (..),
    VisitorRefusal (..),
    VisitorAccepted (..),
    submitVisitorResponse,
    visitorFingerprintValues,
  )
where

import Control.Monad (when)
import Data.Aeson (encode)
import Data.ByteString.Lazy qualified as Lazy
import Data.List (sortOn)
import Data.List.NonEmpty (NonEmpty)
import Data.Text (Text)
import Data.Text qualified as Text
import Data.Text.Encoding qualified as Text
import Data.Time (Day, NominalDiffTime, UTCTime (..), getCurrentTime)
import Hasql.Transaction qualified as Tx
import Kiroku.Store.Transaction (runTransaction)
import Mondo.App.Config (AppConfig (..))
import Mondo.App.Settings (Limits (..), Settings (..), revealSecret)
import Mondo.Generated.Nominals (CollectionMode, CommandId, IdentityPolicy (..), InstrumentId, instrumentIdText)
import Mondo.Instrument.Command (mintCommandId)
import Mondo.Instrument.Definition
import Mondo.Instrument.Persistence (InstrumentAuthority (..), RevisionRow (..), loadAuthority, loadAuthorityShared, loadRevision)
import Mondo.Instrument.PublicAccess (PublicAccess (..))
import Mondo.Integration.Producer (prepareIntakeLimitReached, prepareVisitorResponseSubmitted)
import Mondo.Postgres.Runner (runStore)
import Mondo.Receipt
import Mondo.Response.Answer (AnswerProblem)
import Mondo.Response.Command
import Mondo.Response.Identity (ResponseId, parseResponseId, responseIdText)
import Mondo.Response.Intake (Admission (..), admitWithinCap, lockIntake, recordAdmission)
import Mondo.Response.Path
import Mondo.Results.Reader (ResultsError (..), readSnapshot)
import Numeric.Natural (Natural)

-- | What a visitor is shown: the current revision with its consent text,
-- the retention period and the access settings it was checked against.
data PublicForm = PublicForm
  { instrument :: !InstrumentId,
    revision :: !Natural,
    definition :: !ValidDefinition,
    retentionDays :: !Natural,
    access :: !PublicAccess
  }
  deriving stock (Eq, Show)

-- | An unknown instrument, one that is not open, one whose public access is
-- off and one that is not attributed are one value on purpose.
data PublicFormRefusal = FormUnavailable | FormDependencyUnavailable
  deriving stock (Eq, Show)

data VisitorSubmission = VisitorSubmission
  { instrument :: !InstrumentId,
    revision :: !Natural,
    answers :: !AnswerPatch,
    key :: !VisitorKey,
    collectionMode :: !CollectionMode,
    access :: !PublicAccess
  }
  deriving stock (Eq, Show)

data VisitorRefusal
  = VisitorFormUnavailable
  | VisitorFormChanged
  | VisitorAnswersInvalid !(NonEmpty AnswerProblem)
  | VisitorKeyConflict
  | -- | The instrument's daily cap is reached; a retry can succeed after
    -- this many seconds, at the next UTC midnight.
    VisitorCapReached !Int
  | VisitorDependencyUnavailable
  deriving stock (Eq, Show)

data VisitorAccepted = VisitorAccepted
  { responseId :: !ResponseId,
    replayed :: !Bool
  }
  deriving stock (Eq, Show)

-- | Read the current form of a public instrument in one consistent snapshot.
readPublicForm :: AppConfig -> InstrumentId -> IO (Either PublicFormRefusal PublicForm)
readPublicForm config instrument = do
  result <- readSnapshot config ["instrument_authority"] $ do
    authority <- loadAuthority instrument
    case authority of
      Just row | Just access <- publicFor row -> do
        revision <- loadRevision instrument row.currentRevision
        pure (Right (row, access, revision))
      _ -> pure (Left MissingInstrument)
  pure $ case result of
    Left MissingInstrument -> Left FormUnavailable
    Left _ -> Left FormDependencyUnavailable
    Right (_, _, Nothing) -> Left FormDependencyUnavailable
    Right (row, access, Just revision) ->
      case (validateDefinition storedLimits row.identityPolicy revision.definition, row.retentionDays) of
        (Right valid, Just days) -> Right (PublicForm instrument revision.number valid days access)
        _ -> Left FormDependencyUnavailable

-- | The instrument's public access when a visitor may answer it.
publicFor :: InstrumentAuthority -> Maybe PublicAccess
publicFor row = case row.publicAccess of
  Just access
    | access.enabled && row.state == "open" && row.identityPolicy == Attributed && row.currentRevision > 0 ->
        Just access
  _ -> Nothing

-- | Publication already validated the immutable definition, so no current
-- configuration cap can make a published revision unreadable.
storedLimits :: Limits
storedLimits = Limits maxBound maxBound maxBound maxBound maxBound maxBound maxBound maxBound

data GuardRefusal = GuardUnavailable | GuardChanged | GuardLostClaim | GuardFactFailed | GuardCapReached !Int

-- | Accept a visitor's whole submission as one response.
submitVisitorResponse ::
  AppConfig ->
  ReceiptKeyring ->
  NominalDiffTime ->
  VisitorSubmission ->
  IO (Either VisitorRefusal VisitorAccepted)
submitVisitorResponse config keys window submission =
  case makeVisitorLookupKey . revealSecret =<< config.settings.visitorLookupKey of
    -- Without the shared lookup secret a retry could not find its receipt,
    -- so no visitor is admitted.
    Nothing -> pure (Left VisitorDependencyUnavailable)
    Just lookupKey -> do
      form <- readPublicForm config submission.instrument
      case form of
        Left FormUnavailable -> pure (Left VisitorFormUnavailable)
        Left FormDependencyUnavailable -> pure (Left VisitorDependencyUnavailable)
        Right current
          | current.revision /= submission.revision || current.access /= submission.access -> pure (Left VisitorFormChanged)
          | otherwise -> case normalizeSubmission config.settings.limits current.definition submission.answers of
              Left problems -> pure (Left (VisitorAnswersInvalid problems))
              Right (kept, path) -> do
                now <- getCurrentTime
                let input = receiptInput lookupKey now kept
                known <- lookupWith input
                case known of
                  Right (MatchingReceipt result) -> pure (replayOf result)
                  Right MismatchedReceipt -> pure (Left VisitorKeyConflict)
                  Right MissingReceipt -> append input kept path now
                  _ -> pure (Left VisitorDependencyUnavailable)
  where
    receiptInput lookupKey now kept =
      ReceiptInput
        { actor = VisitorActor submission.instrument,
          key = visitorRequestKey lookupKey submission.instrument (resolvedKey now kept),
          operation = "submit-visitor-response",
          target = Just (instrumentIdText submission.instrument),
          values = visitorFingerprintValues submission.revision kept
        }

    -- A tokenless plain post without a key of its own is recorded once for
    -- identical normalized content in one UTC hour.
    resolvedKey now kept = case submission.key of
      VisitorKey DerivedKey _ ->
        VisitorKey DerivedKey (Text.intercalate "\n" (hourText now : visitorFingerprintValues submission.revision kept))
      given -> given

    hourText now = Text.pack (show (utctDay now) <> "T" <> show (floor (utctDayTime now / 3600) :: Int))

    lookupWith input = runStore config.store (runTransaction (lookupReceipt keys input))

    replayOf result = case parseResponseId result.resourceId of
      Right response -> Right (VisitorAccepted response True)
      Left _ -> Left VisitorDependencyUnavailable

    append input kept path now = do
      minted <- (,) <$> mintResponseId <*> mintCommandId
      case minted of
        (Right response, Right command) -> do
          let request =
                SubmitVisitorResponseData
                  response
                  submission.instrument
                  submission.revision
                  Attributed
                  submission.collectionMode
                  kept
                  path
                  command
                  now
          pending <- prepareVisitorResponseSubmitted request
          limit <- prepareIntakeLimitReached submission.instrument now
          case (pending, limit) of
            (Right enqueue, Right enqueueLimit) -> do
              decision <- runResponseCommand config (SubmitVisitorResponse request) (admit input command response enqueue enqueueLimit)
              case decision of
                ResponseAccepted -> pure (Right (VisitorAccepted response False))
                ResponseGuardRefused GuardUnavailable -> pure (Left VisitorFormUnavailable)
                ResponseGuardRefused GuardChanged -> pure (Left VisitorFormChanged)
                ResponseGuardRefused GuardLostClaim -> recoverWinner input
                ResponseGuardRefused GuardFactFailed -> pure (Left VisitorDependencyUnavailable)
                ResponseGuardRefused (GuardCapReached seconds) -> pure (Left (VisitorCapReached seconds))
                _ -> pure (Left VisitorDependencyUnavailable)
            _ -> pure (Left VisitorDependencyUnavailable)
        _ -> pure (Left VisitorDependencyUnavailable)

    -- The guard runs in the append transaction. It is the only admission
    -- check that counts: no delayed projection admits a visitor. Under the
    -- instrument's intake lock it rechecks the receipt, so a retry racing
    -- for the last slot finds the winner instead of the full cap, then
    -- checks the cap, claims the receipt, counts the admission and saves
    -- the facts. Any failure rolls all of it back with the append.
    admit :: ReceiptInput -> CommandId -> ResponseId -> Tx.Transaction () -> (Day -> Natural -> Tx.Transaction ()) -> Tx.Transaction (Either GuardRefusal ())
    admit input command response enqueue enqueueLimit = do
      authority <- loadAuthorityShared submission.instrument
      case authority of
        Just row
          | Just access <- publicFor row ->
              if row.currentRevision /= submission.revision || access /= submission.access
                then pure (Left GuardChanged)
                else do
                  lockIntake submission.instrument
                  known <- lookupReceipt keys input
                  case known of
                    MissingReceipt -> do
                      admission <- admitWithinCap submission.instrument access.dailyCap
                      case admission of
                        AtCap seconds -> pure (Left (GuardCapReached seconds))
                        Admitted hour day filled -> do
                          claimed <- claimReceipt keys window input command (responseIdText response)
                          case claimed of
                            ExistingReceipt -> pure (Left GuardLostClaim)
                            Claimed -> do
                              recordAdmission submission.instrument hour
                              when filled (enqueueLimit day access.dailyCap)
                              enqueue
                              pure (Right ())
                    -- Another attempt committed under this key: roll back and
                    -- answer with the winner, or a conflict for a spent key.
                    _ -> pure (Left GuardLostClaim)
        _ -> pure (Left GuardUnavailable)

    -- Another attempt under the same key committed first. Only a matching
    -- live receipt is the same submission.
    recoverWinner input =
      lookupWith input >>= \case
        Right (MatchingReceipt result) -> pure (replayOf result)
        Right MismatchedReceipt -> pure (Left VisitorKeyConflict)
        _ -> pure (Left VisitorDependencyUnavailable)

-- | The fingerprint covers the acknowledged revision and the canonical
-- encoding of the normalized answers sorted by question.
visitorFingerprintValues :: Natural -> AnswerPatch -> [Text]
visitorFingerprintValues revision kept =
  [ Text.pack (show revision),
    Text.decodeUtf8 (Lazy.toStrict (encode (AnswerPatch (sortOn (questionIdText . (.questionId)) kept.entries))))
  ]
