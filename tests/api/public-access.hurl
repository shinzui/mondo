POST {{base_url}}/instruments
Authorization: Bearer {{owner_token}}
Idempotency-Key: hurl-public-access-create
Content-Type: application/json
{"title":"Landing page","identityPolicy":"attributed"}
HTTP 201
[Captures]
instrument: jsonpath "$.instrumentId"

GET {{base_url}}/instruments/{{instrument}}/public-access
Authorization: Bearer {{owner_token}}
HTTP 200
[Asserts]
jsonpath "$.enabled" == false
jsonpath "$.allowedOrigins" count == 0
jsonpath "$.plainPost" == false
jsonpath "$.proofOfWork" == false
jsonpath "$.dailyCap" == 1000
jsonpath "$.successUrl" == null
jsonpath "$.locale" == "en"

PUT {{base_url}}/instruments/{{instrument}}/public-access
Authorization: Bearer {{agent_token}}
Idempotency-Key: hurl-public-access-agent
Content-Type: application/json
{"enabled":true,"allowedOrigins":["https://www.example.com"]}
HTTP 403
[Asserts]
jsonpath "$.code" == "public_access_requires_person"

GET {{base_url}}/instruments/{{instrument}}/public-access
Authorization: Bearer {{agent_token}}
HTTP 200
[Asserts]
jsonpath "$.enabled" == false

PUT {{base_url}}/instruments/{{instrument}}/public-access
Authorization: Bearer {{other_token}}
Idempotency-Key: hurl-public-access-other
Content-Type: application/json
{"enabled":true,"allowedOrigins":["https://www.example.com"]}
HTTP 404
[Asserts]
jsonpath "$.code" == "instrument_not_found"

GET {{base_url}}/instruments/{{instrument}}/public-access
Authorization: Bearer {{other_token}}
HTTP 404
[Asserts]
jsonpath "$.code" == "instrument_not_found"

GET {{base_url}}/instruments/instrument_01h455vb4pex5vsknk084sn02q/public-access
Authorization: Bearer {{owner_token}}
HTTP 404
[Asserts]
jsonpath "$.code" == "instrument_not_found"

PUT {{base_url}}/instruments/{{instrument}}/public-access
Authorization: Bearer {{owner_token}}
Idempotency-Key: hurl-public-access-http
Content-Type: application/json
{"enabled":true,"allowedOrigins":["http://example.com"]}
HTTP 422
[Asserts]
jsonpath "$.code" == "public_access_invalid"
jsonpath "$.errors[0].code" == "origin_invalid"

PUT {{base_url}}/instruments/{{instrument}}/public-access
Authorization: Bearer {{owner_token}}
Idempotency-Key: hurl-public-access-path
Content-Type: application/json
{"enabled":true,"allowedOrigins":["https://example.com/path"]}
HTTP 422
[Asserts]
jsonpath "$.errors[0].code" == "origin_invalid"

PUT {{base_url}}/instruments/{{instrument}}/public-access
Authorization: Bearer {{owner_token}}
Idempotency-Key: hurl-public-access-wildcard
Content-Type: application/json
{"enabled":true,"allowedOrigins":["https://*.example.com"]}
HTTP 422
[Asserts]
jsonpath "$.errors[0].code" == "origin_invalid"

PUT {{base_url}}/instruments/{{instrument}}/public-access
Authorization: Bearer {{owner_token}}
Idempotency-Key: hurl-public-access-success-url
Content-Type: application/json
{"enabled":true,"allowedOrigins":["https://www.example.com"],"successUrl":"https://elsewhere.example.net/thanks"}
HTTP 422
[Asserts]
jsonpath "$.errors[0].code" == "success_url_origin_not_allowed"

PUT {{base_url}}/instruments/{{instrument}}/public-access
Authorization: Bearer {{owner_token}}
Idempotency-Key: hurl-public-access-cap-zero
Content-Type: application/json
{"enabled":true,"allowedOrigins":["https://www.example.com"],"dailyCap":0}
HTTP 422
[Asserts]
jsonpath "$.errors[0].code" == "daily_cap_out_of_range"

PUT {{base_url}}/instruments/{{instrument}}/public-access
Authorization: Bearer {{owner_token}}
Idempotency-Key: hurl-public-access-cap-large
Content-Type: application/json
{"enabled":true,"allowedOrigins":["https://www.example.com"],"dailyCap":100001}
HTTP 422
[Asserts]
jsonpath "$.errors[0].code" == "daily_cap_out_of_range"

PUT {{base_url}}/instruments/{{instrument}}/public-access
Authorization: Bearer {{owner_token}}
Idempotency-Key: hurl-public-access-several
Content-Type: application/json
{"enabled":true,"plainPost":true,"proofOfWork":true}
HTTP 422
[Asserts]
jsonpath "$.errors" count == 2
jsonpath "$.errors[0].code" == "plain_post_requires_origin"
jsonpath "$.errors[1].code" == "plain_post_with_proof_of_work"

PUT {{base_url}}/instruments/{{instrument}}/public-access
Authorization: Bearer {{owner_token}}
Idempotency-Key: hurl-public-access-draft
Content-Type: application/json
{"enabled":true,"allowedOrigins":["https://WWW.Example.com:443"],"successUrl":"https://www.example.com/thanks"}
HTTP 200
[Asserts]
jsonpath "$.enabled" == true
jsonpath "$.allowedOrigins[0]" == "https://www.example.com"
jsonpath "$.dailyCap" == 1000
jsonpath "$.successUrl" == "https://www.example.com/thanks"

