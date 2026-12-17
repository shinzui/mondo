module Mondo.Instrument.Persistence
  ( InstrumentAuthority (..),
    DraftRow (..),
    RevisionRow (..),
    loadAuthority,
    loadAuthorityShared,
    loadDraft,
    loadRevision,
    revisionPage,
    changedQuestionDomains,
    applyInstrumentAuthority,
  )
where

import Data.Aeson (FromJSON, ToJSON, fromJSON, toJSON)
import Data.Aeson qualified as Aeson
import Data.Functor.Contravariant ((>$<))
import Data.Int (Int64)
import Data.List.NonEmpty (NonEmpty (..))
import Data.Map.Strict qualified as Map
import Data.Text (Text)
import Data.Text qualified as Text
import Data.Time (UTCTime)
import Hasql.Decoders qualified as Decode
import Hasql.DynamicStatements.Snippet qualified as Snippet
import Hasql.Encoders qualified as Encode
import Hasql.Statement (preparable)
import Hasql.Transaction qualified as Tx
import Mondo.Instrument.Definition
import Mondo.Instrument.Generated.Domain
import Mondo.Instrument.Identity
import Mondo.Instrument.PublicAccess (PublicAccess)
import Mondo.Instrument.Schedule (InstrumentDeadline (..))
import Mondo.Subject (SubjectKind (..), SubjectRef, parseSubjectRef, subjectKindText, subjectRefText)
import Numeric.Natural (Natural)
import Relay.Pagination (Connection, CursorError, PageRequest)
import Relay.Pagination.Hasql (KeyColumn (..), SortDirection (..), SortSpec (..), int8Key, paginate)

data InstrumentAuthority = InstrumentAuthority
  { owner :: !SubjectRef,
    identityPolicy :: !IdentityPolicy,
    state :: !Text,
    currentRevision :: !Natural,
    currentDraft :: !Natural,
    deadline :: !(Maybe UTCTime),
    voluntary :: !Bool,
    minimumGroupSize :: !Natural,
    retentionDays :: !(Maybe Natural),
    publicAccess :: !(Maybe PublicAccess),
    updatedAt :: !UTCTime
  }
  deriving stock (Eq, Show)

data DraftRow = DraftRow
  { sequenceNumber :: !Natural,
    definition :: !Definition,
    drafter :: !SubjectRef,
    drafterKind :: !SubjectKind,
    updatedAt :: !UTCTime
  }
  deriving stock (Eq, Show)

data RevisionRow = RevisionRow
  { number :: !Natural,
    definition :: !Definition,
    draftSequence :: !Natural,
    publishedBy :: !SubjectRef,
    publishedAt :: !UTCTime
  }
  deriving stock (Eq, Show)

loadAuthority :: InstrumentId -> Tx.Transaction (Maybe InstrumentAuthority)
loadAuthority = queryAuthority ""

loadAuthorityShared :: InstrumentId -> Tx.Transaction (Maybe InstrumentAuthority)
loadAuthorityShared = queryAuthority " FOR SHARE"

queryAuthority :: Text -> InstrumentId -> Tx.Transaction (Maybe InstrumentAuthority)
queryAuthority lockingClause instrument =
  Tx.statement instrument $
    preparable
      ("SELECT owner_subject, identity_policy, state, current_revision, draft_sequence, default_deadline, voluntary, minimum_group_size, retention_days, public_access, updated_at FROM mondo.instrument_state WHERE instrument_id = $1" <> lockingClause)
      instrumentParam
      ( Decode.rowMaybe $
          InstrumentAuthority
            <$> subjectColumn
            <*> column (Decode.refine (parseRequired "identity policy" parseIdentityPolicy) Decode.text)
            <*> column Decode.text
            <*> naturalColumn
            <*> naturalColumn
            <*> Decode.column (Decode.nullable Decode.timestamptz)
            <*> column Decode.bool
            <*> naturalColumn
            <*> Decode.column (Decode.nullable (fromIntegral <$> Decode.int8))
            <*> Decode.column (Decode.nullable (Decode.refine parseJson Decode.jsonb))
            <*> column Decode.timestamptz
      )

loadDraft :: InstrumentId -> Natural -> Tx.Transaction (Maybe DraftRow)
loadDraft instrument number =
  Tx.statement (instrument, number) $
    preparable
      "SELECT sequence, definition, drafter_subject, drafter_kind, updated_at FROM mondo.instrument_drafts WHERE instrument_id = $1 AND sequence = $2"
      ((fst >$< instrumentParam) <> (snd >$< naturalParam))
      (Decode.rowMaybe (DraftRow <$> naturalColumn <*> jsonColumn <*> subjectColumn <*> kindColumn <*> column Decode.timestamptz))

