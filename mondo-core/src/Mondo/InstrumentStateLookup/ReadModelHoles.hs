module Mondo.InstrumentStateLookup.ReadModelHoles
  ( InstrumentStateLookupQueryInput,
    InstrumentStateLookupQueryResult,
    instrumentStateLookupQuery,
  )
where

import Hasql.Transaction qualified as Tx
import Mondo.Instrument.Identity (InstrumentId)
import Mondo.Instrument.Persistence (InstrumentAuthority, loadAuthority)

type InstrumentStateLookupQueryInput = InstrumentId

type InstrumentStateLookupQueryResult = Maybe InstrumentAuthority

instrumentStateLookupQuery :: InstrumentStateLookupQueryInput -> Tx.Transaction InstrumentStateLookupQueryResult
instrumentStateLookupQuery = loadAuthority
