module Mondo.Invitation.LinkHandler
  ( InvitationRuntime (..),
    issueLinkInvitation,
    ownerInvitationHandlers,
    linkHandlers,
    declineSubjectHandler,
    refusedOwnerInvitation,
    refusedLink,
  )
where

import Control.Monad.IO.Class (liftIO)
import Data.Text (Text)
import Data.Text qualified as Text
import Data.Time (NominalDiffTime, UTCTime, getCurrentTime)
import Data.Time.Format.ISO8601 (iso8601Show)
import Hasql.Transaction qualified as Tx
import Kiroku.Store.Transaction (runTransaction)
import Mondo.Api.Problem qualified as Problem
import Mondo.App.Config (AppConfig (..))
import Mondo.Authorization (Decision (Permit), Permission (Ask), authorize)
import Mondo.Instrument.Command (mintCommandId)
import Mondo.Instrument.Identity (InstrumentId, instrumentIdText, parseInstrumentId)
import Mondo.Instrument.Persistence (InstrumentAuthority (..), loadAuthority, loadAuthorityShared)
import Mondo.Invitation.Api qualified as Api
import Mondo.Invitation.Command
import Mondo.Invitation.Handler (admissionProblem, invitationResponse)
import Mondo.Invitation.Link
import Mondo.Invitation.Persistence
import Mondo.Invitation.Precondition
import Mondo.Invitation.Types (RecipientReference (..), deadlineTime, invitationDeadline)
import Mondo.Postgres.Runner (runStore)
import Mondo.Receipt
import Mondo.Server.Seam (withReceipt, withReceiptOutcome)
import Mondo.Subject (Caller (..))
import Numeric.Natural (Natural)
import Servant.Server (Handler)
import Servant.Server.Generic (AsServerT)

data InvitationRuntime = InvitationRuntime
  { config :: !AppConfig,
    keys :: !ReceiptKeyring,
    window :: !NominalDiffTime
  }

data MintedLink = MintedLink !CommandId !LinkToken

data LinkRefusal = RetryIssue | RefuseIssue !Problem.ProblemCode

