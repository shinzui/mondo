module Mondo.Instrument.Handler (instrumentHandlers) where

import Control.Monad.IO.Class (liftIO)
import Data.Time (NominalDiffTime)
import Mondo.Api.Problem (ProblemCode (InvalidRequest), Result (Success), resultFor)
import Mondo.App.Config (AppConfig)
import Mondo.Instrument.Api (CreateInstrumentRequest (..), InstrumentApi (..), InstrumentResponse (..))
import Mondo.Instrument.AuthoringHandler (authoringHandlers)
import Mondo.Instrument.Identity (instrumentIdText, parseIdentityPolicy, parseInstrumentId)
import Mondo.Instrument.ReadModel (InstrumentViewRow (..))
import Mondo.Instrument.Title (parseInstrumentTitle)
import Mondo.Invitation.Handler (audienceHandler)
import Mondo.Invitation.LinkHandler (InvitationRuntime (..), issueLinkInvitation)
import Mondo.Receipt (ReceiptKeyring, parseRequestKey)
import Mondo.Server.Identity ()
import Mondo.Server.Seam (acceptCreateInstrument, lookupInstrument)
import Servant.Server (Handler)
import Servant.Server.Generic (AsServerT)

instrumentHandlers :: AppConfig -> ReceiptKeyring -> NominalDiffTime -> InstrumentApi (AsServerT Handler)
instrumentHandlers config keys window =
  InstrumentApi
    { createInstrument,
      getInstrument,
      inviteAudience = audienceHandler config keys window,
      inviteLinkHolder = issueLinkInvitation (InvitationRuntime config keys window),
      authoring = authoringHandlers config keys window
    }
  where
    createInstrument caller key request =
      case (parseRequestKey key, parseInstrumentTitle request.title, parseIdentityPolicy request.identityPolicy) of
        (Just requestKey, Just title, Just policy) ->
          liftIO (either resultFor (Success . response) <$> acceptCreateInstrument config keys window caller requestKey title policy)
        _ -> pure (resultFor InvalidRequest)

    getInstrument caller raw = case parseInstrumentId raw of
      Right identifier -> liftIO (either resultFor (Success . response) <$> lookupInstrument config caller identifier)
      Left _ -> pure (resultFor InvalidRequest)

response :: InstrumentViewRow -> InstrumentResponse
response row =
  InstrumentResponse
    { instrumentId = instrumentIdText row.instrumentId,
      title = row.title,
      identityPolicy = row.identityPolicy,
      state = row.state
    }
