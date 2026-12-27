{-# LANGUAGE TypeFamilies #-}
{-# OPTIONS_GHC -Wno-orphans #-}

module Mondo.Client (client, instrumentClient, linkClient, subjectResponseClient, linkResponseClient, invitationFormPath, resultsClient, operatorRemovalClient, visitorDiscardClient, bearerToken) where

import Data.Text (Text)
import Mondo.Api (ServiceApi (..))
import Mondo.Api.Auth (Authenticated)
import Mondo.Instrument.Api (InstrumentApi)
import Mondo.Invitation.Api (LinkApi, LinkCredential (..), LinkIssueResponse (..), MondoLink)
import Mondo.Removal.Api (OperatorRemovalApi)
import Mondo.Response.Api (ResponseApi, SubjectResponseApi)
import Mondo.Response.DiscardApi (VisitorDiscardApi)
import Mondo.Results.Api (InstrumentResultsApi)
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

-- | A private relative URL for a newly disclosed token. Resolve it against the
-- configured HTTPS origin serving the link routes.
invitationFormPath :: LinkIssueResponse -> Maybe Text
invitationFormPath issued = ("/link/form#" <>) <$> (issued.link >>= (.token))

subjectResponseClient :: AuthenticatedRequest Authenticated -> Text -> SubjectResponseApi (AsClientT ClientM)
subjectResponseClient = client.subjectResponse

linkResponseClient :: Maybe MondoLink -> ResponseApi (AsClientT ClientM)
linkResponseClient = client.linkResponse

resultsClient :: AuthenticatedRequest Authenticated -> Text -> InstrumentResultsApi (AsClientT ClientM)
resultsClient = client.results

operatorRemovalClient :: AuthenticatedRequest Authenticated -> OperatorRemovalApi (AsClientT ClientM)
operatorRemovalClient = client.operatorRemoval

-- | The owner's or the operator's discard of visitor responses on one
-- instrument.
visitorDiscardClient :: AuthenticatedRequest Authenticated -> Text -> VisitorDiscardApi (AsClientT ClientM)
visitorDiscardClient = client.visitorDiscards

bearerToken :: Text -> AuthenticatedRequest Authenticated
bearerToken token = mkAuthenticatedRequest token (\value -> addHeader hAuthorization ("Bearer " <> value))