issueLinkInvitation :: InvitationRuntime -> Caller -> Text -> Text -> Api.LinkInvitationRequest -> Handler (Problem.Result Api.LinkIssueResponse)
issueLinkInvitation runtime caller rawInstrument rawKey request =
  liftIO . fmap (either Problem.resultFor Problem.Success) $
    case (parseInstrumentId rawInstrument, parseRequestKey rawKey, parseRecipientReference request.recipientReference) of
      (Right instrument, Just key, Just recipient) -> do
        access <- readTransaction runtime (askInstrument caller instrument)
        case access of
          Left problem -> pure (Left problem)
          Right _ -> issue instrument key recipient
      _ -> pure (Left Problem.InvalidRequest)
  where
    issue instrument key recipient =
      withReceiptOutcome runtime.config runtime.keys input Left (attempt (4 :: Int)) (pure . withoutLinkReceipt) (recoverLink runtime caller input)
      where
        input =
          ReceiptInput
            (BearerActor caller)
            key
            "invite-link-holder"
            (Just (instrumentIdText instrument))
            [maybe "" id recipient.recipientText, timeText request.deadline, timeText request.expiresAt]
        lookupRecipient = case recipient.recipientText of
          Nothing -> pure Nothing
          Just reference -> findRecipientInvitation instrument reference

        attempt 0 = pure (Left Problem.DependencyUnavailable)
        attempt retries = do
          known <- readTransaction runtime $ do
            eligible <- loadIssuance caller instrument request.deadline
            case eligible of
              Left refusal -> pure (Left (issuanceProblem refusal))
              Right pinned -> do
                existing <- lookupRecipient
                now <- databaseNow
                pure (Right (pinned, existing, now))
          case known of
            Left problem -> pure (Left problem)
            Right (_, Just _, _) -> registerDuplicate
            Right (pinned@(_, availableDeadline), Nothing, now) ->
              case effectiveLinkExpiry runtime.config.settings now availableDeadline request.expiresAt of
                Nothing -> pure (Left Problem.DeadlineInvalid)
                Just expiry -> do
                  decision <- appendInitial pinned expiry
                  case decision of
                    Left RetryIssue -> attempt (retries - 1)
                    Left (RefuseIssue problem) -> pure (Left problem)
                    Right minted -> pure (Right (Just minted))

        registerDuplicate = do
          allocated <- mintCommandId
          case allocated of
            Left _ -> pure (Left Problem.InternalError)
            Right command -> readTransaction runtime $ do
              access <- loadIssuance caller instrument request.deadline
              case access of
                Left refusal -> pure (Left (issuanceProblem refusal))
                Right _ ->
                  lookupRecipient >>= \case
                    Nothing -> pure (Left Problem.DependencyUnavailable)
                    Just existing -> do
                      _ <- claimMember runtime input command (MemberReceipt existing.invitationId Existing Nothing)
                      pure (Right Nothing)

        appendInitial pinned@(live, deadline) expiry = do
          identifier <- mintInvitationId
          command <- mintCommandId
          token <- newLinkToken
          at <- getCurrentTime
          case (identifier, command) of
            (Right invitation, Right commandId) -> do
              let payload =
                    InviteLinkHolderData
                      invitation
                      instrument
                      live.currentRevision
                      live.identityPolicy
                      live.voluntary
                      recipient
                      (invitationDeadline deadline)
                      caller.subject
                      1
                      (linkDigest token)
                      expiry
                      commandId
                      at
                  guard = do
                    current <- checkIssuance caller instrument request.deadline pinned
                    case current of
                      Left AdmissionChanged -> pure (Left RetryIssue)
                      Left refusal -> pure (Left (RefuseIssue (issuanceProblem refusal)))
                      Right () -> do
                        duplicate <- lookupRecipient
                        liveTime <- databaseNow
                        if maybe False (const True) duplicate
                          then pure (Left RetryIssue)
                          else
                            if expiry <= liveTime
                              then pure (Left (RefuseIssue Problem.DeadlineInvalid))
                              else claimMember runtime input commandId (MemberReceipt invitation Created (Just 1))
              outcome <- runInvitationCommand runtime.config (InviteLinkHolder payload) guard
              pure (mintedFor commandId token outcome)
            _ -> pure (Left (RefuseIssue Problem.InternalError))

ownerInvitationHandlers :: InvitationRuntime -> Caller -> Text -> Api.OwnerInvitationApi (AsServerT Handler)
ownerInvitationHandlers runtime caller rawInvitation =
  Api.OwnerInvitationApi
    { replaceLink = \rawKey request -> invoke rawKey (\invitation key -> replace runtime caller invitation key request.expiresAt),
      revokeLink = \number rawKey -> invoke rawKey (\invitation key -> mutateOwner runtime caller invitation key (DropLink number)),
      revokeInvitation = \rawKey -> invoke rawKey (\invitation key -> mutateOwner runtime caller invitation key WithdrawInvitation),
      extendDeadline = \rawKey request -> invoke rawKey (\invitation key -> mutateOwner runtime caller invitation key (LaterDeadline request.deadline))
    }
  where
    invoke :: Text -> (InvitationId -> RequestKey -> IO (Either Problem.ProblemCode a)) -> Handler (Problem.Result a)
    invoke rawKey action = case (parseInvitationId rawInvitation, parseRequestKey rawKey) of
      (Right invitation, Just key) -> liftIO (either Problem.resultFor Problem.Success <$> action invitation key)
      _ -> pure (Problem.resultFor Problem.InvalidRequest)

