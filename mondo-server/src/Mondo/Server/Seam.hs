module Mondo.Server.Seam (acceptCreateInstrument, lookupInstrument) where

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
  | otherwise = do
      known <- lookupCurrent
      case known of
        Right MissingReceipt -> acceptNew
        _ -> respond known DependencyUnavailable
  where
    owner = callerOwner caller
    input =
      ReceiptInput
        { caller,
          key,
          operation = "create-instrument",
          target = Nothing,
          values = [instrumentTitleText title, identityPolicyText policy]
        }

    lookupCurrent = runStore config.store (runTransaction (lookupReceipt keys input))

    acceptNew = do
      now <- getCurrentTime
      prepareCreate caller title policy now >>= \case
        Left _ -> pure (Left InternalError)
        Right prepared -> do
          let claim = do
                result <- claimReceipt keys window input prepared.commandId (instrumentIdText prepared.instrumentId)
                pure (case result of Claimed -> Right (); ExistingReceipt -> Left ())
          decision <- applyCreateInstrument config prepared claim
          -- A competing request can commit while this command is being decided.
          -- Only the receipt that survived the append transaction can supply
          -- an accepted response, including after a lost HTTP response.
          winning <- lookupCurrent
          respond winning (fallback decision)

    fallback decision = case decision of
      CreationRefused Domain.IdentityPolicyNotSupported -> IdentityPolicyNotSupported
      CreationRefused Domain.InstrumentAlreadyExists -> InstrumentConflict
      _ -> DependencyUnavailable

    respond known whenMissing = case known of
      Right (MatchingReceipt result) -> case (parseInstrumentId result.resourceId, result.position) of
        (Right instrument, Just _) -> do
          lookedUp <- runStore config.store (queryInstrument config owner instrument result.position)
          pure $ case lookedUp of
            Right (Right (Just view)) -> Right view
            Right (Right Nothing) -> Left ViewPending
            Right (Left ReadModelWaitTimeout {}) -> Left ViewPending
            _ -> Left DependencyUnavailable
        _ -> pure (Left DependencyUnavailable)
      Right MismatchedReceipt -> pure (Left RequestKeyConflict)
      Right MissingReceipt -> pure (Left whenMissing)
      _ -> pure (Left DependencyUnavailable)

lookupInstrument :: AppConfig -> Caller -> InstrumentId -> IO (Either ProblemCode InstrumentViewRow)
lookupInstrument config caller instrument = do
  let owner = callerOwner caller
  result <- runStore config.store (queryInstrument config owner instrument Nothing)
  pure $ case result of
    Right (Right (Just view)) -> Right view
    Right (Right Nothing) -> Left InstrumentNotFound
    _ -> Left DependencyUnavailable
