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
