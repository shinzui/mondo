-- | The authenticated server's route table for the request log.
module Mondo.Server.RequestLog (observeRequests) where

import Data.Text (Text)
import Mondo.Http.RequestLog (TraceContext (..))
import Mondo.Http.RequestLog qualified as Edge
import Network.Wai (Middleware, Request, pathInfo)
import OpenTelemetry.Trace.Core qualified as Trace

observeRequests :: Trace.Tracer -> Middleware
observeRequests = Edge.observeRequests ContinueCallerTrace authenticatedRoute

authenticatedRoute :: Request -> Maybe Text
authenticatedRoute request = case pathInfo request of
  "health" : _ -> Nothing
  ["instruments"] -> Just "/instruments"
  ["instruments", _] -> Just "/instruments/{instrumentId}"
  ["instruments", _, "draft"] -> Just "/instruments/{instrumentId}/draft"
  ["instruments", _, "revisions"] -> Just "/instruments/{instrumentId}/revisions"
  ["instruments", _, "revisions", _] -> Just "/instruments/{instrumentId}/revisions/{number}"
  ["instruments", _, "settings"] -> Just "/instruments/{instrumentId}/settings"
  ["instruments", _, "identity-policy"] -> Just "/instruments/{instrumentId}/identity-policy"
  ["instruments", _, "open"] -> Just "/instruments/{instrumentId}/open"
  ["instruments", _, "deadline"] -> Just "/instruments/{instrumentId}/deadline"
  ["instruments", _, "close"] -> Just "/instruments/{instrumentId}/close"
  ["instruments", _, "public-access"] -> Just "/instruments/{instrumentId}/public-access"
  ["instruments", _, "invitations"] -> Just "/instruments/{instrumentId}/invitations"
  ["instruments", _, "link-invitations"] -> Just "/instruments/{instrumentId}/link-invitations"
  ["instruments", _, "progress"] -> Just "/instruments/{instrumentId}/progress"
  ["instruments", _, "intake"] -> Just "/instruments/{instrumentId}/intake"
  ["instruments", _, "results"] -> Just "/instruments/{instrumentId}/results"
  ["instruments", _, "results", "questions", _, "answers"] -> Just "/instruments/{instrumentId}/results/questions/{questionId}/answers"
  ["instruments", _, "responses"] -> Just "/instruments/{instrumentId}/responses"
  ["instruments", _, "visitor-responses", "discards", "preview"] -> Just "/instruments/{instrumentId}/visitor-responses/discards/preview"
  ["instruments", _, "visitor-responses", "discards"] -> Just "/instruments/{instrumentId}/visitor-responses/discards"
  ["instruments", _, "visitor-responses", "discards", _] -> Just "/instruments/{instrumentId}/visitor-responses/discards/{removalId}"
  ["instruments", _, "visitor-responses", _, "discard"] -> Just "/instruments/{instrumentId}/visitor-responses/{responseId}/discard"
  ["responses", _] -> Just "/responses/{responseId}"
  ["operator", "erasures"] -> Just "/operator/erasures"
  ["operator", "removals", _] -> Just "/operator/removals/{removalId}"
  ["invitations", _, "links"] -> Just "/invitations/{invitationId}/links"
  ["invitations", _, "links", _, "revoke"] -> Just "/invitations/{invitationId}/links/{number}/revoke"
  ["invitations", _, "revoke"] -> Just "/invitations/{invitationId}/revoke"
  ["invitations", _, "deadline"] -> Just "/invitations/{invitationId}/deadline"
  ["my", "invitations", _, "decline"] -> Just "/my/invitations/{invitationId}/decline"
  ["link", "form"] -> Just "/link/form"
  ["link", "invitation"] -> Just "/link/invitation"
  ["link", "decline"] -> Just "/link/decline"
  ["my", "invitations"] -> Just "/my/invitations"
  ["my", "invitations", _] -> Just "/my/invitations/{invitationId}"
  ["my", "invitations", _, "response"] -> Just "/my/invitations/{invitationId}/response"
  ["my", "invitations", _, "response", "answers"] -> Just "/my/invitations/{invitationId}/response/answers"
  ["my", "invitations", _, "response", "submit"] -> Just "/my/invitations/{invitationId}/response/submit"
  ["my", "invitations", _, "response", "withdraw"] -> Just "/my/invitations/{invitationId}/response/withdraw"
  ["link", "response"] -> Just "/link/response"
  ["link", "response", "answers"] -> Just "/link/response/answers"
  ["link", "response", "submit"] -> Just "/link/response/submit"
  ["link", "response", "withdraw"] -> Just "/link/response/withdraw"
  _ -> Just "<unmatched>"