replace :: InvitationRuntime -> Caller -> InvitationId -> RequestKey -> Maybe UTCTime -> IO (Either Problem.ProblemCode Api.LinkIssueResponse)
replace runtime caller invitation key requested = do
  authorized <- readTransaction runtime (askInvitation caller findInvitation invitation)
  case authorized of
    Left problem -> pure (Left problem)
    Right row
      | row.voluntary || row.lastLinkNumber == 0 -> pure (Left Problem.LinkReplacementUnavailable)
      | otherwise ->
          withReceiptOutcome runtime.config runtime.keys input Left (attempt (4 :: Int)) (pure . withoutLinkReceipt) (recoverLink runtime caller input)
  where
    input = ReceiptInput (BearerActor caller) key "replace-invitation-link" (Just (invitationIdText invitation)) [timeText requested]

    attempt 0 = pure (Left Problem.DependencyUnavailable)
    attempt retries = do
      loaded <- readTransaction runtime $ do
        selected <- askInvitation caller findInvitation invitation
        case selected of
          Left problem -> pure (Left problem)
          Right row -> do
            eligibility <- checkOutstanding row
            now <- databaseNow
            pure $ case eligibility of
              Right _ -> Right (row, now)
              Left refusal -> Left (admissionProblem refusal)
      case loaded of
        Left problem -> pure (Left problem)
        Right (row, now) -> case effectiveLinkExpiry runtime.config.settings now row.deadline requested of
          Nothing -> pure (Left Problem.DeadlineInvalid)
          Just expiry -> do
            cmd <- mintCommandId
            token <- newLinkToken
            case cmd of
              Left _ -> pure (Left Problem.InternalError)
              Right identifier -> do
                let number = row.lastLinkNumber + 1
                    command = IssueLink (IssueLinkData invitation number (linkDigest token) expiry caller.subject identifier now)
                    guard = do
                      actual <- askInvitation caller lockInvitation invitation
                      case actual of
                        Left problem -> pure (Left (RefuseIssue problem))
                        Right current -> do
                          valid <- checkOutstanding current
                          currentTime <- databaseNow
                          case valid of
                            Left refusal -> pure (Left (RefuseIssue (admissionProblem refusal)))
                            Right _
                              | current.lastLinkNumber + 1 /= number || current.deadline /= row.deadline -> pure (Left RetryIssue)
                              | expiry <= currentTime -> pure (Left (RefuseIssue Problem.DeadlineInvalid))
                              | otherwise -> claimMember runtime input identifier (MemberReceipt invitation Created (Just number))
                outcome <- runInvitationCommand runtime.config command guard
                case mintedFor identifier token outcome of
                  Left RetryIssue -> attempt (retries - 1)
                  Left (RefuseIssue problem) -> pure (Left problem)
                  Right minted -> pure (Right (Just minted))

mintedFor :: CommandId -> LinkToken -> InvitationDecision LinkRefusal -> Either LinkRefusal MintedLink
mintedFor identifier token = \case
  InvitationAccepted -> Right (MintedLink identifier token)
  InvitationGuardRefused refusal -> Left refusal
  InvitationRefused InvalidLinkSequence -> Left RetryIssue
  InvitationRefused InvitationEnded -> Left (RefuseIssue Problem.InvitationEnded)
  _ -> Left (RefuseIssue Problem.DependencyUnavailable)

withoutLinkReceipt :: Either Problem.ProblemCode (Maybe MintedLink) -> Either Problem.ProblemCode a
withoutLinkReceipt = either Left (const (Left Problem.DependencyUnavailable))

recoverLink :: InvitationRuntime -> Caller -> ReceiptInput -> Maybe (Either Problem.ProblemCode (Maybe MintedLink)) -> ReceiptResult -> IO (Either Problem.ProblemCode Api.LinkIssueResponse)
recoverLink runtime caller input attempt receipt = readTransaction runtime $ do
  live <- lookupReceiptLocked runtime.keys input
  case live of
    MatchingReceipt repeated | repeated.commandId == receipt.commandId -> do
      member <- lookupMember receipt.commandId 0
      case member of
        Nothing -> pure (Left Problem.DependencyUnavailable)
        Just saved -> do
          rowResult <- askInvitation caller findInvitation saved.invitationId
          case rowResult of
            Left refusal -> pure (Left refusal)
            Right row -> do
              let invitation = invitationResponse (not row.voluntary) row
              case saved.linkNumber of
                Nothing -> pure (Right (Api.LinkIssueResponse invitation Nothing))
                Just number -> do
                  expiry <- linkExpiry row.invitationId number
                  rawToken <- case attempt of
                    Just (Right (Just (MintedLink command token))) | command == receipt.commandId -> do
                      checked <- checkLink (ResolvedLink row number (linkDigest token))
                      pure (linkTokenText token <$ checked)
                    _ -> pure Nothing
                  pure $ maybe (Left Problem.DependencyUnavailable) (Right . Api.LinkIssueResponse invitation . Just . Api.LinkCredential number rawToken) expiry
    _ -> pure (Left Problem.DependencyUnavailable)

