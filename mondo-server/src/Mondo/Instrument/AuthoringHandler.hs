module Mondo.Instrument.AuthoringHandler (authoringHandlers, refusedAuthoring) where

import Control.Monad.IO.Class (liftIO)
import Data.Aeson (ToJSON, Value, encode, fromJSON, toJSON)
import Data.Aeson qualified as Aeson
import Data.ByteString.Lazy qualified as Lazy
import Data.KindID.V7 qualified as KindId
import Data.List.NonEmpty qualified as NonEmpty
import Data.Text (Text)
import Data.Text qualified as Text
import Data.Text.Encoding qualified as Text
import Data.Time (NominalDiffTime)
import Hasql.Transaction qualified as Tx
import Kiroku.Store.Transaction (runTransaction)
import Mondo.Api.Problem (ProblemCode (..), ProblemItem (..), Result (..), problemFor, resultFor, resultWithProblems)
import Mondo.App.Config (AppConfig (..))
import Mondo.App.Settings (Settings (..))
import Mondo.Authorization (Permission (..))
import Mondo.Instrument.Authoring
import Mondo.Instrument.AuthoringApi
import Mondo.Instrument.Definition qualified as Domain
import Mondo.Instrument.Identity (InstrumentId, identityPolicyText, instrumentIdText, parseIdentityPolicy, parseInstrumentId)
import Mondo.Instrument.Identity qualified as Domain
import Mondo.Instrument.Persistence qualified as Store
import Mondo.Instrument.Schedule (InstrumentDeadline (..))
import Mondo.Postgres.Runner (runStore)
import Mondo.Receipt
import Mondo.Server.Seam (withReceipt)
import Mondo.Subject (Caller, subjectRefText)
import Numeric.Natural (Natural)
import Relay.Pagination (Direction (..), PageRequest (..))
import Relay.Pagination.Servant (RelayPageError (..))
import Servant.Server (Handler)
import Servant.Server.Generic (AsServerT)
import Text.Read (readMaybe)

refusedAuthoring :: ProblemCode -> AuthoringApi (AsServerT Handler)
refusedAuthoring code =
  AuthoringApi
    { replaceDraft = \_ _ -> pure (resultFor code),
      getDraft = pure (resultFor code),
      publishRevision = \_ _ -> pure (resultFor code),
      getRevision = \_ -> pure (resultFor code),
      listRevisions = \_ -> pure (RevisionPageMissing (problemFor InstrumentNotFound)),
      changeSettings = \_ _ -> pure (resultFor code),
      changePolicy = \_ _ -> pure (resultFor code),
      openInstrument = \_ _ -> pure (resultFor code),
      changeDeadline = \_ _ -> pure (resultFor code),
      closeInstrument = \_ -> pure (resultFor code)
    }

