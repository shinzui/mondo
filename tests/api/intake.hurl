# Bounded public intake, one request at a time: the daily cap and its retry
# delay, a replay at a full cap, which refusal wins when two apply, and the
# owner's intake report. Each visitor request names its own client in
# X-Forwarded-For; the process trusts the loopback proxy.

POST {{base_url}}/instruments
Authorization: Bearer {{owner_token}}
Idempotency-Key: hurl-intake-create
Content-Type: application/json
{"title":"Intake suite form","identityPolicy":"attributed"}
HTTP 201
[Captures]
instrument: jsonpath "$.instrumentId"

PUT {{base_url}}/instruments/{{instrument}}/draft
Authorization: Bearer {{owner_token}}
Idempotency-Key: hurl-intake-draft
Content-Type: application/json
{"consentText":"The team reads these answers.","questions":[{"prompt":"Did you visit before?","domain":{"kind":"yesNo"},"required":true}]}
HTTP 200

POST {{base_url}}/instruments/{{instrument}}/revisions
Authorization: Bearer {{owner_token}}
Idempotency-Key: hurl-intake-publish
Content-Type: application/json
{"draftSequence":1,"expectedCurrentRevision":0}
HTTP 201
[Captures]
visited: jsonpath "$.definition.questions[0].id"

PUT {{base_url}}/instruments/{{instrument}}/settings
Authorization: Bearer {{owner_token}}
Idempotency-Key: hurl-intake-settings
Content-Type: application/json
{"voluntary":false,"retentionDays":30}
HTTP 200

POST {{base_url}}/instruments/{{instrument}}/open
Authorization: Bearer {{owner_token}}
Idempotency-Key: hurl-intake-open
Content-Type: application/json
{}
HTTP 200

PUT {{base_url}}/instruments/{{instrument}}/public-access
Authorization: Bearer {{owner_token}}
Idempotency-Key: hurl-intake-access
Content-Type: application/json
{"enabled":true,"allowedOrigins":["https://www.example.com"],"dailyCap":1}
HTTP 200
[Asserts]
jsonpath "$.dailyCap" == 1

GET {{public_url}}/f/{{instrument}}
X-Forwarded-For: 198.51.101.1
HTTP 200
[Captures]
token_first: jsonpath "$.token"

GET {{public_url}}/f/{{instrument}}
X-Forwarded-For: 198.51.101.2
HTTP 200
[Captures]
token_late: jsonpath "$.token"

GET {{public_url}}/f/{{instrument}}
X-Forwarded-For: 198.51.101.3
HTTP 200
[Captures]
token_decoy: jsonpath "$.token"

# The first response fills the cap of one.
POST {{public_url}}/f/{{instrument}}
X-Forwarded-For: 198.51.101.4
Content-Type: application/json
[Options]
delay: 1100
{"revision":1,"token":"{{token_first}}","answers":[{"question":"{{visited}}","answer":{"kind":"boolean","value":true}}]}
HTTP 200
[Asserts]
body == "{\"status\":\"received\"}"

# At the full cap a new submission is refused until the next UTC midnight.
POST {{public_url}}/f/{{instrument}}
X-Forwarded-For: 198.51.101.5
Content-Type: application/json
{"revision":1,"token":"{{token_late}}","answers":[{"question":"{{visited}}","answer":{"kind":"boolean","value":true}}]}
HTTP 429
[Asserts]
header "Content-Type" == "application/problem+json"
header "Retry-After" matches /^[1-9][0-9]*$/
jsonpath "$.code" == "rate_limited"
jsonpath "$.retryable" == true

# A retry of the admitted submission is still answered as received.
POST {{public_url}}/f/{{instrument}}
X-Forwarded-For: 198.51.101.6
Content-Type: application/json
{"revision":1,"token":"{{token_first}}","answers":[{"question":"{{visited}}","answer":{"kind":"boolean","value":true}}]}
HTTP 200
[Asserts]
body == "{\"status\":\"received\"}"

