POST {{base_url}}/operator/erasures
Authorization: Bearer {{owner_token}}
Idempotency-Key: hurl-erasure-refused
Content-Type: application/json
{"kind":"person","subject":"fixture-erasure-no-target"}
HTTP 403
[Asserts]
jsonpath "$.code" == "forbidden"

POST {{base_url}}/operator/erasures
Authorization: Bearer {{agent_token}}
Idempotency-Key: hurl-erasure-no-target
Content-Type: application/json
{"kind":"person","subject":"fixture-erasure-no-target"}
HTTP 200
[Asserts]
jsonpath "$.removed" == 0

POST {{base_url}}/operator/erasures
Authorization: Bearer {{agent_token}}
Idempotency-Key: hurl-erasure-ambiguous
Content-Type: application/json
{"subject":"fixture-erasure-no-target"}
HTTP 400
[Asserts]
jsonpath "$.code" == "invalid_request"

POST {{base_url}}/instruments
Authorization: Bearer {{owner_token}}
Idempotency-Key: hurl-withdraw-instrument
Content-Type: application/json
{"title":"Withdrawal workshop","identityPolicy":"attributed"}
HTTP 201
[Captures]
instrument: jsonpath "$.instrumentId"

PUT {{base_url}}/instruments/{{instrument}}/draft
Authorization: Bearer {{owner_token}}
Idempotency-Key: hurl-withdraw-draft
Content-Type: application/json
{"consentText":"The owner reads your feedback.","questions":[{"prompt":"Feedback","domain":{"kind":"text","maxLength":200},"required":false}]}
HTTP 200

POST {{base_url}}/instruments/{{instrument}}/revisions
Authorization: Bearer {{owner_token}}
Idempotency-Key: hurl-withdraw-publish
Content-Type: application/json
{"draftSequence":1,"expectedCurrentRevision":0}
HTTP 201

PUT {{base_url}}/instruments/{{instrument}}/settings
Authorization: Bearer {{owner_token}}
Idempotency-Key: hurl-withdraw-configure
Content-Type: application/json
{"voluntary":false,"retentionDays":90}
HTTP 200

POST {{base_url}}/instruments/{{instrument}}/open
Authorization: Bearer {{owner_token}}
Idempotency-Key: hurl-withdraw-open
Content-Type: application/json
{}
HTTP 200

POST {{base_url}}/instruments/{{instrument}}/link-invitations
Authorization: Bearer {{owner_token}}
Idempotency-Key: hurl-withdraw-invite
Content-Type: application/json
{}
HTTP 201
[Captures]
link: jsonpath "$.link.token"

POST {{base_url}}/link/response
Mondo-Link: {{link}}
Idempotency-Key: hurl-withdraw-begin
Content-Type: application/json
{"acknowledgedRevision":1}
HTTP 200

POST {{base_url}}/link/response/withdraw
Mondo-Link: {{link}}
Idempotency-Key: hurl-withdraw-accept
HTTP 202
[Captures]
job: jsonpath "$.removalId"

GET {{base_url}}/link/response
Mondo-Link: {{link}}
HTTP 404
[Asserts]
jsonpath "$.code" == "link_not_found"

GET {{base_url}}/operator/removals/{{job}}
Authorization: Bearer {{agent_token}}
[Options]
retry: 40
retry-interval: 250
HTTP 200
[Asserts]
jsonpath "$.state" == "complete"
jsonpath "$.cause" == "withdrawal"
jsonpath "$.streamCount" == 1