authoringHandlers :: AppConfig -> ReceiptKeyring -> NominalDiffTime -> Caller -> Text -> AuthoringApi (AsServerT Handler)
authoringHandlers config keys window caller rawInstrument =
  either (const (refusedAuthoring InvalidRequest)) routes (parseInstrumentId rawInstrument)
  where
    routes instrument =
      AuthoringApi
        { replaceDraft = \key request -> liftIO $ do
            parsed <- traverse parseQuestion request.questions
            case sequence parsed of
              Left failure -> pure (resultFor failure)
              Right questions ->
                let definition = Domain.Definition questions request.consentText
                 in mutate instrument Draft "replace-draft" key (draftFingerprint request questions) (SaveDraft definition) (renderDraft instrument),
          getDraft = liftIO $
            withAuthority instrument Draft $
              \authority -> renderDraft instrument (AcceptedDraft authority.currentDraft),
          publishRevision = \key request ->
            liftIO $
              mutate
                instrument
                Publish
                "publish-revision"
                key
                [jsonText request]
                (PublishDraft request.draftSequence request.expectedCurrentRevision)
                (renderRevision instrument),
          getRevision = \number ->
            liftIO $ withAuthority instrument Draft $ \_ -> renderRevision instrument (AcceptedRevision number),
          listRevisions = liftIO . renderRevisionPage instrument,
          changeSettings = \key request ->
            let groupSize = maybe 1 id request.minimumGroupSize
             in liftIO $
                  mutate
                    instrument
                    Ask
                    "change-settings"
                    key
                    [jsonText request.voluntary, jsonText groupSize, jsonText request.retentionDays]
                    (ConfigureInstrument request.voluntary groupSize request.retentionDays)
                    (renderAuthority instrument),
          changePolicy = \key request ->
            case parseIdentityPolicy request.identityPolicy of
              Nothing -> pure (resultFor InvalidRequest)
              Just policy ->
                liftIO $
                  mutate
                    instrument
                    Ask
                    "change-identity-policy"
                    key
                    [identityPolicyText policy]
                    (SetIdentityPolicy policy)
                    (renderAuthority instrument),
          openInstrument = \key request ->
            liftIO $
              mutate
                instrument
                Ask
                "open-instrument"
                key
                [jsonText request.deadline]
                (BeginInstrument (InstrumentDeadline request.deadline))
                (renderAuthority instrument),
          changeDeadline = \key request ->
            liftIO $
              mutate
                instrument
                Ask
                "set-deadline"
                key
                [jsonText request.deadline]
                (ChangeDefaultDeadline (InstrumentDeadline request.deadline))
                (renderAuthority instrument),
          closeInstrument = \key ->
            liftIO $ mutate instrument Ask "close-instrument" key [] EndInstrument (renderAuthority instrument)
        }

    withAuthority :: InstrumentId -> Permission -> (Store.InstrumentAuthority -> IO (Result response)) -> IO (Result response)
    withAuthority instrument permission action =
      loadOwnedAuthority config caller permission instrument >>= either (pure . failureResult) action

    mutate :: InstrumentId -> Permission -> Text -> Text -> [Text] -> AuthoringRequest -> (AcceptedResource -> IO (Result response)) -> IO (Result response)
    mutate instrument permission operation rawKey values request render =
      case parseRequestKey rawKey of
        Nothing -> pure (resultFor InvalidRequest)
        Just key ->
          withAuthority instrument permission $ \_ -> do
            let input = ReceiptInput (BearerActor caller) key operation (Just (instrumentIdText instrument)) values
                claim cmd resource = do
                  result <- claimReceipt keys window input cmd (resourceText resource)
                  pure (case result of Claimed -> Right (); ExistingReceipt -> Left MatchingKeyClaimed)
                recover receipt
                  | Just _ <- receipt.position,
                    Just resource <- parseResource receipt.resourceId =
                      render resource
                  | otherwise = pure (resultFor DependencyUnavailable)
            withReceipt config keys input resultFor (runAuthoring config caller instrument request claim) (either (pure . failureResult) render) recover

    renderDraft instrument (AcceptedDraft sequenceNumber) =
      withAuthority instrument Draft $ \authority ->
        renderRow (Store.loadDraft instrument sequenceNumber) $ \draft ->
          DraftResponse
            draft.sequenceNumber
            (JsonObject (toJSON draft.definition))
            (map problemItem (either NonEmpty.toList (const []) (Domain.validateDefinition config.settings.limits authority.identityPolicy draft.definition)))
            (subjectRefText draft.drafter)
    renderDraft _ _ = pure (resultFor DependencyUnavailable)

    renderRevision instrument (AcceptedRevision number) =
      renderRow (Store.loadRevision instrument number) revisionResponse
    renderRevision _ _ = pure (resultFor DependencyUnavailable)

    renderRevisionPage instrument page = do
      authority <- loadOwnedAuthority config caller Draft instrument
      case authority of
        Left AuthoringNotFound -> pure (RevisionPageMissing (problemFor InstrumentNotFound))
        Left _ -> pure (RevisionPageUnavailable (problemFor DependencyUnavailable))
        Right _ -> case Store.revisionPage instrument page of
          Left _ ->
            let parameter = case page.direction of Forward -> "after"; Backward -> "before"
             in pure (RevisionPageBadRequest (RelayPageError "invalid_cursor" "Cursor does not match revision ordering." False (Just parameter)))
          Right query -> do
            result <- runStore config.store (runTransaction query)
            pure $ either (const (RevisionPageUnavailable (problemFor DependencyUnavailable))) (RevisionPageOk . fmap revisionResponse) result

    renderAuthority instrument AcceptedInstrument =
      withAuthority instrument Ask $ \row ->
        pure $
          Success (AuthorityResponse row.state row.currentRevision (identityPolicyText row.identityPolicy) row.voluntary row.minimumGroupSize row.retentionDays row.deadline)
    renderAuthority _ _ = pure (resultFor DependencyUnavailable)

    renderRow :: Tx.Transaction (Maybe row) -> (row -> response) -> IO (Result response)
    renderRow query shape = do
      result <- runStore config.store (runTransaction query)
      pure $ case result of
        Right (Just row) -> Success (shape row)
        Right Nothing -> resultFor InstrumentNotFound
        Left _ -> resultFor DependencyUnavailable

