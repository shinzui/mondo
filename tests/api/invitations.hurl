POST {{base_url}}/instruments
Authorization: Bearer {{owner_token}}
Idempotency-Key: hurl-invitation-instrument
Content-Type: application/json
{"title":"Invitations suite","identityPolicy":"attributed"}
HTTP 201
[Captures]
instrument: jsonpath "$.instrumentId"

POST {{base_url}}/instruments/{{instrument}}/invitations
Authorization: Bearer {{owner_token}}
Idempotency-Key: hurl-invitation-draft-refused
Content-Type: application/json
{"subjects":[{"kind":"person","subject":"other"}]}
HTTP 409
[Asserts]
jsonpath "$.code" == "instrument_not_open"

PUT {{base_url}}/instruments/{{instrument}}/draft
Authorization: Bearer {{owner_token}}
Idempotency-Key: hurl-invitation-draft
Content-Type: application/json
{"consentText":"The team reads these answers.","questions":[{"prompt":"Would you repeat it?","domain":{"kind":"yesNo"},"required":true}]}
HTTP 200

POST {{base_url}}/instruments/{{instrument}}/revisions
Authorization: Bearer {{owner_token}}
Idempotency-Key: hurl-invitation-publish
Content-Type: application/json
{"draftSequence":1,"expectedCurrentRevision":0}
HTTP 201

PUT {{base_url}}/instruments/{{instrument}}/settings
Authorization: Bearer {{owner_token}}
Idempotency-Key: hurl-invitation-settings
Content-Type: application/json
{"voluntary":false,"retentionDays":90}
HTTP 200

POST {{base_url}}/instruments/{{instrument}}/open
Authorization: Bearer {{owner_token}}
Idempotency-Key: hurl-invitation-open
Content-Type: application/json
{}
HTTP 200

POST {{base_url}}/instruments/{{instrument}}/invitations
Authorization: Bearer {{owner_token}}
Idempotency-Key: hurl-invitation-batch
Content-Type: application/json
{"subjects":[{"kind":"person","subject":"other"},{"kind":"person","subject":"z-one"},{"kind":"person","subject":"z-two"}]}
HTTP 200
[Captures]
invitation: jsonpath "$.members[0].invitation.invitationId"
[Asserts]
jsonpath "$.members" count == 3
jsonpath "$.members[0].disposition" == "created"
jsonpath "$.members[0].invitation.revision" == 1

POST {{base_url}}/instruments/{{instrument}}/invitations
Authorization: Bearer {{owner_token}}
Idempotency-Key: hurl-invitation-repeat
Content-Type: application/json
{"subjects":[{"kind":"person","subject":"z-two"},{"kind":"person","subject":"z-one"},{"kind":"person","subject":"other"}]}
HTTP 200
[Asserts]
jsonpath "$.members[0].disposition" == "existing"
jsonpath "$.members[0].invitation.invitationId" == "{{invitation}}"

GET {{base_url}}/my/invitations
Authorization: Bearer {{other_token}}
HTTP 200
[Asserts]
jsonpath "$.edges[0].node.invitation.invitationId" == "{{invitation}}"

POST {{base_url}}/my/invitations/{{invitation}}/decline
Authorization: Bearer {{other_token}}
Idempotency-Key: hurl-invitation-decline
HTTP 200

POST {{base_url}}/instruments/{{instrument}}/link-invitations
Authorization: Bearer {{owner_token}}
Idempotency-Key: hurl-invitation-link
Content-Type: application/json
{}
HTTP 201
Cache-Control: no-store
[Captures]
link: jsonpath "$.link.token"
link_invitation: jsonpath "$.invitation.invitationId"

GET {{base_url}}/link/invitation
Mondo-Link: {{link}}
HTTP 200
Cache-Control: no-store
[Asserts]
jsonpath "$.invitation.invitationId" == "{{link_invitation}}"

POST {{base_url}}/invitations/{{link_invitation}}/links/1/revoke
Authorization: Bearer {{owner_token}}
Idempotency-Key: hurl-link-revoke
HTTP 200

GET {{base_url}}/link/invitation
Mondo-Link: {{link}}
HTTP 404
[Asserts]
jsonpath "$.code" == "link_not_found"
