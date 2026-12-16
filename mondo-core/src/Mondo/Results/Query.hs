module Mondo.Results.Query
  ( InstrumentResults (..),
    QuestionResult (..),
    QuestionMetrics (..),
    AnswerBucket (..),
    ZeroRange (..),
    OpenAnswerPage (..),
    OpenAnswer (..),
    instrumentResults,
    openAnswers,
  )
where

import Data.Aeson (Value (..), toJSON)
import Data.Aeson qualified as Aeson
import Data.List.NonEmpty (NonEmpty (..))
import Data.Map.Strict qualified as Map
import Data.Text (Text)
import Data.Time (UTCTime)
import Hasql.Decoders qualified as Decode
import Hasql.DynamicStatements.Snippet (Snippet)
import Hasql.DynamicStatements.Snippet qualified as Snippet
import Hasql.Transaction qualified as Tx
import Mondo.App.Config (AppConfig)
import Mondo.Instrument.Definition
import Mondo.Instrument.Identity (InstrumentId, instrumentIdText)
import Mondo.Response.Identity (ResponseId, parseResponseId, responseIdText)
import Mondo.Results.Policy
import Mondo.Results.Reader
import Mondo.Subject (Caller)
import Numeric.Natural (Natural)
import Relay.Pagination (Connection, PageRequest)
import Relay.Pagination.Hasql

data InstrumentResults = InstrumentResults
  { revision :: !(Maybe Natural),
    throughPosition :: !(Maybe Natural),
    withheld :: !Bool,
    responses :: !(Maybe Natural),
    questions :: !(Connection QuestionResult)
  }
  deriving stock (Eq)

data QuestionResult = QuestionResult
  { question :: !Question,
    metrics :: !(Maybe QuestionMetrics)
  }
  deriving stock (Eq)

data QuestionMetrics = QuestionMetrics
  { answered :: !Natural,
    blank :: !Natural,
    skipped :: !Natural,
    counts :: !(Maybe [AnswerBucket]),
    summary :: !(Maybe Value),
    zeroRanges :: ![ZeroRange]
  }
  deriving stock (Eq)

data AnswerBucket = AnswerBucket {value :: !Value, count :: !Natural}
  deriving stock (Eq)

data ZeroRange = ZeroRange {low :: !Int, high :: !Int}
  deriving stock (Eq)

data OpenAnswerPage = OpenAnswerPage
  { revision :: !(Maybe Natural),
    throughPosition :: !(Maybe Natural),
    withheld :: !Bool,
    answers :: !(Connection OpenAnswer)
  }
  deriving stock (Eq)

data OpenAnswer = OpenAnswer
  { responseId :: !ResponseId,
    revision :: !Natural,
    respondentKind :: !Text,
    subject :: !(Maybe Text),
    submittedAt :: !UTCTime,
    answer :: !Value
  }
  deriving stock (Eq)

data Tally = Tally
  { answered :: !Natural,
    blank :: !Natural,
    skipped :: !Natural
  }

data TalliedQuestion = TalliedQuestion
  { question :: !Question,
    tally :: !Tally
  }

instrumentResults :: AppConfig -> Caller -> InstrumentId -> Maybe Natural -> PageRequest -> IO (Either ResultsError InstrumentResults)
instrumentResults config caller instrument revision page =
  readSnapshot config responseGroups $
    instrumentReader caller instrument $ \_ disclosure ->
      reportedRevision instrument revision >>= \case
        Left failure -> pure (Left failure)
        Right _ -> do
          let ready = submittedResponses instrument revision
              scope = "results/" <> instrumentIdText instrument <> "/" <> revisionText revision
          count <- submittedCount ready
          position <- responsePosition
          let withheld = not (allowsGroup disclosure count)
              base =
                "SELECT authored.question_id,authored.question,coalesce(tally.answered,0),coalesce(tally.blank,0),coalesce(tally.skipped,0)"
                  <> " FROM ("
                  <> authoredQuestions instrument revision
                  <> ") authored"
                  <> " LEFT JOIN ("
                  <> tallies ready
                  <> ") tally USING (question_id)"
                  <> if withheld then " WHERE false" else mempty
              order = SortSpec (KeyColumn "question_id" Asc (questionIdText . (.questionId) . (.question)) textKey :| [])
          rows <- scopedPage scope order page base talliedQuestionRow
          case rows of
            Left failure -> pure (Left failure)
            Right connection -> do
              disclosed <- traverse (questionResult disclosure ready) connection
              smallest <- if withheld then pure Nothing else smallestPositiveCell ready
              let countVisible = not withheld && maybe True (allowsGroup disclosure) smallest
              pure (Right (InstrumentResults revision position withheld (if countVisible then Just count else Nothing) disclosed))

