{-# LANGUAGE TypeFamilies #-}
{-# OPTIONS_GHC -Wno-orphans #-}

module Mondo.Client (client, instrumentClient, linkClient, bearerToken) where

import Data.Text (Text)
import Mondo.Api (ServiceApi (..))
import Mondo.Api.Auth (Authenticated)
import Mondo.Instrument.Api (InstrumentApi)
import Mondo.Invitation.Api (LinkApi)
import Network.HTTP.Types (hAuthorization)
import Servant.Client (ClientM)
import Servant.Client.Core (AuthClientData, AuthenticatedRequest, addHeader, mkAuthenticatedRequest)
import Servant.Client.Generic (AsClientT, genericClient)

type instance AuthClientData Authenticated = Text

client :: ServiceApi (AsClientT ClientM)
client = genericClient

instrumentClient :: InstrumentApi (AsClientT ClientM)
instrumentClient = client.instruments

linkClient :: LinkApi (AsClientT ClientM)
linkClient = client.links

bearerToken :: Text -> AuthenticatedRequest Authenticated
bearerToken token = mkAuthenticatedRequest token (\value -> addHeader hAuthorization ("Bearer " <> value))
