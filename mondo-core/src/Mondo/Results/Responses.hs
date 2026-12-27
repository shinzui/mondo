module Mondo.Results.Responses
  ( AttributedResponse (..),
    ResponsePage (..),
    instrumentResponses,
    responseResult,
  )
where

import Data.Aeson (FromJSON, Result (..), fromJSON)
import Data.Functor.Contravariant ((>$<))
import Data.List.NonEmpty (NonEmpty (..))
import Data.Map.Strict (Map)
import Data.Text (Text)
import Data.Time (UTCTime)
import Hasql.Decoders qualified as Decode
import Hasql.DynamicStatements.Snippet (Snippet)
import Hasql.DynamicStatements.Snippet qualified as Snippet
import Hasql.Encoders qualified as Encode
import Hasql.Statement (preparable)
import Hasql.Transaction qualified as Tx
import Mondo.App.Config (AppConfig)
import Mondo.Instrument.Definition (Definition)
import Mondo.Instrument.Identity (InstrumentId, instrumentIdText, parseInstrumentId)
import Mondo.Instrument.Persistence (InstrumentAuthority (..))
import Mondo.Response.Answer (Answer)
import Mondo.Response.Identity (ResponseId, parseResponseId, responseIdText)
import Mondo.Response.Path (Path)
import Mondo.Results.Policy (allowsGroup)
import Mondo.Results.Reader
import Mondo.Subject (Caller)
import Numeric.Natural (Natural)
import Relay.Pagination (Connection, PageRequest (..))
import Relay.Pagination.Hasql

data AttributedResponse = AttributedResponse
  { responseId :: !ResponseId,
    instrumentId :: !InstrumentId,
    revision :: !Natural,
    respondentKind :: !Text,
    subject :: !(Maybe Text),
    recipientReference :: !(Maybe Text),
    collectionMode :: !Text,
    runReference :: !(Maybe Text),
    submittedAt :: !UTCTime,
    definition :: !Definition,
    path :: !Path,
    answers :: !(Map Text Answer)
  }
  deriving stock (Eq)

data ResponsePage = ResponsePage
  { revision :: !Natural,
    throughPosition :: !(Maybe Natural),
    withheld :: !Bool,
    responses :: !(Connection AttributedResponse)
  }
  deriving stock (Eq)

instrumentResponses :: AppConfig -> Caller -> InstrumentId -> Maybe Natural -> PageRequest -> IO (Either ResultsError ResponsePage)
instrumentResponses config caller instrument explicit page =
  readSnapshot config ("invitation_authority" : responseGroups) $
    instrumentReader caller instrument $ \authority disclosure -> do
      let revision = maybe authority.currentRevision id explicit
          visible = submittedResponses instrument (Just revision)
          scope = "responses/" <> instrumentIdText instrument <> "/" <> revisionText (Just revision)
      case (page.cursor, explicit) of
        (Just _, Nothing) -> pure (Left ContinuationRevisionRequired)
        _ ->
          reportedRevision instrument (Just revision) >>= \case
            Left failure -> pure (Left failure)
            Right _ -> do
              count <- submittedCount visible
              position <- responsePosition
              let withheld = not (allowsGroup disclosure count)
                  base = responseRows visible (if withheld then " WHERE false" else mempty)
                  order = SortSpec (KeyColumn "submitted_at" Desc (.submittedAt) timestamptzKey :| [KeyColumn "response_id" Desc (responseIdText . (.responseId)) textKey])
              fmap (ResponsePage revision position withheld) <$> scopedPage scope order page base responseRow

responseResult :: AppConfig -> Caller -> ResponseId -> IO (Either ResultsError (Maybe Natural, AttributedResponse))
responseResult config caller response =
  readSnapshot config ("invitation_authority" : responseGroups) $ do
    let responseKey = responseIdText response
    known <-
      Tx.statement response $
        preparable
          "SELECT instrument_id FROM mondo.response_identity WHERE response_id=$1 UNION ALL SELECT instrument_id FROM mondo.response_state WHERE response_id=$1 AND visitor LIMIT 1"
          (responseIdText >$< Encode.param (Encode.nonNullable Encode.text))
          (Decode.rowMaybe (requiredColumn (Decode.refine parseInstrumentId Decode.text)))
    case known of
      Nothing -> pure (Left MissingResponse)
      Just instrument -> do
        result <- instrumentReader caller instrument $ \_ _ -> do
          position <- responsePosition
          let scope = submittedResponses instrument Nothing <> " AND projected.response_id=" <> Snippet.param responseKey
          document <- Tx.statement () (Snippet.toStatement (responseRows scope mempty) (Decode.rowMaybe responseRow))
          pure (maybe (Left MissingResponse) (Right . (position,)) document)
        pure $ case result of
          Left MissingInstrument -> Left MissingResponse
          _ -> result

responseRows :: Snippet -> Snippet -> Snippet
responseRows scope predicate =
  "SELECT scoped.response_id,scoped.instrument_id,scoped.revision,scoped.respondent_kind,scoped.subject_ref,"
    <> " CASE WHEN scoped.respondent_kind='link-holder' AND invitation.identity_policy='attributed' THEN invitation.recipient_ref END AS recipient_ref,"
    <> " scoped.collection_mode,scoped.run_reference,scoped.submitted_at,revision.definition,scoped.submitted_path,"
    <> " coalesce((SELECT jsonb_object_agg(answer.question_id,answer.answer)"
    <> " FROM mondo.response_answers answer WHERE answer.response_id=scoped.response_id),'{}'::jsonb) AS answers"
    <> " FROM ("
    <> scope
    <> ") scoped JOIN mondo.revisions revision"
    <> " ON (revision.instrument_id,revision.number)=(scoped.instrument_id,scoped.revision)"
    <> " LEFT JOIN mondo.response_identity reservation"
    <> " ON (reservation.response_id,reservation.instrument_id,reservation.revision)=(scoped.response_id,scoped.instrument_id,scoped.revision)"
    <> " LEFT JOIN mondo.invitation_identity invitation"
    <> " ON (invitation.invitation_id,invitation.instrument_id,invitation.revision)=(reservation.invitation_id,scoped.instrument_id,scoped.revision)"
    <> predicate

responseRow :: Decode.Row AttributedResponse
responseRow =
  AttributedResponse
    <$> requiredColumn (Decode.refine parseResponseId Decode.text)
    <*> requiredColumn (Decode.refine parseInstrumentId Decode.text)
    <*> naturalColumn
    <*> requiredColumn Decode.text
    <*> optionalColumn Decode.text
    <*> optionalColumn Decode.text
    <*> requiredColumn Decode.text
    <*> optionalColumn Decode.text
    <*> requiredColumn Decode.timestamptz
    <*> requiredColumn responseJson
    <*> requiredColumn responseJson
    <*> requiredColumn responseJson

responseJson :: (FromJSON a) => Decode.Value a
responseJson = Decode.refine decode Decode.jsonb
  where
    decode value = case fromJSON value of
      Success decoded -> Right decoded
      Error _ -> Left "Invalid stored response results."