claimMember :: InvitationRuntime -> ReceiptInput -> CommandId -> MemberReceipt -> Tx.Transaction (Either LinkRefusal ())
claimMember runtime input identifier member = do
  claimed <- claimReceipt runtime.keys runtime.window input identifier (invitationIdText member.invitationId)
  case claimed of
    ExistingReceipt -> pure (Left (RefuseIssue Problem.RequestKeyConflict))
    Claimed -> do
      recordMember identifier 0 member
      pure (Right ())

askInstrument :: Caller -> InstrumentId -> Tx.Transaction (Either Problem.ProblemCode InstrumentAuthority)
askInstrument caller instrument = do
  row <- loadAuthority instrument
  pure $ case row of
    Just live | authorize caller Ask live.owner == Permit -> Right live
    _ -> Left Problem.InstrumentNotFound

askInvitation :: Caller -> (InvitationId -> Tx.Transaction (Maybe InvitationRow)) -> InvitationId -> Tx.Transaction (Either Problem.ProblemCode InvitationRow)
askInvitation caller findRow invitation = do
  row <- findRow invitation
  case row of
    Nothing -> pure (Left Problem.InvitationNotFound)
    Just found -> do
      owner <- loadAuthorityShared found.instrumentId
      pure $ case owner of
        Just live | authorize caller Ask live.owner == Permit -> Right found
        _ -> Left Problem.InvitationNotFound

readTransaction :: InvitationRuntime -> Tx.Transaction (Either Problem.ProblemCode a) -> IO (Either Problem.ProblemCode a)
readTransaction runtime action =
  either (const (Left Problem.DependencyUnavailable)) id <$> runStore runtime.config.store (runTransaction action)

issuanceProblem :: InvitationAdmission -> Problem.ProblemCode
issuanceProblem AdmissionNotFound = Problem.InstrumentNotFound
issuanceProblem refusal = admissionProblem refusal

timeText :: Maybe UTCTime -> Text
timeText = maybe "" (Text.pack . iso8601Show)

data OwnerMutation = DropLink !Natural | WithdrawInvitation | LaterDeadline !UTCTime