openAnswers :: AppConfig -> Caller -> InstrumentId -> QuestionId -> Maybe Natural -> PageRequest -> IO (Either ResultsError OpenAnswerPage)
openAnswers config caller instrument question revision page =
  readSnapshot config responseGroups $
    instrumentReader caller instrument $ \_ disclosure ->
      reportedRevision instrument revision >>= \case
        Left failure -> pure (Left failure)
        Right _ -> do
          definition <- lookupQuestion instrument revision question
          case definition of
            Just authored | not (isClosedDomain authored.domain) -> do
              let ready = submittedResponses instrument revision
                  questionKey = questionIdText question
                  scope = "answers/" <> instrumentIdText instrument <> "/" <> revisionText revision <> "/" <> questionKey
              count <- submittedCount ready
              position <- responsePosition
              tallied <-
                Tx.statement () $
                  Snippet.toStatement
                    ("SELECT answered,blank,skipped FROM (" <> tallies ready <> ") tally WHERE tally.question_id=" <> Snippet.param questionKey)
                    (Decode.rowMaybe tallyRow)
              let withheld = not (allowsGroup disclosure count && maybe False (allowsTally disclosure) tallied)
                  base =
                    "SELECT ready.response_id,ready.revision,ready.respondent_kind,ready.subject_ref,ready.submitted_at,answer.answer"
                      <> " FROM ("
                      <> ready
                      <> ") ready JOIN mondo.response_answers answer USING (response_id,instrument_id,revision)"
                      <> " JOIN mondo.response_path_steps path USING (response_id,instrument_id,revision,question_id)"
                      <> " WHERE path.asked AND question_id="
                      <> Snippet.param questionKey
                      <> if withheld then " AND false" else mempty
                  order = SortSpec (KeyColumn "submitted_at" Desc (.submittedAt) timestamptzKey :| [KeyColumn "response_id" Desc (responseIdText . (.responseId)) textKey])
              fmap (OpenAnswerPage revision position withheld) <$> scopedPage scope order page base openAnswerRow
            _ -> pure (Left MissingQuestion)

authoredQuestions :: InstrumentId -> Maybe Natural -> Snippet
authoredQuestions instrument revision =
  "SELECT DISTINCT ON (question->>'id') question->>'id' AS question_id,question"
    <> " FROM mondo.revisions revision CROSS JOIN LATERAL jsonb_array_elements(revision.definition->'questions') AS question"
    <> " WHERE revision.instrument_id="
    <> Snippet.param (instrumentIdText instrument)
    <> revisionFilter "revision.number" revision
    <> " ORDER BY question->>'id',revision.number DESC"

lookupQuestion :: InstrumentId -> Maybe Natural -> QuestionId -> Tx.Transaction (Maybe Question)
lookupQuestion instrument revision question =
  Tx.statement () $
    Snippet.toStatement
      ("SELECT question FROM (" <> authoredQuestions instrument revision <> ") authored WHERE question_id=" <> Snippet.param (questionIdText question))
      (Decode.rowMaybe authoredQuestionColumn)

tallies :: Snippet -> Snippet
tallies ready =
  "SELECT path.question_id,count(answer.answer) FILTER (WHERE path.asked) AS answered,"
    <> " count(*) FILTER (WHERE path.asked AND answer.answer IS NULL) AS blank,"
    <> " count(*) FILTER (WHERE NOT path.asked) AS skipped"
    <> " FROM ("
    <> ready
    <> ") ready JOIN mondo.response_path_steps path USING (response_id,instrument_id,revision)"
    <> " LEFT JOIN mondo.response_answers answer USING (response_id,instrument_id,revision,question_id)"
    <> " GROUP BY path.question_id"

bucketCounts :: Snippet -> Maybe QuestionId -> Snippet
bucketCounts ready question =
  "SELECT answer.question_id,bucket.value,count(*) AS amount"
    <> " FROM ("
    <> ready
    <> ") ready JOIN mondo.response_answers answer USING (response_id,instrument_id,revision)"
    <> " CROSS JOIN LATERAL jsonb_array_elements(CASE WHEN answer.answer->>'kind'='options' THEN answer.answer->'value'"
    <> " ELSE jsonb_build_array(answer.answer->'value') END) bucket(value)"
    <> " WHERE answer.answer->>'kind' IN ('boolean','option','options','scale')"
    <> maybe mempty (\identifier -> " AND answer.question_id=" <> Snippet.param (questionIdText identifier)) question
    <> " GROUP BY answer.question_id,bucket.value"

smallestPositiveCell :: Snippet -> Tx.Transaction (Maybe Natural)
smallestPositiveCell ready =
  Tx.statement () $
    Snippet.toStatement
      ( "WITH all_cells AS (SELECT unnest(array[answered,blank,skipped]) AS amount FROM ("
          <> tallies ready
          <> ") tallied"
          <> " UNION ALL SELECT amount FROM ("
          <> bucketCounts ready Nothing
          <> ") buckets)"
          <> " SELECT min(amount) FROM all_cells WHERE amount>0"
      )
      (Decode.singleRow (optionalColumn (fromIntegral <$> Decode.int8)))

