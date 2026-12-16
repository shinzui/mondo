POST {{base_url}}/instruments
Authorization: Bearer {{owner_token}}
Idempotency-Key: hurl-response-instrument
Content-Type: application/json
{"title":"Response consent","identityPolicy":"attributed"}
HTTP 201
[Captures]
instrument: jsonpath "$.instrumentId"

PUT {{base_url}}/instruments/{{instrument}}/draft
Authorization: Bearer {{owner_token}}
Idempotency-Key: hurl-response-draft
Content-Type: application/json
{"consentText":"This is the first consent text.","questions":[{"prompt":"Private question","domain":{"kind":"yesNo"},"required":true}]}
HTTP 200
[Captures]
question: jsonpath "$.definition.questions[0].id"

POST {{base_url}}/instruments/{{instrument}}/revisions
Authorization: Bearer {{owner_token}}
Idempotency-Key: hurl-response-revision
Content-Type: application/json
{"draftSequence":1,"expectedCurrentRevision":0}
HTTP 201

PUT {{base_url}}/instruments/{{instrument}}/settings
Authorization: Bearer {{owner_token}}
Idempotency-Key: hurl-response-settings
Content-Type: application/json
{"voluntary":true,"retentionDays":90}
HTTP 200

POST {{base_url}}/instruments/{{instrument}}/open
Authorization: Bearer {{owner_token}}
Idempotency-Key: hurl-response-opening
Content-Type: application/json
{}
HTTP 200

POST {{base_url}}/instruments/{{instrument}}/invitations
Authorization: Bearer {{owner_token}}
Idempotency-Key: hurl-response-subject
Content-Type: application/json
{"subjects":[{"kind":"person","subject":"other"}]}
HTTP 200
[Captures]
invitation: jsonpath "$.members[0].invitation.invitationId"

POST {{base_url}}/instruments/{{instrument}}/link-invitations
Authorization: Bearer {{owner_token}}
Idempotency-Key: hurl-response-link
Content-Type: application/json
{}
HTTP 201
[Captures]
link: jsonpath "$.link.token"
link_invitation: jsonpath "$.invitation.invitationId"

PUT {{base_url}}/instruments/{{instrument}}/draft
Authorization: Bearer {{owner_token}}
Idempotency-Key: hurl-response-draft-later
Content-Type: application/json
{"consentText":"This is the later consent text.","questions":[{"id":"{{question}}","prompt":"Private question revised","domain":{"kind":"yesNo"},"required":true}]}
HTTP 200

POST {{base_url}}/instruments/{{instrument}}/revisions
Authorization: Bearer {{owner_token}}
Idempotency-Key: hurl-response-revision-later
Content-Type: application/json
{"draftSequence":2,"expectedCurrentRevision":1}
HTTP 201

GET {{base_url}}/my/invitations/{{invitation}}
Authorization: Bearer {{other_token}}
HTTP 200
[Asserts]
jsonpath "$.invitation.revision" == 1
jsonpath "$.identityPolicy" == "attributed"
jsonpath "$.voluntary" == true
jsonpath "$.retentionDays" == 90
jsonpath "$.consentText" == "This is the first consent text."
jsonpath "$.participation" == "not_started"
jsonpath "$.questions" not exists

GET {{base_url}}/my/invitations/{{invitation}}
Authorization: Bearer {{owner_token}}
HTTP 404
[Asserts]
jsonpath "$.code" == "invitation_not_found"

GET {{base_url}}/link/invitation
Mondo-Link: {{link}}
HTTP 200
[Asserts]
jsonpath "$.invitation.revision" == 1
jsonpath "$.consentText" == "This is the first consent text."
jsonpath "$.questions" not exists

GET {{base_url}}/link/response
Mondo-Link: invalid-credential
HTTP 404
[Asserts]
jsonpath "$.code" == "link_not_found"

POST {{base_url}}/my/invitations/{{invitation}}/response
Authorization: Bearer {{owner_token}}
Idempotency-Key: hurl-response-open-owner
Content-Type: application/json
{"acknowledgedRevision":1}
HTTP 404
[Asserts]
jsonpath "$.code" == "invitation_not_found"

POST {{base_url}}/my/invitations/{{invitation}}/response
Authorization: Bearer {{other_token}}
Idempotency-Key: hurl-response-open-subject
Content-Type: application/json
{}
HTTP 422
[Asserts]
jsonpath "$.code" == "revision_acknowledgement_required"

POST {{base_url}}/my/invitations/{{invitation}}/response
Authorization: Bearer {{other_token}}
Idempotency-Key: hurl-response-open-subject
Content-Type: application/json
{"acknowledgedRevision":2}
HTTP 409
[Asserts]
jsonpath "$.code" == "response_revision_mismatch"

GET {{base_url}}/my/invitations/{{invitation}}/response
Authorization: Bearer {{other_token}}
HTTP 404
[Asserts]
jsonpath "$.code" == "response_not_found"