mutateOwner :: InvitationRuntime -> Caller -> InvitationId -> RequestKey -> OwnerMutation -> IO (Either Problem.ProblemCode Api.InvitationAck)
mutateOwner runtime caller invitation key action = do
  visible <- readTransaction runtime (askInvitation caller findInvitation invitation)
  case visible of
    Left problem -> pure (Left problem)
    Right _ -> withReceipt runtime.config runtime.keys input Left attempt (pure . afterAttempt) (const recover)
  where
    input = ReceiptInput (BearerActor caller) key operation (Just (invitationIdText invitation)) values
    (operation, values) = case action of
      DropLink number -> ("revoke-invitation-link", [Text.pack (show number)])
      WithdrawInvitation -> ("revoke-invitation", [])
      LaterDeadline at -> ("extend-invitation-deadline", [timeText (Just at)])

    recover = readTransaction runtime (fmap acknowledgement <$> askInvitation caller findInvitation invitation)
    acknowledgement row = Api.InvitationAck (invitationIdText row.invitationId)

    afterAttempt = \case
      Left problem -> Left problem
      Right () -> Left Problem.DependencyUnavailable

    attempt = do
      cmd <- mintCommandId
      at <- getCurrentTime
      case cmd of
        Left _ -> pure (Left Problem.InternalError)
        Right identifier -> do
          let command = case action of
                DropLink number -> RevokeLink (RevokeLinkData invitation number caller.subject identifier at)
                WithdrawInvitation -> RevokeInvitation (RevokeInvitationData invitation caller.subject identifier at)
                LaterDeadline instant -> ExtendDeadline (ExtendDeadlineData invitation (invitationDeadline (Just instant)) caller.subject identifier at)
              guard = do
                row <- askInvitation caller lockInvitation invitation
                case row of
                  Left problem -> pure (Left problem)
                  Right checked -> do
                    decision <- canMutate checked action
                    case decision of
                      Left problem -> pure (Left problem)
                      Right () -> saveAck identifier
          outcome <- runInvitationCommand runtime.config command guard
          case outcome of
            InvitationAccepted -> pure (Right ())
            InvitationNoChange _ -> recordSilent identifier Nothing
            InvitationRefused InvalidInvitationDeadline -> recordSilent identifier (Just Problem.DeadlineInvalid)
            InvitationRefused InvitationEnded -> recordSilent identifier (Just Problem.InvitationEnded)
            InvitationGuardRefused problem -> recordSilent identifier (Just problem)
            _ -> pure (Left Problem.DependencyUnavailable)

    saveAck identifier =
      either (Left . linkRefusalProblem) Right
        <$> claimMember runtime input identifier (MemberReceipt invitation Existing Nothing)

    recordSilent identifier problem = readTransaction runtime $ do
      live <- askInvitation caller lockInvitation invitation
      case live of
        Left refusal -> pure (Left refusal)
        Right row -> case problem of
          Just refusal | not row.voluntary || refusal == Problem.RequestKeyConflict -> pure (Left refusal)
          _ -> saveAck identifier

    canMutate row = \case
      DropLink _ -> pure (Right ())
      WithdrawInvitation -> fmap (either (Left . admissionProblem) (const (Right ()))) (checkOutstanding row)
      LaterDeadline proposed -> do
        eligible <- checkOutstanding row
        pure $ do
          _ <- either (Left . admissionProblem) Right eligible
          let normalized = deadlineTime (invitationDeadline (Just proposed))
          if maybe False (\old -> maybe False (> old) normalized) row.deadline then Right () else Left Problem.DeadlineInvalid

linkRefusalProblem :: LinkRefusal -> Problem.ProblemCode
linkRefusalProblem RetryIssue = Problem.DependencyUnavailable
linkRefusalProblem (RefuseIssue problem) = problem

declineSubjectHandler :: InvitationRuntime -> Caller -> Text -> Text -> Handler (Problem.Result Api.InvitationAck)
declineSubjectHandler runtime caller rawInvitation rawKey = case (parseInvitationId rawInvitation, parseRequestKey rawKey) of
  (Right invitation, Just key) -> do
    let access lookupRow =
          lookupRow invitation >>= \case
            Just row | row.subject == Just caller.subject && row.subjectKind == Just caller.kind -> pure (Right row)
            _ -> pure (Left Problem.InvitationNotFound)
        input = ReceiptInput (BearerActor caller) key "decline-subject-invitation" (Just (invitationIdText invitation)) []
    liftIO (either Problem.resultFor Problem.Success <$> decline runtime input (access findInvitation) (access lockInvitation) False)
  _ -> pure (Problem.resultFor Problem.InvalidRequest)

linkHandlers :: InvitationRuntime -> Api.LinkApi (AsServerT Handler)
linkHandlers runtime =
  Api.LinkApi
    { getLinkInvitation = \header ->
        liftIO . fmap (either Problem.resultFor Problem.Success) $
          checkHeader header $ \credential ->
            readTransaction runtime $ do
              live <- checkLink credential
              case live of
                Nothing -> pure (Left Problem.LinkNotFound)
                Just row -> do
                  title <- invitationInstrumentTitle row.instrumentId
                  pure (maybe (Left Problem.DependencyUnavailable) (Right . Api.LinkInvitationResponse (invitationResponse True row)) title),
      declineLink = \header rawKey ->
        liftIO . fmap (either Problem.resultFor Problem.Success) $
          checkHeader header $ \credential ->
            case rawKey >>= parseRequestKey of
              Nothing -> pure (Left Problem.InvalidRequest)
              Just key ->
                let invitation = credential.invitation.invitationId
                    input = ReceiptInput (LinkActor invitation) key "decline-link-invitation" (Just (invitationIdText invitation)) []
                    access = maybe (Left Problem.LinkNotFound) Right <$> checkLink credential
                 in decline runtime input access access True
    }
  where
    checkHeader :: Maybe Api.MondoLink -> (ResolvedLink -> IO (Either Problem.ProblemCode a)) -> IO (Either Problem.ProblemCode a)
    checkHeader header authorized = case header >>= parseLinkToken . (.credentialBytes) of
      Nothing -> pure (Left Problem.LinkNotFound)
      Just token -> do
        found <- readTransaction runtime $ do
          identity <- resolveLink token
          case identity of
            Nothing -> pure (Left Problem.LinkNotFound)
            Just credential -> do
              valid <- checkLink credential
              pure (maybe (Left Problem.LinkNotFound) (const (Right credential)) valid)
        either (pure . Left) authorized found