loadRevision :: InstrumentId -> Natural -> Tx.Transaction (Maybe RevisionRow)
loadRevision instrument number =
  Tx.statement (instrument, number) $
    preparable
      "SELECT number, definition, draft_sequence, published_by, published_at FROM mondo.revisions WHERE instrument_id = $1 AND number = $2"
      ((fst >$< instrumentParam) <> (snd >$< naturalParam))
      (Decode.rowMaybe revisionDecoder)

revisionDecoder :: Decode.Row RevisionRow
revisionDecoder = RevisionRow <$> naturalColumn <*> jsonColumn <*> naturalColumn <*> subjectColumn <*> column Decode.timestamptz

revisionPage :: InstrumentId -> PageRequest -> Either CursorError (Tx.Transaction (Connection RevisionRow))
revisionPage instrument request =
  Tx.statement () <$> paginate order request base revisionDecoder
  where
    order = SortSpec (KeyColumn "number" Asc (fromIntegral . (.number)) int8Key :| [])
    base =
      "SELECT number, definition, draft_sequence, published_by, published_at FROM mondo.revisions WHERE instrument_id = "
        <> Snippet.param (instrumentIdText instrument)

changedQuestionDomains :: InstrumentId -> ValidDefinition -> Tx.Transaction [DefinitionProblem]
changedQuestionDomains instrument validated = do
  let questions = (validatedDefinition validated).questions
  previous <-
    Tx.statement (instrument, map (questionIdText . (.questionId)) questions) $
      preparable
        "SELECT question_id, domain FROM mondo.question_domains WHERE instrument_id = $1 AND question_id IN (SELECT jsonb_array_elements_text($2))"
        ((fst >$< instrumentParam) <> (snd >$< jsonParam))
        (Decode.rowList ((,) <$> column (Decode.refine parseQuestionId Decode.text) <*> jsonColumn))
  let known = Map.fromList previous
  pure
    [ DefinitionProblem (Just question.questionId) "question_domain_changed"
    | question <- questions,
      Just prior <- [Map.lookup question.questionId known],
      not (sameAnswerDomain prior question.domain)
    ]

