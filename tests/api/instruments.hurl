POST {{base_url}}/instruments
Idempotency-Key: hurl-absent-token
Content-Type: application/json
{"title":"Recruiting","identityPolicy":"attributed"}
HTTP 401
WWW-Authenticate: Bearer
Content-Type: application/problem+json
[Asserts]
jsonpath "$.code" == "unauthenticated"
[Captures]
unauthenticated_body: body

POST {{base_url}}/instruments
Authorization: Bearer unknown-token
Idempotency-Key: hurl-unknown-token
Content-Type: application/json
{"title":"Recruiting","identityPolicy":"attributed"}
HTTP 401
WWW-Authenticate: Bearer
[Asserts]
body == "{{unauthenticated_body}}"

POST {{base_url}}/instruments
Authorization: Bearer {{owner_token}}
Idempotency-Key: hurl-unsupported
Content-Type: application/json
{"title":"Recruiting","identityPolicy":"confidential"}
HTTP 422
Content-Type: application/problem+json
[Asserts]
jsonpath "$.code" == "identity_policy_not_supported"

POST {{base_url}}/instruments
Authorization: Bearer {{owner_token}}
Idempotency-Key: hurl-create
Content-Type: application/json
{"title":"Recruiting","identityPolicy":"attributed"}
HTTP 201
[Captures]
instrument: jsonpath "$.instrumentId"
[Asserts]
jsonpath "$.state" == "draft"

POST {{base_url}}/instruments
Authorization: Bearer {{owner_token}}
Idempotency-Key: hurl-create
Content-Type: application/json
{"identityPolicy":"attributed","title":"Recruiting"}
HTTP 201
[Asserts]
jsonpath "$.instrumentId" == "{{instrument}}"

POST {{base_url}}/instruments
Authorization: Bearer {{owner_token}}
Idempotency-Key: hurl-create
Content-Type: application/json
{"title":"Different title","identityPolicy":"attributed"}
HTTP 409
Content-Type: application/problem+json
[Asserts]
jsonpath "$.code" == "request_key_conflict"

GET {{base_url}}/instruments/{{instrument}}
Authorization: Bearer {{owner_token}}
HTTP 200
[Asserts]
jsonpath "$.instrumentId" == "{{instrument}}"
jsonpath "$.title" == "Recruiting"

GET {{base_url}}/instruments/{{instrument}}
Authorization: Bearer {{other_token}}
HTTP 404
Content-Type: application/problem+json
[Asserts]
jsonpath "$.code" == "instrument_not_found"