decline ::
  InvitationRuntime ->
  ReceiptInput ->
  Tx.Transaction (Either Problem.ProblemCode InvitationRow) ->
  Tx.Transaction (Either Problem.ProblemCode InvitationRow) ->
  Bool ->
  IO (Either Problem.ProblemCode Api.InvitationAck)
decline runtime input access lockAccess isLink = do
  authorized <- readTransaction runtime access
  case authorized of
    Left problem -> pure (Left problem)
    Right row ->
      let invitation = row.invitationId
          answer = Api.InvitationAck (invitationIdText invitation)
          save identifier = either (Left . linkRefusalProblem) Right <$> claimMember runtime input identifier (MemberReceipt invitation Existing Nothing)
          recover _ = readTransaction runtime (fmap (const answer) <$> access)
          attempt = do
            cmd <- mintCommandId
            at <- getCurrentTime
            case cmd of
              Left _ -> pure (Left Problem.InternalError)
              Right identifier -> do
                let guard = do
                      live <- lockAccess
                      case live of
                        Left problem -> pure (Left problem)
                        Right actual -> do
                          eligible <- checkOutstanding actual
                          either (pure . Left . admissionProblem) (const (save identifier)) eligible
                    command = DeclineInvitation (DeclineInvitationData invitation identifier at)
                outcome <- runInvitationCommand runtime.config command guard
                case outcome of
                  InvitationAccepted -> pure (Right answer)
                  InvitationGuardRefused problem -> pure (Left problem)
                  InvitationNoChange _
                    | not isLink -> readTransaction runtime $ do
                        live <- lockAccess
                        case live of
                          Left problem -> pure (Left problem)
                          Right current
                            | current.state == Declined -> fmap (fmap (const answer)) (save identifier)
                            | otherwise -> pure (Left Problem.InvitationEnded)
                  _ | isLink -> pure (Left Problem.LinkNotFound)
                  _ -> pure (Left Problem.DependencyUnavailable)
       in if isLink
            -- A successful decline invalidates the credential. A concurrent
            -- or later request must authenticate again before receipt access.
            then
              withReceiptOutcome
                runtime.config
                runtime.keys
                input
                Left
                attempt
                pure
                (\own receipt -> case own of Just (Right result) -> pure (Right result); _ -> recover receipt)
            else withReceipt runtime.config runtime.keys input Left attempt pure recover

refusedOwnerInvitation :: Problem.ProblemCode -> Api.OwnerInvitationApi (AsServerT Handler)
refusedOwnerInvitation problem =
  Api.OwnerInvitationApi
    { replaceLink = \_ _ -> pure (Problem.resultFor problem),
      revokeLink = \_ _ -> pure (Problem.resultFor problem),
      revokeInvitation = \_ -> pure (Problem.resultFor problem),
      extendDeadline = \_ _ -> pure (Problem.resultFor problem)
    }

refusedLink :: Api.LinkApi (AsServerT Handler)
refusedLink =
  Api.LinkApi
    { getLinkInvitation = \_ -> pure (Problem.resultFor Problem.LinkNotFound),
      declineLink = \_ _ -> pure (Problem.resultFor Problem.LinkNotFound)
    }