PUT {{base_url}}/instruments/{{instrument}}/public-access
Authorization: Bearer {{owner_token}}
Idempotency-Key: hurl-public-access-draft
Content-Type: application/json
{"enabled":true,"allowedOrigins":["https://WWW.Example.com:443"],"successUrl":"https://www.example.com/thanks"}
HTTP 200
[Asserts]
jsonpath "$.allowedOrigins[0]" == "https://www.example.com"

PUT {{base_url}}/instruments/{{instrument}}/public-access
Authorization: Bearer {{owner_token}}
Idempotency-Key: hurl-public-access-draft
Content-Type: application/json
{"enabled":false}
HTTP 409
[Asserts]
jsonpath "$.code" == "request_key_conflict"

GET {{base_url}}/instruments/{{instrument}}/public-access
Authorization: Bearer {{owner_token}}
HTTP 200
[Asserts]
jsonpath "$.enabled" == true
jsonpath "$.allowedOrigins[0]" == "https://www.example.com"

PUT {{base_url}}/instruments/{{instrument}}/draft
Authorization: Bearer {{owner_token}}
Idempotency-Key: hurl-public-access-question
Content-Type: application/json
{"consentText":"The team reads these answers.","questions":[{"prompt":"Your work email","domain":{"kind":"formattedText","format":"email"},"required":true}]}
HTTP 200

POST {{base_url}}/instruments/{{instrument}}/revisions
Authorization: Bearer {{owner_token}}
Idempotency-Key: hurl-public-access-publish
Content-Type: application/json
{"draftSequence":1,"expectedCurrentRevision":0}
HTTP 201

PUT {{base_url}}/instruments/{{instrument}}/settings
Authorization: Bearer {{owner_token}}
Idempotency-Key: hurl-public-access-settings
Content-Type: application/json
{"voluntary":false,"retentionDays":30}
HTTP 200

POST {{base_url}}/instruments/{{instrument}}/open
Authorization: Bearer {{owner_token}}
Idempotency-Key: hurl-public-access-open
Content-Type: application/json
{}
HTTP 200
[Asserts]
jsonpath "$.state" == "open"

PUT {{base_url}}/instruments/{{instrument}}/public-access
Authorization: Bearer {{owner_token}}
Idempotency-Key: hurl-public-access-open-change
Content-Type: application/json
{"enabled":true,"allowedOrigins":["https://www.example.com","http://localhost:8080"],"dailyCap":25}
HTTP 200
[Asserts]
jsonpath "$.dailyCap" == 25
jsonpath "$.allowedOrigins" count == 2
jsonpath "$.successUrl" == null

PUT {{base_url}}/instruments/{{instrument}}/public-access
Authorization: Bearer {{owner_token}}
Idempotency-Key: hurl-public-access-open-off
Content-Type: application/json
{"enabled":false,"allowedOrigins":["https://www.example.com"]}
HTTP 200
[Asserts]
jsonpath "$.enabled" == false

GET {{base_url}}/instruments/{{instrument}}/public-access
Authorization: Bearer {{owner_token}}
HTTP 200
[Asserts]
jsonpath "$.enabled" == false
jsonpath "$.allowedOrigins" count == 1
jsonpath "$.dailyCap" == 1000

PUT {{base_url}}/instruments/{{instrument}}/public-access
Authorization: Bearer {{owner_token}}
Idempotency-Key: hurl-public-access-open-change
Content-Type: application/json
{"enabled":true,"allowedOrigins":["https://www.example.com","http://localhost:8080"],"dailyCap":25}
HTTP 200
[Asserts]
jsonpath "$.enabled" == true
jsonpath "$.dailyCap" == 25

PUT {{base_url}}/instruments/{{instrument}}/public-access
Authorization: Bearer {{owner_token}}
Idempotency-Key: hurl-public-access-japanese
Content-Type: application/json
{"enabled":true,"locale":"ja"}
HTTP 200
[Asserts]
jsonpath "$.locale" == "ja"

GET {{base_url}}/instruments/{{instrument}}/public-access
Authorization: Bearer {{owner_token}}
HTTP 200
[Asserts]
jsonpath "$.locale" == "ja"

PUT {{base_url}}/instruments/{{instrument}}/public-access
Authorization: Bearer {{owner_token}}
Idempotency-Key: hurl-public-access-japanese
Content-Type: application/json
{"enabled":true,"locale":"ja"}
HTTP 200
[Asserts]
jsonpath "$.locale" == "ja"

PUT {{base_url}}/instruments/{{instrument}}/public-access
Authorization: Bearer {{owner_token}}
Idempotency-Key: hurl-public-access-japanese
Content-Type: application/json
{"enabled":true,"locale":"en"}
HTTP 409
[Asserts]
jsonpath "$.code" == "request_key_conflict"

PUT {{base_url}}/instruments/{{instrument}}/public-access
Authorization: Bearer {{owner_token}}
Idempotency-Key: hurl-public-access-untranslated
Content-Type: application/json
{"enabled":true,"locale":"fr"}
HTTP 422
[Asserts]
jsonpath "$.code" == "public_access_invalid"
jsonpath "$.errors[0].code" == "locale_unsupported"

POST {{base_url}}/instruments/{{instrument}}/close
Authorization: Bearer {{owner_token}}
Idempotency-Key: hurl-public-access-close
HTTP 200

PUT {{base_url}}/instruments/{{instrument}}/public-access
Authorization: Bearer {{owner_token}}
Idempotency-Key: hurl-public-access-closed
Content-Type: application/json
{"enabled":false}
HTTP 409
[Asserts]
jsonpath "$.code" == "instrument_closed"
