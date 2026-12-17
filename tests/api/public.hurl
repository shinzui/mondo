# The public endpoint, played by a page on an allowed origin, a page on another
# origin and a caller with no origin. The owner sets up and reads over the
# authenticated API at base_url; visitors use public_url. The process trusts
# the loopback proxy, so each request names its own client and has its own
# rate budget.

POST {{base_url}}/instruments
Authorization: Bearer {{owner_token}}
Idempotency-Key: hurl-public-create
Content-Type: application/json
{"title":"Public landing title 9b4e","identityPolicy":"attributed"}
HTTP 201
[Captures]
instrument: jsonpath "$.instrumentId"

PUT {{base_url}}/instruments/{{instrument}}/draft
Authorization: Bearer {{owner_token}}
Idempotency-Key: hurl-public-draft
Content-Type: application/json
{"consentText":"The team reads these answers.","questions":[{"prompt":"Did you visit before?","domain":{"kind":"yesNo"},"required":true},{"prompt":"Your email","domain":{"kind":"formattedText","format":"email"},"required":true},{"prompt":"Anything else?","domain":{"kind":"text","maxLength":200},"required":false}]}
HTTP 200

POST {{base_url}}/instruments/{{instrument}}/revisions
Authorization: Bearer {{owner_token}}
Idempotency-Key: hurl-public-publish
Content-Type: application/json
{"draftSequence":1,"expectedCurrentRevision":0}
HTTP 201
[Captures]
visited: jsonpath "$.definition.questions[0].id"
email: jsonpath "$.definition.questions[1].id"
remark: jsonpath "$.definition.questions[2].id"

PUT {{base_url}}/instruments/{{instrument}}/settings
Authorization: Bearer {{owner_token}}
Idempotency-Key: hurl-public-settings
Content-Type: application/json
{"voluntary":false,"retentionDays":30}
HTTP 200

POST {{base_url}}/instruments/{{instrument}}/open
Authorization: Bearer {{owner_token}}
Idempotency-Key: hurl-public-open
Content-Type: application/json
{}
HTTP 200

PUT {{base_url}}/instruments/{{instrument}}/public-access
Authorization: Bearer {{owner_token}}
Idempotency-Key: hurl-public-access
Content-Type: application/json
{"enabled":true,"allowedOrigins":["https://www.example.com"]}
HTTP 200

