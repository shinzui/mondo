module Mondo.InstrumentStateLookup.ReadModelHoles
  ( InstrumentStateLookupQueryInput,
    InstrumentStateLookupQueryResult,
    instrumentStateLookupQuery,
  )
where

import Data.Functor.Contravariant ((>$<))
import Data.Text (Text)
import Hasql.Decoders qualified as Decode
import Hasql.Encoders qualified as Encode
import Hasql.Statement (preparable)
import Hasql.Transaction qualified as Tx
import Mondo.Instrument.Identity (InstrumentId, instrumentIdText)
import Mondo.InstrumentStateLookup.Generated.ReadModelTable (instrumentStateLookupQualifiedTable)
import Mondo.Subject (SubjectRef, parseSubjectRef)

type InstrumentStateLookupQueryInput = InstrumentId

type InstrumentStateLookupQueryResult = Maybe (SubjectRef, Text)

instrumentStateLookupQuery :: InstrumentStateLookupQueryInput -> Tx.Transaction InstrumentStateLookupQueryResult
instrumentStateLookupQuery instrument =
  Tx.statement instrument $
    preparable
      ("SELECT owner_subject, identity_policy FROM " <> instrumentStateLookupQualifiedTable <> " WHERE instrument_id = $1")
      (instrumentIdText >$< Encode.param (Encode.nonNullable Encode.text))
      ( Decode.rowMaybe $
          (,)
            <$> Decode.column (Decode.nonNullable (Decode.refine decodeSubject Decode.text))
            <*> Decode.column (Decode.nonNullable Decode.text)
      )
  where
    decodeSubject = maybe (Left "Invalid stored subject reference.") Right . parseSubjectRef
