{-# OPTIONS_GHC -Wno-orphans #-}

module Mondo.Api.OpenApi (openApi, publicOpenApi) where

import Control.Lens (at, ix, (%~), (&), (.~), (?~))
import Data.HashMap.Strict.InsOrd.Compat qualified as InsOrd
import Data.OpenApi
import Data.OpenApi qualified as OpenApi
import Data.Proxy (Proxy (..))
import Data.Text (Text)
import Mondo.Api (ServiceApi)
import Mondo.Api.Auth (Authenticated)
import Mondo.Api.Problem (Problem)
import Mondo.Public.Api (PublicApi)
import Servant.API (NamedRoutes, (:>))
import Servant.OpenApi (HasOpenApi (..))

instance (HasOpenApi api) => HasOpenApi (Authenticated :> api) where
  toOpenApi _ =
    toOpenApi (Proxy @api)
      & components . securitySchemes
        .~ SecurityDefinitions
          (InsOrd.singleton "mondoToken" (SecurityScheme (SecuritySchemeHttp (HttpSchemeBearer Nothing)) (Just "Operator-provisioned bearer API token.")))
      & allOperations . security .~ [SecurityRequirement (InsOrd.singleton "mondoToken" [])]
      & allOperations . responses . default_
        ?~ Inline
          ( mempty
              & description .~ "RFC 9457 problem details."
              & content .~ InsOrd.singleton "application/problem+json" (mempty & schema ?~ Ref (Reference "Problem"))
          )
      & components . schemas . at "Problem" ?~ OpenApi.toSchema (Proxy @Problem)

openApi :: OpenApi
openApi =
  toOpenApi (Proxy @(NamedRoutes ServiceApi))
    & info . title .~ "mondo"
    & info . version .~ "0.1.0.0"
    & paths . ix "/instruments" . post . traverse . operationId ?~ "createInstrument"
    & paths . ix "/instruments/{instrumentId}" . get . traverse . operationId ?~ "getInstrument"
    & paths . ix "/instruments/{instrumentId}/draft" . get . traverse . operationId ?~ "getDraft"
    & paths . ix "/instruments/{instrumentId}/draft" . put . traverse . operationId ?~ "replaceDraft"
    & paths . ix "/instruments/{instrumentId}/revisions" . get . traverse . operationId ?~ "listRevisions"
    & paths . ix "/instruments/{instrumentId}/revisions" . post . traverse . operationId ?~ "publishRevision"
    & paths . ix "/instruments/{instrumentId}/revisions/{number}" . get . traverse . operationId ?~ "getRevision"
    & paths . ix "/instruments/{instrumentId}/settings" . put . traverse . operationId ?~ "changeSettings"
    & paths . ix "/instruments/{instrumentId}/identity-policy" . put . traverse . operationId ?~ "changeIdentityPolicy"
    & paths . ix "/instruments/{instrumentId}/open" . post . traverse . operationId ?~ "openInstrument"
    & paths . ix "/instruments/{instrumentId}/deadline" . put . traverse . operationId ?~ "changeDeadline"
    & paths . ix "/instruments/{instrumentId}/close" . post . traverse . operationId ?~ "closeInstrument"
    & paths . ix "/instruments/{instrumentId}/invitations" . post . traverse . operationId ?~ "issueAudience"
    & paths . ix "/instruments/{instrumentId}/link-invitations" . post . traverse . operationId ?~ "inviteLinkHolder"
    & paths . ix "/invitations/{invitationId}/links" . post . traverse . operationId ?~ "replaceLink"
    & paths . ix "/invitations/{invitationId}/links/{number}/revoke" . post . traverse . operationId ?~ "revokeLink"
    & paths . ix "/invitations/{invitationId}/revoke" . post . traverse . operationId ?~ "revokeInvitation"
    & paths . ix "/invitations/{invitationId}/deadline" . put . traverse . operationId ?~ "extendInvitationDeadline"
    & paths . ix "/my/invitations" . get . traverse . operationId ?~ "listMyInvitations"
    & paths . ix "/my/invitations/{invitationId}/decline" . post . traverse . operationId ?~ "declineMyInvitation"
    & paths . ix "/link/form" . get . traverse . operationId ?~ "getInvitationForm"
    & paths . ix "/link/form" . get . traverse . description ?~ "Fixed HTML for link holders. The browser reads the email link's fragment and uses the Mondo-Link header on the invitation and response routes."
    & paths . ix "/link/form" . get . traverse . responses . responses . at 200
      ?~ fixedPageResponse "The fixed invitation form page"
    & paths . ix "/link/invitation" . get . traverse . operationId ?~ "getLinkInvitation"
    & paths . ix "/link/decline" . post . traverse . operationId ?~ "declineLink"
    & paths . ix "/my/invitations/{invitationId}" . get . traverse . operationId ?~ "previewMyInvitation"
    & paths . ix "/my/invitations/{invitationId}/response" . get . traverse . operationId ?~ "readMyResponse"
    & paths . ix "/my/invitations/{invitationId}/response" . post . traverse . operationId ?~ "openMyResponse"
    & paths . ix "/my/invitations/{invitationId}/response" . post . traverse . description ?~ "Open or resume a response by acknowledging the revision displayed in the invitation preview. Agent callers must supply a run reference."
    & paths . ix "/my/invitations/{invitationId}/response/answers" . put . traverse . operationId ?~ "saveMyAnswers"
    & paths . ix "/my/invitations/{invitationId}/response/submit" . post . traverse . operationId ?~ "submitMyResponse"
    & paths . ix "/my/invitations/{invitationId}/response/withdraw" . post . traverse . operationId ?~ "withdrawMyResponse"
    & paths . ix "/link/response" . get . traverse . operationId ?~ "readLinkResponse"
    & paths . ix "/link/response" . post . traverse . operationId ?~ "openLinkResponse"
    & paths . ix "/link/response" . post . traverse . description ?~ "Open or resume a response by acknowledging the revision displayed in the invitation preview."
    & paths . ix "/link/response/answers" . put . traverse . operationId ?~ "saveLinkAnswers"
    & paths . ix "/link/response/submit" . post . traverse . operationId ?~ "submitLinkResponse"
    & paths . ix "/link/response/withdraw" . post . traverse . operationId ?~ "withdrawLinkResponse"
    & paths . ix "/instruments/{instrumentId}/progress" . get . traverse . operationId ?~ "getInstrumentProgress"
    & paths . ix "/instruments/{instrumentId}/intake" . get . traverse . operationId ?~ "getInstrumentIntake"
    & paths . ix "/instruments/{instrumentId}/invitations" . get . traverse . operationId ?~ "listInstrumentInvitations"
    & paths . ix "/instruments/{instrumentId}/results" . get . traverse . operationId ?~ "getInstrumentResults"
    & paths . ix "/instruments/{instrumentId}/results/questions/{questionId}/answers" . get . traverse . operationId ?~ "listOpenAnswers"
    & paths . ix "/instruments/{instrumentId}/responses" . get . traverse . operationId ?~ "listInstrumentResponses"
    & paths . ix "/instruments/{instrumentId}/responses" . get . traverse . description ?~ "List submitted responses from one revision. Use the revision returned by the first page on each continuation request."
    & paths . ix "/responses/{responseId}" . get . traverse . operationId ?~ "getResponseResult"
    & paths . ix "/operator/erasures" . post . traverse . operationId ?~ "eraseRespondent"
    & paths . ix "/operator/erasures" . post . traverse . description
      ?~ "Erase exactly one target: a subject (kind and subject), a link holder (invitationId), or one visitor response (responseId), for a person who asks for their submission to be removed. A response identifier that is not a live visitor response answers 200 as no target data remains."
    & paths . ix "/instruments/{instrumentId}/visitor-responses/discards/preview" . get . traverse . operationId ?~ "previewVisitorDiscard"
    & paths . ix "/instruments/{instrumentId}/visitor-responses/discards/preview" . get . traverse . description
      ?~ "Count the visitor responses submitted in the window that a discard would remove now. The window starts at submittedFrom and ends before submittedTo, which must be no later than now. Nothing is locked: send the count as expectedCount when discarding. The instrument's owner, an agent acting for the owner, or the operator may preview; anyone else gets 404."
    & paths . ix "/instruments/{instrumentId}/visitor-responses/discards" . post . traverse . operationId ?~ "discardVisitorWindow"
    & paths . ix "/instruments/{instrumentId}/visitor-responses/discards" . post . traverse . description
      ?~ "Discard every visitor response submitted in the window. The responses leave results at once and are then hard-deleted; this cannot be undone. Refused with 409 discard_count_changed when the window holds another number of responses than expectedCount, and 422 discard_too_large over the configured maximum. A window with no visitor response and an expectedCount of 0 answers 200 with a count of 0. A retry under the same Idempotency-Key returns the same removal and count. No fact is published for a discard."
    & paths . ix "/instruments/{instrumentId}/visitor-responses/{responseId}/discard" . post . traverse . operationId ?~ "discardVisitorResponse"
    & paths . ix "/instruments/{instrumentId}/visitor-responses/{responseId}/discard" . post . traverse . description
      ?~ "Discard one visitor response. A response from an invitation cannot be discarded (409 response_not_discardable); an identifier with no visitor response on this instrument is 404 response_not_found."
    & paths . ix "/instruments/{instrumentId}/visitor-responses/discards/{removalId}" . get . traverse . operationId ?~ "getVisitorDiscard"
    & paths . ix "/instruments/{instrumentId}/visitor-responses/discards/{removalId}" . get . traverse . description
      ?~ "Read a discard of this instrument: pending, waiting_on_lease or complete, and the number of responses. A removal of another instrument or with another cause is 404 removal_not_found."
    & paths . ix "/operator/removals/{removalId}" . get . traverse . operationId ?~ "getRemovalStatus"
    & components . schemas . ix "OwnerResponse" . properties . ix "recipientReference"
      .~ Inline
        ( mempty
            & anyOf ?~ [Inline (mempty & type_ ?~ OpenApiTypeSingle OpenApiString), Inline (mempty & type_ ?~ OpenApiTypeSingle OpenApiNull)]
            & description ?~ "Opaque reference supplied at issuance, visible for an attributed link-holder submission."
        )
    & components . schemas . ix "OpenResponseRequest" . required .~ ["acknowledgedRevision"]
    & components . schemas . ix "ResultMetrics" . description ?~ "Counts include zero-valued buckets. For wide scales, zeroRanges gives the inclusive ranges of levels with zero answers."
    & nullableProbeTimestamp

-- | The document of the public process, which shares no route with 'openApi'.
publicOpenApi :: OpenApi
publicOpenApi =
  toOpenApi (Proxy @(NamedRoutes PublicApi))
    & info . title .~ "mondo-public"
    & info . version .~ "0.1.0.0"
    & info . description ?~ "The public form endpoint. It takes no credential, and it answers a malformed identifier and an unavailable form with the same 404."
    & paths . ix "/f/{instrumentId}" . get . traverse . operationId ?~ "readPublicForm"
    & paths . ix "/f/{instrumentId}" . post . traverse . operationId ?~ "submitPublicForm"
    & paths . ix "/f/{instrumentId}" . options . traverse . operationId ?~ "preflightPublicForm"
    & paths . ix "/f/{instrumentId}" . post . traverse . description
      ?~ "Submit a visitor's answers. Refusals come in this order: 429 for a client over its rate, 413 for a body over the limit, 400 for too many answer entries, 404 when the form is unavailable, 403 for an origin the form does not allow, 400 for a malformed envelope, then the form token: 400 form_token_required without one, 409 form_expired for a token that is not authentic, names another form, or is past its age, and 409 form_changed for a token of another revision. A submission that fails the automation check (sent too soon after the read, the decoy field filled, missing or wrong proof of work) is discarded and answered exactly like an acceptance. Then 409 or 422 from the submission itself, and 429 when the form's daily cap is full, with Retry-After until the next UTC midnight; a retry of an admitted submission is still answered 200. The token's nonce is the submission's key, so a retry with the same token and answers answers 200 again and creates nothing. Without a token, Idempotency-Key is required."
    -- The form read and the preflight refuse only an unavailable form or
    -- store; the lenient Origin header never fails to parse.
    & paths . ix "/f/{instrumentId}" . get . traverse . responses . responses %~ withoutStatuses [400, 403, 409, 422]
    & paths . ix "/f/{instrumentId}" . options . traverse . responses . responses %~ withoutStatuses [400]
    & paths . ix "/f/{instrumentId}" . post . traverse . responses . responses . at 413
      ?~ Inline
        ( mempty
            & description .~ "Request too large; checked before any lookup"
            & content .~ InsOrd.singleton "application/problem+json" (mempty & schema ?~ Ref (Reference "Problem"))
        )
    & paths . ix "/f/{instrumentId}" . get . traverse . responses . responses . at 429 ?~ rateLimitedResponse
    & paths . ix "/f/{instrumentId}" . post . traverse . responses . responses . at 429 ?~ rateLimitedResponse
    & paths . ix "/f/{instrumentId}" . options . traverse . responses . responses . at 429 ?~ rateLimitedResponse
    & paths . ix "/f/{instrumentId}/form" . get . traverse . operationId ?~ "readPublicFormPage"
    & paths . ix "/f/{instrumentId}/form" . get . traverse . description
      ?~ "The form as an HTML page to embed in a frame. The response's Content-Security-Policy lets only the allowed origins frame it (with X-Frame-Options: DENY when there are none), and every refusal is a fixed page that names no form. A browser is answered with a page whatever its Accept header says."
    & paths . ix "/f/{instrumentId}/form" . get . traverse . responses . responses %~ withoutStatuses [400]
    & paths . ix "/f/{instrumentId}/form" . get . traverse . responses . responses . at 429 ?~ rateLimitedPage
    & paths . ix "/f/{instrumentId}/form" . post . traverse . operationId ?~ "submitPublicFormPage"
    & paths . ix "/f/{instrumentId}/form" . post . traverse . description
      ?~ "Post the served form, or a static page's own form. Refusals come in this order, each a fixed page that names no form: 429 for a client over its rate, 413 for a body over the limit, 415 for a body that is not form-encoded, 400 for an unreadable body, too many fields or a repeated mondo_ field, 404 when the form is unavailable, 403 unless Origin is this endpoint's own origin or one the owner allows, 400 without mondo_revision, then 400 without a token unless the owner allows plain posts from that origin. A token past its age, forged, or for a changed revision gets 409 and the current form with a new token. A submission sent too soon after the read, with the decoy field filled, or without required proof of work is discarded and answered exactly like an acceptance. Invalid answers get 422: the served form again with a message beside each failing question, or for a static page the failing questions by prompt and no value. A field that names no question is 422 and is never echoed. An accepted submission gets the owner's success page by 303, or the confirmation; no request can choose the target. A full daily cap is 429 with Retry-After until the next UTC midnight."
    & paths . ix "/f/{instrumentId}/form" . post . traverse . responses . responses . at 429 ?~ rateLimitedPage
    & paths . ix "/f/{instrumentId}/form" . post . traverse . responses . responses . at 413 ?~ fixedPageResponse "The fixed page for a body over the limit; checked before any lookup"
    & paths . ix "/f/{instrumentId}/form" . post . traverse . responses . responses . at 415 ?~ fixedPageResponse "The fixed page for a body that is not form-encoded"
    & nullableProbeTimestamp

fixedPageResponse :: Text -> Referenced Response
fixedPageResponse text =
  Inline
    ( mempty
        & description .~ text
        & content .~ InsOrd.singleton "text/html;charset=utf-8" (mempty & schema ?~ Ref (Reference "HtmlPage"))
    )

-- | The limiter's refusal on an HTML route: the fixed page, with the same
-- delay.
rateLimitedPage :: Referenced Response
rateLimitedPage =
  Inline
    ( mempty
        & description .~ "The fixed page for too many requests from this client, the same whether or not the form exists"
        & content .~ InsOrd.singleton "text/html;charset=utf-8" (mempty & schema ?~ Ref (Reference "HtmlPage"))
        & headers
          .~ InsOrd.singleton
            "Retry-After"
            (Inline (mempty & description ?~ "Whole seconds until a retry can succeed" & schema ?~ Inline (mempty & type_ ?~ OpenApiTypeSingle OpenApiInteger)))
    )

-- | The limiter's refusal, given before any lookup and the same for every
-- instrument.
rateLimitedResponse :: Referenced Response
rateLimitedResponse =
  Inline
    ( mempty
        & description .~ "Too many requests from this client, the same whether or not the form exists; or, for a submission, the form's daily cap is reached until the next UTC midnight"
        & content .~ InsOrd.singleton "application/problem+json" (mempty & schema ?~ Ref (Reference "Problem"))
        & headers
          .~ InsOrd.singleton
            "Retry-After"
            (Inline (mempty & description ?~ "Whole seconds until a retry can succeed" & schema ?~ Inline (mempty & type_ ?~ OpenApiTypeSingle OpenApiInteger)))
    )

withoutStatuses :: [HttpStatusCode] -> InsOrd.InsOrdHashMap HttpStatusCode a -> InsOrd.InsOrdHashMap HttpStatusCode a
withoutStatuses statuses = InsOrd.filterWithKey (\status _ -> status `notElem` statuses)

-- openapi-hs 5.0 generic Maybe record fields omit nullability. Correct the
-- derived property without copying the library contract or its schema.
-- mori://shinzui/openapi-hs/packages/openapi-hs
nullableProbeTimestamp :: OpenApi -> OpenApi
nullableProbeTimestamp document =
  document
    & components . schemas . ix "ProbeStatus" . properties . ix "failingSince"
      %~ (\timestamp -> Inline (mempty & anyOf ?~ [timestamp, Inline (mempty & type_ ?~ OpenApiTypeSingle OpenApiNull)]))
    & components . schemas . ix "ProbeStatus" . required
      %~ (\keys -> if "failingSince" `elem` keys then keys else keys ++ ["failingSince"])