POST {{base_url}}/my/invitations/{{invitation}}/response
Authorization: Bearer {{other_token}}
Idempotency-Key: hurl-response-open-subject
Content-Type: application/json
{"acknowledgedRevision":1}
HTTP 200
[Captures]
response: jsonpath "$.responseId"
[Asserts]
jsonpath "$.revision" == 1
jsonpath "$.questions[0].prompt" == "Private question"
jsonpath "$.questions[0].domain.kind" == "yesNo"
jsonpath "$.nextQuestion" == "{{question}}"
jsonpath "$.saveCount" == 0

POST {{base_url}}/my/invitations/{{invitation}}/response
Authorization: Bearer {{other_token}}
Idempotency-Key: hurl-response-open-subject
Content-Type: application/json
{"acknowledgedRevision":1}
HTTP 200
[Asserts]
jsonpath "$.responseId" == "{{response}}"

POST {{base_url}}/my/invitations/{{invitation}}/response/submit
Authorization: Bearer {{other_token}}
Idempotency-Key: hurl-response-submit
Content-Type: application/json
{"expectedSaveCount":0}
HTTP 422
[Asserts]
jsonpath "$.code" == "response_incomplete"
jsonpath "$.errors[0].questionId" == "{{question}}"

PUT {{base_url}}/my/invitations/{{invitation}}/response/answers
Authorization: Bearer {{other_token}}
Idempotency-Key: hurl-response-save
Content-Type: application/json
{"expectedSaveCount":0,"answers":[{"question":"{{question}}","answer":{"kind":"boolean","value":true}}]}
HTTP 200
[Asserts]
jsonpath "$.saveCount" == 1

GET {{base_url}}/my/invitations/{{invitation}}/response
Authorization: Bearer {{other_token}}
HTTP 200
[Asserts]
jsonpath "$.questions[0].answer.value" == true

POST {{base_url}}/my/invitations/{{invitation}}/response/submit
Authorization: Bearer {{other_token}}
Idempotency-Key: hurl-response-submit
Content-Type: application/json
{"expectedSaveCount":1}
HTTP 200
[Asserts]
jsonpath "$.state" == "submitted"

POST {{base_url}}/my/invitations/{{invitation}}/response/submit
Authorization: Bearer {{other_token}}
Idempotency-Key: hurl-response-submit-repeat
Content-Type: application/json
{"expectedSaveCount":1}
HTTP 200
[Asserts]
jsonpath "$.responseId" == "{{response}}"
jsonpath "$.state" == "submitted"
jsonpath "$.questions[0].prompt" == "Private question"

POST {{base_url}}/link/response
Mondo-Link: {{link}}
Idempotency-Key: hurl-response-open-link
Content-Type: application/json
{"acknowledgedRevision":2}
HTTP 409
[Asserts]
jsonpath "$.code" == "response_revision_mismatch"

POST {{base_url}}/link/response
Mondo-Link: {{link}}
Idempotency-Key: hurl-response-open-link
Content-Type: application/json
{"acknowledgedRevision":1}
HTTP 200
[Asserts]
jsonpath "$.responseId" != "{{response}}"
jsonpath "$.revision" == 1

PUT {{base_url}}/link/response/answers
Mondo-Link: {{link}}
Idempotency-Key: hurl-response-save-link
Content-Type: application/json
{"expectedSaveCount":0,"answers":[{"question":"{{question}}","answer":{"kind":"boolean","value":false}}]}
HTTP 200
[Asserts]
jsonpath "$.questions[0].answer.value" == false

GET {{base_url}}/link/response
Mondo-Link: {{link}}
HTTP 200
[Asserts]
jsonpath "$.questions[0].answer.value" == false

POST {{base_url}}/invitations/{{link_invitation}}/links/1/revoke
Authorization: Bearer {{owner_token}}
Idempotency-Key: hurl-response-revoke-link
HTTP 200

GET {{base_url}}/link/response
Mondo-Link: {{link}}
HTTP 404
[Asserts]
jsonpath "$.code" == "link_not_found"

POST {{base_url}}/link/response
Mondo-Link: {{link}}
Idempotency-Key: hurl-response-open-link
Content-Type: application/json
{"acknowledgedRevision":1}
HTTP 404
[Asserts]
jsonpath "$.code" == "link_not_found"

PUT {{base_url}}/link/response/answers
Mondo-Link: {{link}}
Idempotency-Key: hurl-response-save-link
Content-Type: application/json
{"expectedSaveCount":0,"answers":[{"question":"{{question}}","answer":{"kind":"boolean","value":false}}]}
HTTP 404
[Asserts]
jsonpath "$.code" == "link_not_found"

POST {{base_url}}/link/response/submit
Mondo-Link: {{link}}
Idempotency-Key: hurl-response-submit-link
Content-Type: application/json
{"expectedSaveCount":1}
HTTP 404
[Asserts]
jsonpath "$.code" == "link_not_found"