parseQuestion :: DraftQuestion -> IO (Either ProblemCode Domain.Question)
parseQuestion input = do
  identifier <- case input.id of
    Just given -> pure (Domain.parseQuestionId given)
    Nothing -> Domain.parseQuestionId . KindId.toText <$> KindId.genKindID @"question"
  pure $
    Domain.Question
      <$> either (const (Left InvalidRequest)) Right identifier
      <*> pure input.prompt
      <*> parseValue input.domain.value
      <*> pure input.required
      <*> traverse (parseValue . (.value)) input.rule

parseValue :: (Aeson.FromJSON a) => Value -> Either ProblemCode a
parseValue value = case fromJSON value of
  Aeson.Error _ -> Left InvalidRequest
  Aeson.Success parsed -> Right parsed

draftFingerprint :: DraftRequest -> [Domain.Question] -> [Text]
draftFingerprint input parsed =
  input.consentText : concat (zipWith canonical input.questions parsed)
  where
    canonical raw question =
      [ maybe "unassigned" ("id:" <>) raw.id,
        question.prompt,
        jsonText question.domain,
        jsonText question.required,
        jsonText question.rule
      ]

jsonText :: (ToJSON a) => a -> Text
jsonText = Text.decodeUtf8 . Lazy.toStrict . encode

resourceText :: AcceptedResource -> Text
resourceText = \case
  AcceptedInstrument -> "instrument"
  AcceptedDraft sequenceNumber -> "draft:" <> renderNumber sequenceNumber
  AcceptedRevision number -> "revision:" <> renderNumber number
  where
    renderNumber :: Natural -> Text
    renderNumber = Text.pack . show

parseResource :: Text -> Maybe AcceptedResource
parseResource value = case Text.splitOn ":" value of
  ["instrument"] -> Just AcceptedInstrument
  ["draft", sequenceNumber] -> AcceptedDraft <$> readMaybe (Text.unpack sequenceNumber)
  ["revision", number] -> AcceptedRevision <$> readMaybe (Text.unpack number)
  _ -> Nothing

failureResult :: AuthoringError -> Result a
failureResult = \case
  AuthoringNotFound -> resultFor InstrumentNotFound
  HumanPublisherRequired -> resultFor PublishRequiresPerson
  InvalidDefinition errors ->
    let code = if any (\problem -> problem.code == "question_domain_changed") errors then QuestionDomainChanged else DefinitionInvalid
     in resultWithProblems code (Just (map problemItem errors))
  InvalidDeadline -> resultFor DeadlineInvalid
  InvalidAuthoringValue -> resultFor InvalidRequest
  MatchingKeyClaimed -> resultFor DependencyUnavailable
  AuthoringUnavailable -> resultFor DependencyUnavailable
  RejectedByInstrument reason -> resultFor $ case reason of
    Domain.InstrumentNotFound -> InstrumentNotFound
    Domain.InstrumentAlreadyExists -> InstrumentConflict
    Domain.InstrumentAlreadyClosed -> InstrumentClosed
    Domain.InstrumentNotOpen -> InstrumentNotOpen
    Domain.IdentityPolicyNotSupported -> IdentityPolicyNotSupported
    Domain.IdentityPolicyFixed -> IdentityPolicyFixed
    Domain.SettingsFixed -> SettingsFixed
    Domain.PublishRequiresPerson -> PublishRequiresPerson
    Domain.RevisionConflict -> RevisionConflict
    Domain.DraftChanged -> DraftChanged
    Domain.DraftRequired -> DraftRequired
    Domain.NoPublishedRevision -> NoPublishedRevision
    Domain.RetentionPeriodRequired -> RetentionPeriodRequired
    Domain.InvalidSettings -> InvalidRequest

problemItem :: Domain.DefinitionProblem -> ProblemItem
problemItem problem = ProblemItem (Domain.questionIdText <$> problem.questionId) problem.code

revisionResponse :: Store.RevisionRow -> RevisionResponse
revisionResponse revision =
  RevisionResponse revision.number (JsonObject (toJSON revision.definition)) revision.draftSequence (subjectRefText revision.publishedBy) revision.publishedAt
