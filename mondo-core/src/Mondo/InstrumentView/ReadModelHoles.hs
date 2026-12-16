module Mondo.InstrumentView.ReadModelHoles
  ( InstrumentViewRow (..),
    InstrumentViewQueryInput,
    InstrumentViewQueryResult,
    instrumentViewQuery,
  )
where

import Data.Functor.Contravariant ((>$<))
import Data.Text (Text)
import Data.Time (UTCTime)
import Hasql.Decoders qualified as Decode
import Hasql.Encoders qualified as Encode
import Hasql.Statement (preparable)
import Hasql.Transaction qualified as Tx
import Mondo.Instrument.Identity (InstrumentId, instrumentIdText, parseInstrumentId)
import Mondo.InstrumentView.Generated.ReadModelTable (instrumentViewQualifiedTable)
import Mondo.Subject (SubjectRef, subjectRefText)
import Numeric.Natural (Natural)

data InstrumentViewRow = InstrumentViewRow
  { instrumentId :: !InstrumentId,
    title :: !Text,
    identityPolicy :: !Text,
    state :: !Text,
    createdAt :: !UTCTime,
    currentRevision :: !Natural
  }
  deriving stock (Eq, Show)

type InstrumentViewQueryInput = (SubjectRef, InstrumentId)

type InstrumentViewQueryResult = Maybe InstrumentViewRow

instrumentViewQuery :: InstrumentViewQueryInput -> Tx.Transaction InstrumentViewQueryResult
instrumentViewQuery input =
  Tx.statement input $
    preparable
      ("SELECT instrument_id, title, identity_policy, state, created_at, current_revision FROM " <> instrumentViewQualifiedTable <> " WHERE owner_subject = $1 AND instrument_id = $2")
      ( ((subjectRefText . fst) >$< Encode.param (Encode.nonNullable Encode.text))
          <> ((instrumentIdText . snd) >$< Encode.param (Encode.nonNullable Encode.text))
      )
      ( Decode.rowMaybe $
          InstrumentViewRow
            <$> Decode.column (Decode.nonNullable (Decode.refine parseInstrumentId Decode.text))
            <*> Decode.column (Decode.nonNullable Decode.text)
            <*> Decode.column (Decode.nonNullable Decode.text)
            <*> Decode.column (Decode.nonNullable Decode.text)
            <*> Decode.column (Decode.nonNullable Decode.timestamptz)
            <*> (fromIntegral <$> Decode.column (Decode.nonNullable Decode.int8))
      )