allowsTally :: Disclosure -> Tally -> Bool
allowsTally disclosure tally =
  allowsGroup disclosure (tally.answered + tally.blank)
    && allowsBreakdown disclosure [tally.answered, tally.blank, tally.skipped]

questionResult :: Disclosure -> Snippet -> TalliedQuestion -> Tx.Transaction QuestionResult
questionResult disclosure ready row
  | not (allowsTally disclosure row.tally) = pure (QuestionResult row.question Nothing)
  | otherwise = do
      let Question {questionId, domain} = row.question
          Tally {answered, blank, skipped} = row.tally
          result counts summary zeroBuckets = QuestionResult row.question (Just (QuestionMetrics answered blank skipped counts summary zeroBuckets))
      case domain of
        NumberRange {} -> result Nothing <$> rangeSummary ready questionId True <*> pure []
        DateRange {} -> result Nothing <$> rangeSummary ready questionId False <*> pure []
        FreeText {} -> pure (result Nothing Nothing [])
        FormattedText {} -> pure (result Nothing Nothing [])
        _ -> do
          observed <-
            Tx.statement () $
              Snippet.toStatement
                ("SELECT value,amount FROM (" <> bucketCounts ready (Just questionId) <> ") buckets")
                (Decode.rowList ((,) <$> requiredColumn Decode.jsonb <*> naturalColumn))
          if allowsBreakdown disclosure (map snd observed)
            then do
              let (buckets, zeros) = completeBuckets domain (Map.fromList observed)
              pure (result (Just buckets) Nothing zeros)
            else pure (QuestionResult row.question Nothing)

completeBuckets :: AnswerDomain -> Map.Map Value Natural -> ([AnswerBucket], [ZeroRange])
completeBuckets domain observed =
  case domain of
    YesNo -> complete [Bool False, Bool True]
    SingleChoice options -> complete (map (String . (.key)) options)
    MultipleChoice options _ _ -> complete (map (String . (.key)) options)
    Scale low high _ _
      | toInteger high - toInteger low <= 4095 -> complete (map toJSON [low .. high])
      | otherwise ->
          let present = [number | (value, _) <- Map.toAscList observed, Aeson.Success number <- [Aeson.fromJSON value]]
           in (map (uncurry AnswerBucket) (Map.toAscList observed), zeroRanges low high present)
    _ -> ([], [])
  where
    complete values = ([AnswerBucket value (Map.findWithDefault 0 value observed) | value <- values], [])

zeroRanges :: Int -> Int -> [Int] -> [ZeroRange]
zeroRanges low high = go low
  where
    go start [] = [ZeroRange start high | start <= high]
    go start (value : rest) =
      [ZeroRange start (value - 1) | start < value]
        <> if value < high then go (value + 1) rest else []

rangeSummary :: Snippet -> QuestionId -> Bool -> Tx.Transaction (Maybe Value)
rangeSummary ready question numeric =
  Tx.statement () $
    Snippet.toStatement
      ( "SELECT "
          <> expression
          <> " FROM ("
          <> ready
          <> ") ready JOIN mondo.response_answers answer USING (response_id,instrument_id,revision)"
          <> " WHERE answer.question_id="
          <> Snippet.param (questionIdText question)
      )
      (Decode.singleRow (optionalColumn Decode.jsonb))
  where
    expression
      | numeric = "jsonb_build_object('minimum',min((answer.answer->>'value')::numeric),'maximum',max((answer.answer->>'value')::numeric),'mean',avg((answer.answer->>'value')::numeric))"
      | otherwise = "jsonb_build_object('earliest',min(answer.answer->>'value'),'latest',max(answer.answer->>'value'))"

authoredQuestionColumn :: Decode.Row Question
authoredQuestionColumn = requiredColumn $ Decode.refine parse Decode.jsonb
  where
    parse value = case Aeson.fromJSON value of
      Aeson.Success question -> Right question
      Aeson.Error _ -> Left "Invalid stored question."

tallyRow :: Decode.Row Tally
tallyRow = Tally <$> naturalColumn <*> naturalColumn <*> naturalColumn

talliedQuestionRow :: Decode.Row TalliedQuestion
talliedQuestionRow = requiredColumn Decode.text *> (TalliedQuestion <$> authoredQuestionColumn <*> tallyRow)

openAnswerRow :: Decode.Row OpenAnswer
openAnswerRow =
  OpenAnswer
    <$> requiredColumn (Decode.refine parseResponseId Decode.text)
    <*> naturalColumn
    <*> requiredColumn Decode.text
    <*> optionalColumn Decode.text
    <*> requiredColumn Decode.timestamptz
    <*> requiredColumn Decode.jsonb