applyInstrumentAuthority :: InstrumentEvent -> Tx.Transaction ()
applyInstrumentAuthority = \case
  InstrumentCreated created ->
    Tx.statement created $
      preparable
        "INSERT INTO mondo.instrument_state (instrument_id, owner_subject, identity_policy, updated_at) VALUES ($1,$2,$3,$4) ON CONFLICT (instrument_id) DO NOTHING"
        ( ((.instrumentId) >$< instrumentParam)
            <> ((.owner) >$< subjectParam)
            <> ((identityPolicyText . (.identityPolicy)) >$< textParam)
            <> ((.createdAt) >$< timeParam)
        )
        Decode.noResult
  DraftReplaced draft -> do
    Tx.statement draft $
      preparable
        "INSERT INTO mondo.instrument_drafts (instrument_id, sequence, definition, drafter_subject, drafter_kind, updated_at) VALUES ($1,$2,$3,$4,$5,$6)"
        ( ((.instrumentId) >$< instrumentParam)
            <> ((.draftSequence) >$< naturalParam)
            <> ((.definition) >$< jsonParam)
            <> ((.drafter) >$< subjectParam)
            <> ((subjectKindText . (.drafterKind)) >$< textParam)
            <> ((.changedAt) >$< timeParam)
        )
        Decode.noResult
    updateNumber "draft_sequence" draft.instrumentId draft.draftSequence draft.changedAt
  RevisionPublished revision -> do
    Tx.statement revision $
      preparable
        "INSERT INTO mondo.revisions (instrument_id, number, definition, draft_sequence, published_by, published_at) VALUES ($1,$2,$3,$4,$5,$6)"
        ( ((.instrumentId) >$< instrumentParam)
            <> ((.revisionNumber) >$< naturalParam)
            <> ((.definition) >$< jsonParam)
            <> ((.draftSequence) >$< naturalParam)
            <> ((.publishedBy) >$< subjectParam)
            <> ((.changedAt) >$< timeParam)
        )
        Decode.noResult
    let domains =
          [ Aeson.object ["id" Aeson..= questionIdText question.questionId, "domain" Aeson..= question.domain]
          | question <- revision.definition.questions
          ]
    Tx.statement (revision.instrumentId, domains) $
      preparable
        "INSERT INTO mondo.question_domains (instrument_id, question_id, domain) SELECT $1, question->>'id', question->'domain' FROM jsonb_array_elements($2) AS question ON CONFLICT DO NOTHING"
        ((fst >$< instrumentParam) <> (snd >$< jsonParam))
        Decode.noResult
    updateNumber "current_revision" revision.instrumentId revision.revisionNumber revision.changedAt
  InstrumentSettingsChanged settings ->
    Tx.statement settings $
      preparable
        "UPDATE mondo.instrument_state SET voluntary=$2, minimum_group_size=$3, retention_days=NULLIF($4, 0), updated_at=$5 WHERE instrument_id=$1"
        ( ((.instrumentId) >$< instrumentParam)
            <> ((.voluntary) >$< Encode.param (Encode.nonNullable Encode.bool))
            <> ((.minimumGroupSize) >$< naturalParam)
            <> ((.retentionDays) >$< naturalParam)
            <> ((.changedAt) >$< timeParam)
        )
        Decode.noResult
  InstrumentIdentityPolicyChanged policy ->
    Tx.statement policy $
      preparable
        "UPDATE mondo.instrument_state SET identity_policy=$2, updated_at=$3 WHERE instrument_id=$1"
        (((.instrumentId) >$< instrumentParam) <> ((identityPolicyText . (.identityPolicy)) >$< textParam) <> ((.changedAt) >$< timeParam))
        Decode.noResult
  InstrumentOpened opened ->
    setDeadline "UPDATE mondo.instrument_state SET default_deadline=coalesce($2, default_deadline), state='open', updated_at=$3 WHERE instrument_id=$1" opened.instrumentId opened.deadline opened.changedAt
  InstrumentDeadlineSet changed ->
    setDeadline "UPDATE mondo.instrument_state SET default_deadline=$2, updated_at=$3 WHERE instrument_id=$1" changed.instrumentId changed.deadline changed.changedAt
  PublicAccessSet changed ->
    Tx.statement changed $
      preparable
        "UPDATE mondo.instrument_state SET public_access=$2, updated_at=$3 WHERE instrument_id=$1"
        (((.instrumentId) >$< instrumentParam) <> ((.access) >$< jsonParam) <> ((.changedAt) >$< timeParam))
        Decode.noResult
  InstrumentClosed closed ->
    Tx.statement (closed.instrumentId, closed.changedAt) $
      preparable
        "UPDATE mondo.instrument_state SET state='closed', updated_at=$2 WHERE instrument_id=$1"
        ((fst >$< instrumentParam) <> (snd >$< timeParam))
        Decode.noResult
  where
    updateNumber field instrument number at =
      Tx.statement (instrument, number, at) $
        preparable
          ("UPDATE mondo.instrument_state SET " <> field <> "=$2, updated_at=$3 WHERE instrument_id=$1")
          (((\(value, _, _) -> value) >$< instrumentParam) <> ((\(_, value, _) -> value) >$< naturalParam) <> ((\(_, _, value) -> value) >$< timeParam))
          Decode.noResult

    setDeadline sql instrument deadline at =
      Tx.statement (instrument, deadline.deadlineTime, at) $
        preparable
          sql
          (((\(value, _, _) -> value) >$< instrumentParam) <> ((\(_, value, _) -> value) >$< Encode.param (Encode.nullable Encode.timestamptz)) <> ((\(_, _, value) -> value) >$< timeParam))
          Decode.noResult

instrumentParam :: Encode.Params InstrumentId
instrumentParam = instrumentIdText >$< textParam

subjectParam :: Encode.Params SubjectRef
subjectParam = subjectRefText >$< textParam

textParam :: Encode.Params Text
textParam = Encode.param (Encode.nonNullable Encode.text)

naturalParam :: Encode.Params Natural
naturalParam = (fromIntegral @Natural @Int64) >$< Encode.param (Encode.nonNullable Encode.int8)

timeParam :: Encode.Params UTCTime
timeParam = Encode.param (Encode.nonNullable Encode.timestamptz)

jsonParam :: (ToJSON a) => Encode.Params a
jsonParam = toJSON >$< Encode.param (Encode.nonNullable Encode.jsonb)

column :: Decode.Value a -> Decode.Row a
column = Decode.column . Decode.nonNullable

subjectColumn :: Decode.Row SubjectRef
subjectColumn = column (Decode.refine (parseRequired "subject" parseSubjectRef) Decode.text)

kindColumn :: Decode.Row SubjectKind
kindColumn = column $ Decode.refine (\case "person" -> Right Person; "agent" -> Right Agent; _ -> Left "Invalid stored subject kind.") Decode.text

naturalColumn :: Decode.Row Natural
naturalColumn = fromIntegral <$> column Decode.int8

jsonColumn :: (FromJSON a) => Decode.Row a
jsonColumn = column (Decode.refine parseJson Decode.jsonb)

parseJson :: (FromJSON a) => Aeson.Value -> Either Text a
parseJson value = case fromJSON value of
  Aeson.Success parsed -> Right parsed
  Aeson.Error failure -> Left (Text.pack failure)

parseRequired :: Text -> (Text -> Maybe a) -> Text -> Either Text a
parseRequired label parse = maybe (Left ("Invalid stored " <> label <> ".")) Right . parse
