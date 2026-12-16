{-# LANGUAGE TypeFamilies #-}
{-# OPTIONS_GHC -Wno-orphans #-}

module Mondo.Client (client, instrumentClient, bearerToken) where

import Data.Text (Text)
import Mondo.Api (ServiceApi (..))
import Mondo.Api.Auth (Authenticated)
import Mondo.Instrument.Api (InstrumentApi)
import Network.HTTP.Types (hAuthorization)
import Servant.Client (ClientM)
import Servant.Client.Core (AuthClientData, AuthenticatedRequest, addHeader, mkAuthenticatedRequest)
import Servant.Client.Generic (AsClientT, genericClient)

type instance AuthClientData Authenticated = Text

client :: ServiceApi (AsClientT ClientM)
client = genericClient

instrumentClient :: InstrumentApi (AsClientT ClientM)
instrumentClient = client.instruments

bearerToken :: Text -> AuthenticatedRequest Authenticated
bearerToken token = mkAuthenticatedRequest token (\value -> addHeader hAuthorization ("Bearer " <> value))