# The form read names an allowed origin, and only that. Each read issues a
# new form token; the page sends it back with the answers.
GET {{public_url}}/f/{{instrument}}
X-Forwarded-For: 198.51.100.1
Origin: https://www.example.com
HTTP 200
[Captures]
token_first: jsonpath "$.token"
[Asserts]
header "Content-Type" contains "application/json"
header "Access-Control-Allow-Origin" == "https://www.example.com"
header "Access-Control-Allow-Credentials" not exists
header "Cache-Control" == "no-store"
header "X-Content-Type-Options" == "nosniff"
header "Referrer-Policy" == "no-referrer"
header "Vary" == "Origin"
header "Set-Cookie" not exists
header "Server" not exists
jsonpath "$.instrumentId" == "{{instrument}}"
jsonpath "$.revision" == 1
jsonpath "$.consentText" == "The team reads these answers."
jsonpath "$.retentionDays" == 30
jsonpath "$.attribution" exists
jsonpath "$.questions" count == 3
jsonpath "$.questions[0].id" == "{{visited}}"
jsonpath "$.questions[1].domain.kind" == "formattedText"
jsonpath "$.token" matches /^[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+$/
jsonpath "$.minimumFillSeconds" == 1
jsonpath "$.expiresAt" isIsoDate
jsonpath "$.decoyField" == "website"
jsonpath "$.work" not exists
jsonpath "$.title" not exists
jsonpath "$.owner" not exists
body not contains "Public landing title 9b4e"

GET {{public_url}}/f/{{instrument}}
X-Forwarded-For: 198.51.100.2
Origin: https://elsewhere.example.net
HTTP 200
[Captures]
token_invalid: jsonpath "$.token"
[Asserts]
header "Access-Control-Allow-Origin" not exists
jsonpath "$.token" != "{{token_first}}"

GET {{public_url}}/f/{{instrument}}
X-Forwarded-For: 198.51.100.3
HTTP 200
[Captures]
token_stale: jsonpath "$.token"
[Asserts]
header "Access-Control-Allow-Origin" not exists

GET {{public_url}}/f/{{instrument}}
X-Forwarded-For: 198.51.100.101
HTTP 200
[Captures]
token_blank: jsonpath "$.token"

GET {{public_url}}/f/{{instrument}}
X-Forwarded-For: 198.51.100.102
HTTP 200
[Captures]
token_decoy: jsonpath "$.token"

GET {{public_url}}/f/{{instrument}}
X-Forwarded-For: 198.51.100.103
HTTP 200
[Captures]
token_server: jsonpath "$.token"

OPTIONS {{public_url}}/f/{{instrument}}
X-Forwarded-For: 198.51.100.4
Origin: https://www.example.com
Access-Control-Request-Method: POST
Access-Control-Request-Headers: content-type, idempotency-key
HTTP 204
[Asserts]
header "Access-Control-Allow-Origin" == "https://www.example.com"
header "Access-Control-Allow-Methods" == "GET, POST"
header "Access-Control-Allow-Headers" == "Content-Type, Idempotency-Key"
header "Access-Control-Max-Age" == "600"

OPTIONS {{public_url}}/f/{{instrument}}
X-Forwarded-For: 198.51.100.5
Origin: https://elsewhere.example.net
Access-Control-Request-Method: POST
HTTP 204
[Asserts]
header "Access-Control-Allow-Origin" not exists
header "Access-Control-Allow-Methods" not exists

# A page on another origin is refused before anything is created.
POST {{public_url}}/f/{{instrument}}
X-Forwarded-For: 198.51.100.6
Origin: https://elsewhere.example.net
Content-Type: application/json
{"revision":1,"token":"{{token_first}}","answers":[{"question":"{{visited}}","answer":{"kind":"boolean","value":true}},{"question":"{{email}}","answer":{"kind":"text","value":"visitor-6d2b19@example.com"}}]}
HTTP 403
[Asserts]
jsonpath "$.code" == "origin_not_allowed"
header "Access-Control-Allow-Origin" not exists

GET {{base_url}}/instruments/{{instrument}}/progress
Authorization: Bearer {{owner_token}}
HTTP 200
[Asserts]
jsonpath "$.visitorSubmissions" == 0

# A token is accepted once the minimum fill time has passed. Its nonce is the
# submission's key.
POST {{public_url}}/f/{{instrument}}
X-Forwarded-For: 198.51.100.7
Origin: https://www.example.com
Content-Type: application/json
[Options]
delay: 1100
{"revision":1,"token":"{{token_first}}","website":"","answers":[{"question":"{{visited}}","answer":{"kind":"boolean","value":true}},{"question":"{{email}}","answer":{"kind":"text","value":"visitor-6d2b19@example.com"}},{"question":"{{remark}}","answer":{"kind":"text","value":"public-suite-answer-6d2b19"}}]}
HTTP 200
[Asserts]
header "Access-Control-Allow-Origin" == "https://www.example.com"
body == "{\"status\":\"received\"}"

GET {{base_url}}/instruments/{{instrument}}/progress
Authorization: Bearer {{owner_token}}
HTTP 200
[Asserts]
jsonpath "$.visitorSubmissions" == 1

# The same token and answers again answer the same and create nothing; a
# supplied key does not replace the token's.
POST {{public_url}}/f/{{instrument}}
X-Forwarded-For: 198.51.100.8
Origin: https://www.example.com
Idempotency-Key: hurl-public-visitor-0001
Content-Type: application/json
{"revision":1,"token":"{{token_first}}","answers":[{"question":"{{visited}}","answer":{"kind":"boolean","value":true}},{"question":"{{email}}","answer":{"kind":"text","value":"visitor-6d2b19@example.com"}},{"question":"{{remark}}","answer":{"kind":"text","value":"public-suite-answer-6d2b19"}}]}
HTTP 200
[Asserts]
body == "{\"status\":\"received\"}"

POST {{public_url}}/f/{{instrument}}
X-Forwarded-For: 198.51.100.9
Origin: https://www.example.com
Content-Type: application/json
{"revision":1,"token":"{{token_first}}","answers":[{"question":"{{visited}}","answer":{"kind":"boolean","value":false}},{"question":"{{email}}","answer":{"kind":"text","value":"visitor-6d2b19@example.com"}}]}
HTTP 409
[Asserts]
jsonpath "$.code" == "request_key_conflict"

GET {{base_url}}/instruments/{{instrument}}/progress
Authorization: Bearer {{owner_token}}
HTTP 200
[Asserts]
jsonpath "$.visitorSubmissions" == 1

# Every answer problem at once, naming questions and never the answer.
POST {{public_url}}/f/{{instrument}}
X-Forwarded-For: 198.51.100.10
Origin: https://www.example.com
Content-Type: application/json
{"revision":1,"token":"{{token_invalid}}","answers":[{"question":"{{email}}","answer":{"kind":"text","value":"public-suite-answer-6d2b19"}}]}
HTTP 422
[Asserts]
header "Access-Control-Allow-Origin" == "https://www.example.com"
jsonpath "$.code" == "answer_invalid"
jsonpath "$.errors" count == 2
jsonpath "$.errors[*].questionId" includes "{{visited}}"
jsonpath "$.errors[*].questionId" includes "{{email}}"
body not contains "public-suite-answer-6d2b19"

POST {{public_url}}/f/{{instrument}}
X-Forwarded-For: 198.51.100.11
Content-Type: application/json
{"revision":2,"token":"{{token_stale}}","answers":[{"question":"{{visited}}","answer":{"kind":"boolean","value":true}},{"question":"{{email}}","answer":{"kind":"text","value":"visitor-6d2b19@example.com"}}]}
HTTP 409
[Asserts]
jsonpath "$.code" == "form_changed"
jsonpath "$.retryable" == true

# Without a token, and with one this process did not sign.
POST {{public_url}}/f/{{instrument}}
X-Forwarded-For: 198.51.100.12
Idempotency-Key: hurl-public-visitor-0003
Content-Type: application/json
{"revision":1,"answers":[{"question":"{{visited}}","answer":{"kind":"boolean","value":true}},{"question":"{{email}}","answer":{"kind":"text","value":"visitor-6d2b19@example.com"}}]}
HTTP 400
[Asserts]
jsonpath "$.code" == "form_token_required"

POST {{public_url}}/f/{{instrument}}
X-Forwarded-For: 198.51.100.104
Content-Type: application/json
{"revision":1,"token":"bm90LWEtdG9rZW4.c2lnbmF0dXJl","answers":[{"question":"{{visited}}","answer":{"kind":"boolean","value":true}},{"question":"{{email}}","answer":{"kind":"text","value":"visitor-6d2b19@example.com"}}]}
HTTP 409
[Asserts]
jsonpath "$.code" == "form_expired"
jsonpath "$.retryable" == true

POST {{public_url}}/f/{{instrument}}
X-Forwarded-For: 198.51.100.13
Content-Type: application/json
{"revision":1,"token":"{{token_blank}}","answers":[{"question":"{{remark}}","blank":true}]}
HTTP 400
[Asserts]
jsonpath "$.code" == "invalid_request"

# A filled decoy field and a token sent at once are discarded, and answered
# exactly like an acceptance.
POST {{public_url}}/f/{{instrument}}
X-Forwarded-For: 198.51.100.105
Content-Type: application/json
{"revision":1,"token":"{{token_decoy}}","website":"https://spam.example","answers":[{"question":"{{visited}}","answer":{"kind":"boolean","value":true}},{"question":"{{email}}","answer":{"kind":"text","value":"visitor-6d2b19@example.com"}}]}
HTTP 200
[Asserts]
body == "{\"status\":\"received\"}"

GET {{public_url}}/f/{{instrument}}
X-Forwarded-For: 198.51.100.106
HTTP 200
[Captures]
token_fast: jsonpath "$.token"

POST {{public_url}}/f/{{instrument}}
X-Forwarded-For: 198.51.100.106
Content-Type: application/json
{"revision":1,"token":"{{token_fast}}","answers":[{"question":"{{visited}}","answer":{"kind":"boolean","value":true}},{"question":"{{email}}","answer":{"kind":"text","value":"visitor-6d2b19@example.com"}}]}
HTTP 200
[Asserts]
body == "{\"status\":\"received\"}"

GET {{base_url}}/instruments/{{instrument}}/progress
Authorization: Bearer {{owner_token}}
HTTP 200
[Asserts]
jsonpath "$.visitorSubmissions" == 1

# A caller with no origin may submit.
POST {{public_url}}/f/{{instrument}}
X-Forwarded-For: 198.51.100.14
Content-Type: application/json
{"revision":1,"token":"{{token_server}}","answers":[{"question":"{{visited}}","answer":{"kind":"boolean","value":false}},{"question":"{{email}}","answer":{"kind":"text","value":"server-6d2b19@example.com"}}]}
HTTP 200
[Asserts]
header "Access-Control-Allow-Origin" not exists

GET {{base_url}}/instruments/{{instrument}}/progress
Authorization: Bearer {{owner_token}}
HTTP 200
[Asserts]
jsonpath "$.visitorSubmissions" == 2

# The process has none of the authenticated routes, with or without a token.
GET {{public_url}}/instruments
X-Forwarded-For: 198.51.100.15
Authorization: Bearer {{owner_token}}
HTTP 404
[Asserts]
jsonpath "$.code" == "route_not_found"

GET {{public_url}}/instruments/{{instrument}}/results
X-Forwarded-For: 198.51.100.16
Authorization: Bearer {{owner_token}}
HTTP 404
[Asserts]
jsonpath "$.code" == "route_not_found"

GET {{public_url}}/my/invitations
X-Forwarded-For: 198.51.100.17
Authorization: Bearer {{owner_token}}
HTTP 404
[Asserts]
jsonpath "$.code" == "route_not_found"

GET {{public_url}}/operator/erasures
X-Forwarded-For: 198.51.100.18
HTTP 404
[Asserts]
jsonpath "$.code" == "route_not_found"

# The owner turns access off: the next read and submission are refused.
PUT {{base_url}}/instruments/{{instrument}}/public-access
Authorization: Bearer {{owner_token}}
Idempotency-Key: hurl-public-access-off
Content-Type: application/json
{"enabled":false,"allowedOrigins":[]}
HTTP 200

GET {{public_url}}/f/{{instrument}}
X-Forwarded-For: 198.51.100.19
Origin: https://www.example.com
HTTP 404
[Asserts]
header "Access-Control-Allow-Origin" not exists
body == "{\"code\":\"form_not_found\",\"detail\":\"No public form is available at this address.\",\"retryable\":false,\"status\":404,\"title\":\"Form unavailable\",\"type\":\"urn:mondo:problem:form_not_found\"}"

POST {{public_url}}/f/{{instrument}}
X-Forwarded-For: 198.51.100.20
Origin: https://www.example.com
Idempotency-Key: hurl-public-visitor-0006
Content-Type: application/json
{"revision":1,"answers":[{"question":"{{visited}}","answer":{"kind":"boolean","value":true}},{"question":"{{email}}","answer":{"kind":"text","value":"visitor-6d2b19@example.com"}}]}
HTTP 404
[Asserts]
body == "{\"code\":\"form_not_found\",\"detail\":\"No public form is available at this address.\",\"retryable\":false,\"status\":404,\"title\":\"Form unavailable\",\"type\":\"urn:mondo:problem:form_not_found\"}"

OPTIONS {{public_url}}/f/{{instrument}}
X-Forwarded-For: 198.51.100.21
Origin: https://www.example.com
HTTP 404
[Asserts]
body == "{\"code\":\"form_not_found\",\"detail\":\"No public form is available at this address.\",\"retryable\":false,\"status\":404,\"title\":\"Form unavailable\",\"type\":\"urn:mondo:problem:form_not_found\"}"

# An unknown and a malformed identifier are the same refusal.
GET {{public_url}}/f/instrument_01h455vb4pex5vsknk084sn0zz
X-Forwarded-For: 198.51.100.22
HTTP 404
[Asserts]
body == "{\"code\":\"form_not_found\",\"detail\":\"No public form is available at this address.\",\"retryable\":false,\"status\":404,\"title\":\"Form unavailable\",\"type\":\"urn:mondo:problem:form_not_found\"}"

POST {{public_url}}/f/not-an-identifier
X-Forwarded-For: 198.51.100.23
Idempotency-Key: hurl-public-visitor-0007
Content-Type: application/json
{"revision":1,"answers":[]}
HTTP 404
[Asserts]
body == "{\"code\":\"form_not_found\",\"detail\":\"No public form is available at this address.\",\"retryable\":false,\"status\":404,\"title\":\"Form unavailable\",\"type\":\"urn:mondo:problem:form_not_found\"}"

OPTIONS {{public_url}}/f/not-an-identifier
X-Forwarded-For: 198.51.100.24
Origin: https://www.example.com
HTTP 404
[Asserts]
body == "{\"code\":\"form_not_found\",\"detail\":\"No public form is available at this address.\",\"retryable\":false,\"status\":404,\"title\":\"Form unavailable\",\"type\":\"urn:mondo:problem:form_not_found\"}"
