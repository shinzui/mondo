module Mondo.Server.Seam (withReceipt, withReceiptOutcome, acceptCreateInstrument, lookupInstrument) where

import Data.Time (NominalDiffTime, getCurrentTime)
import Keiro.ReadModel (ReadModelError (..))
import Kiroku.Store.Transaction (runTransaction)
import Mondo.Api.Problem (ProblemCode (..))
import Mondo.App.Config (AppConfig (..))
import Mondo.Authorization (Decision (..), Permission (..), authorize)
import Mondo.Instrument.Command (CreateDecision (..), applyCreateInstrument, prepareCreate)
import Mondo.Instrument.Event (CreateInstrumentData (..))
import Mondo.Instrument.Identity
  ( IdentityPolicy,
    InstrumentId,
    identityPolicyText,
    instrumentIdText,
    parseInstrumentId,
  )
import Mondo.Instrument.Identity qualified as Domain
import Mondo.Instrument.ReadModel (InstrumentViewRow, queryInstrument)
import Mondo.Instrument.Title (InstrumentTitle, instrumentTitleText)
import Mondo.Postgres.Runner (runStore)
import Mondo.Receipt
import Mondo.Subject (Caller, callerOwner)

withReceipt ::
  AppConfig ->
  ReceiptKeyring ->
  ReceiptInput ->
  (ProblemCode -> response) ->
  IO outcome ->
  (outcome -> IO response) ->
  (ReceiptResult -> IO response) ->
  IO response
withReceipt config keys input reject acceptNew withoutReceipt recover =
  withReceiptOutcome config keys input reject acceptNew withoutReceipt (const recover)

withReceiptOutcome ::
  AppConfig ->
  ReceiptKeyring ->
  ReceiptInput ->
  (ProblemCode -> response) ->
  IO outcome ->
  (outcome -> IO response) ->
  (Maybe outcome -> ReceiptResult -> IO response) ->
  IO response
withReceiptOutcome config keys input reject acceptNew withoutReceipt recover = do
  known <- lookupCurrent
  case known of
    Right MissingReceipt -> do
      outcome <- acceptNew
      -- Recheck the winner even if the domain refused the local attempt
      -- without invoking the guarded callback.
      winning <- lookupCurrent
      respond (Just outcome) (withoutReceipt outcome) winning
    _ -> respond Nothing (pure (reject DependencyUnavailable)) known
  where
    lookupCurrent = runStore config.store (runTransaction (lookupReceipt keys input))
    respond attempt fallback = \case
      Right (MatchingReceipt result) -> recover attempt result
      Right MismatchedReceipt -> pure (reject RequestKeyConflict)
      Right MissingReceipt -> fallback
      _ -> pure (reject DependencyUnavailable)

acceptCreateInstrument ::
  AppConfig ->
  ReceiptKeyring ->
  NominalDiffTime ->
  Caller ->
  RequestKey ->
  InstrumentTitle ->
  IdentityPolicy ->
  IO (Either ProblemCode InstrumentViewRow)
acceptCreateInstrument config keys window caller key title policy
  | authorize caller Draft owner == Deny = pure (Left Forbidden)
  | otherwise = withReceipt config keys input Left acceptNew (pure . Left) render
  where
    owner = callerOwner caller
    input =
      ReceiptInput
        { actor = BearerActor caller,
          key,
          operation = "create-instrument",
          target = Nothing,
          values = [instrumentTitleText title, identityPolicyText policy]
        }

    acceptNew = do
      now <- getCurrentTime
      prepareCreate caller title policy now >>= \case
        Left _ -> pure InternalError
        Right prepared -> do
          let claim = do
                result <- claimReceipt keys window input prepared.commandId (instrumentIdText prepared.instrumentId)
                pure (case result of Claimed -> Right (); ExistingReceipt -> Left ())
          fallback <$> applyCreateInstrument config prepared claim

    fallback decision = case decision of
      CreationRefused Domain.IdentityPolicyNotSupported -> IdentityPolicyNotSupported
      CreationRefused Domain.InstrumentAlreadyExists -> InstrumentConflict
      _ -> DependencyUnavailable

    render result = case (parseInstrumentId result.resourceId, result.position) of
      (Right instrument, Just _) -> do
        lookedUp <- runStore config.store (queryInstrument config owner instrument result.position)
        pure $ case lookedUp of
          Right (Right (Just view)) -> Right view
          Right (Right Nothing) -> Left ViewPending
          Right (Left ReadModelWaitTimeout {}) -> Left ViewPending
          _ -> Left DependencyUnavailable
      _ -> pure (Left DependencyUnavailable)

lookupInstrument :: AppConfig -> Caller -> InstrumentId -> IO (Either ProblemCode InstrumentViewRow)
lookupInstrument config caller instrument = do
  let owner = callerOwner caller
  result <- runStore config.store (queryInstrument config owner instrument Nothing)
  pure $ case result of
    Right (Right (Just view)) -> Right view
    Right (Right Nothing) -> Left InstrumentNotFound
    _ -> Left DependencyUnavailable