POST {{public_url}}/f/{{instrument}}
X-Forwarded-For: 198.51.101.7
Content-Type: application/json
{"revision":1,"token":"{{token_first}}","answers":[{"question":"{{visited}}","answer":{"kind":"boolean","value":false}}]}
HTTP 409
[Asserts]
jsonpath "$.code" == "request_key_conflict"

# An origin that is not allowed wins over a filled decoy field.
POST {{public_url}}/f/{{instrument}}
X-Forwarded-For: 198.51.101.8
Origin: https://elsewhere.example.net
Content-Type: application/json
{"revision":1,"token":"{{token_decoy}}","website":"https://spam.example","answers":[{"question":"{{visited}}","answer":{"kind":"boolean","value":true}}]}
HTTP 403
[Asserts]
jsonpath "$.code" == "origin_not_allowed"

# Invalid answers are refused with a filled decoy field, as they would be
# without it, so the answer does not tell a sender the decoy was noticed.
POST {{public_url}}/f/{{instrument}}
X-Forwarded-For: 198.51.101.9
Content-Type: application/json
{"revision":1,"token":"{{token_decoy}}","website":"https://spam.example","answers":[{"question":"{{visited}}","answer":{"kind":"text","value":"not a boolean"}}]}
HTTP 422
[Asserts]
jsonpath "$.code" == "answer_invalid"

# A filled decoy field wins over the full cap, and its retry with other
# answers is a key conflict, as an acceptance's would be.
POST {{public_url}}/f/{{instrument}}
X-Forwarded-For: 198.51.101.9
Content-Type: application/json
{"revision":1,"token":"{{token_decoy}}","website":"https://spam.example","answers":[{"question":"{{visited}}","answer":{"kind":"boolean","value":true}}]}
HTTP 200
[Asserts]
body == "{\"status\":\"received\"}"

POST {{public_url}}/f/{{instrument}}
X-Forwarded-For: 198.51.101.10
Content-Type: application/json
{"revision":1,"token":"{{token_decoy}}","answers":[{"question":"{{visited}}","answer":{"kind":"boolean","value":false}}]}
HTTP 409
[Asserts]
jsonpath "$.code" == "request_key_conflict"

GET {{base_url}}/instruments/{{instrument}}/progress
Authorization: Bearer {{owner_token}}
HTTP 200
[Asserts]
jsonpath "$.visitorSubmissions" == 1

# The owner's report covers at most 31 days; another person cannot read it.
GET {{base_url}}/instruments/{{instrument}}/intake?from=2026-01-01T00:00:00Z&to=2026-01-02T00:00:00Z
Authorization: Bearer {{owner_token}}
HTTP 200
[Asserts]
jsonpath "$.instrumentId" == "{{instrument}}"
jsonpath "$.hours" count == 0
jsonpath "$.accepted" == 0

GET {{base_url}}/instruments/{{instrument}}/intake?from=2026-01-01T00:00:00Z&to=2026-03-01T00:00:00Z
Authorization: Bearer {{owner_token}}
HTTP 400
[Asserts]
jsonpath "$.code" == "invalid_request"

GET {{base_url}}/instruments/{{instrument}}/intake?from=2026-01-02T00:00:00Z&to=2026-01-01T00:00:00Z
Authorization: Bearer {{owner_token}}
HTTP 400
[Asserts]
jsonpath "$.code" == "invalid_request"

GET {{base_url}}/instruments/{{instrument}}/intake?from=yesterday&to=2026-01-01T00:00:00Z
Authorization: Bearer {{owner_token}}
HTTP 400

GET {{base_url}}/instruments/{{instrument}}/intake?from=2026-01-01T00:00:00Z&to=2026-01-02T00:00:00Z
Authorization: Bearer {{other_token}}
HTTP 404
[Asserts]
jsonpath "$.code" == "instrument_not_found"
