# The HTML form, as a browser uses it: read the served page, post it
# form-encoded, and read the pages that come back. Then a static page's own
# form with plain posts on. Each visitor request names its own client in
# X-Forwarded-For; the process trusts the loopback proxy and waits one second
# before it accepts a token.

POST {{base_url}}/instruments
Authorization: Bearer {{owner_token}}
Idempotency-Key: hurl-form-create
Content-Type: application/json
{"title":"Form suite title 5d1b","identityPolicy":"attributed"}
HTTP 201
[Captures]
instrument: jsonpath "$.instrumentId"

PUT {{base_url}}/instruments/{{instrument}}/draft
Authorization: Bearer {{owner_token}}
Idempotency-Key: hurl-form-draft
Content-Type: application/json
{"consentText":"The team reads these answers.","questions":[{"prompt":"Did you visit before?","domain":{"kind":"yesNo"},"required":true},{"prompt":"How many times?","domain":{"kind":"number","low":0,"high":100},"required":true},{"prompt":"Anything <else>?","domain":{"kind":"text","maxLength":200},"required":false}]}
HTTP 200

POST {{base_url}}/instruments/{{instrument}}/revisions
Authorization: Bearer {{owner_token}}
Idempotency-Key: hurl-form-publish
Content-Type: application/json
{"draftSequence":1,"expectedCurrentRevision":0}
HTTP 201
[Captures]
visited: jsonpath "$.definition.questions[0].id"
times: jsonpath "$.definition.questions[1].id"
remark: jsonpath "$.definition.questions[2].id"

PUT {{base_url}}/instruments/{{instrument}}/settings
Authorization: Bearer {{owner_token}}
Idempotency-Key: hurl-form-settings
Content-Type: application/json
{"voluntary":false,"retentionDays":30}
HTTP 200

POST {{base_url}}/instruments/{{instrument}}/open
Authorization: Bearer {{owner_token}}
Idempotency-Key: hurl-form-open
Content-Type: application/json
{}
HTTP 200

PUT {{base_url}}/instruments/{{instrument}}/public-access
Authorization: Bearer {{owner_token}}
Idempotency-Key: hurl-form-access
Content-Type: application/json
{"enabled":true,"allowedOrigins":["https://www.example.com"]}
HTTP 200

# The served form: consent first, one control per question, the hidden
# fields, and a policy that lets only the allowed origin frame it.
GET {{public_url}}/f/{{instrument}}/form
X-Forwarded-For: 198.51.102.1
Accept: application/json
HTTP 200
[Captures]
token: xpath "string(//input[@name='mondo_token']/@value)"
[Asserts]
header "Content-Type" == "text/html;charset=utf-8"
header "Cache-Control" == "no-store"
header "Referrer-Policy" == "same-origin"
header "Content-Security-Policy" contains "default-src 'none'"
header "Content-Security-Policy" endsWith "form-action 'self'; frame-ancestors https://www.example.com"
header "X-Frame-Options" not exists
header "Set-Cookie" not exists
xpath "string(//title)" == "Form"
xpath "count(//input[@name='{{visited}}'])" == 2
xpath "count(//input[@name='{{times}}'])" == 1
xpath "count(//textarea[@name='{{remark}}'])" == 1
xpath "string(//input[@name='mondo_revision']/@value)" == "1"
xpath "string(//input[@name='website']/@tabindex)" == "-1"
xpath "count(//script)" == 2
xpath "string(//p[@class='consent-text'])" == "The team reads these answers."
body not contains "Form suite title"
body contains "Anything &lt;else&gt;?"

# Invalid answers: the form again with a message per question and the
# entered values, escaped.
POST {{public_url}}/f/{{instrument}}/form
X-Forwarded-For: 198.51.102.2
Origin: {{public_url}}
Content-Type: application/x-www-form-urlencoded
[Options]
delay: 1100
`mondo_token={{token}}&mondo_revision=1&{{times}}=ten&{{remark}}=%22%3E%3Cscript%3Ealert(1)%3C%2Fscript%3E`
HTTP 422
[Asserts]
header "Content-Type" == "text/html;charset=utf-8"
xpath "count(//p[@class='problem'])" == 2
xpath "string(//p[@id='{{visited}}-problem'])" == "This question needs an answer."
xpath "string(//p[@id='{{times}}-problem'])" == "This answer is not in the expected form."
xpath "string(//input[@name='{{times}}']/@value)" == "ten"
xpath "string(//input[@name='mondo_token']/@value)" == "{{token}}"
xpath "count(//script)" == 2
body contains "&quot;&gt;&lt;script&gt;alert(1)&lt;/script&gt;"

# Corrected, the same token is accepted, and a retry creates nothing more.
POST {{public_url}}/f/{{instrument}}/form
X-Forwarded-For: 198.51.102.3
Origin: {{public_url}}
Content-Type: application/x-www-form-urlencoded
`mondo_token={{token}}&mondo_revision=1&{{visited}}=yes&{{times}}=3`
HTTP 200
[Asserts]
xpath "string(//h1)" == "Thank you"
body contains "Your answers were received."

POST {{public_url}}/f/{{instrument}}/form
X-Forwarded-For: 198.51.102.4
Origin: {{public_url}}
Content-Type: application/x-www-form-urlencoded
`mondo_token={{token}}&mondo_revision=1&{{visited}}=yes&{{times}}=3`
HTTP 200
[Asserts]
body contains "Your answers were received."

GET {{base_url}}/instruments/{{instrument}}/progress
Authorization: Bearer {{owner_token}}
HTTP 200
[Asserts]
jsonpath "$.visitorSubmissions" == 1

# Sooner than the minimum fill time, and with the decoy filled: the same
# confirmation, and nothing created.
GET {{public_url}}/f/{{instrument}}/form
X-Forwarded-For: 198.51.102.5
HTTP 200
[Captures]
hasty: xpath "string(//input[@name='mondo_token']/@value)"

POST {{public_url}}/f/{{instrument}}/form
X-Forwarded-For: 198.51.102.6
Origin: {{public_url}}
Content-Type: application/x-www-form-urlencoded
`mondo_token={{hasty}}&mondo_revision=1&{{visited}}=no&{{times}}=1`
HTTP 200
[Asserts]
body contains "Your answers were received."

GET {{public_url}}/f/{{instrument}}/form
X-Forwarded-For: 198.51.102.7
HTTP 200
[Captures]
decoyed: xpath "string(//input[@name='mondo_token']/@value)"

POST {{public_url}}/f/{{instrument}}/form
X-Forwarded-For: 198.51.102.8
Origin: {{public_url}}
Content-Type: application/x-www-form-urlencoded
[Options]
delay: 1100
`mondo_token={{decoyed}}&mondo_revision=1&website=https%3A%2F%2Fspam.example&{{visited}}=no&{{times}}=1`
HTTP 200
[Asserts]
body contains "Your answers were received."

GET {{base_url}}/instruments/{{instrument}}/progress
Authorization: Bearer {{owner_token}}
HTTP 200
[Asserts]
jsonpath "$.visitorSubmissions" == 1

# A forged token: the form again with a new token and the entered values.
POST {{public_url}}/f/{{instrument}}/form
X-Forwarded-For: 198.51.102.9
Origin: {{public_url}}
Content-Type: application/x-www-form-urlencoded
`mondo_token={{decoyed}}x&mondo_revision=1&{{visited}}=no&{{times}}=7`
HTTP 409
[Captures]
renewed: xpath "string(//input[@name='mondo_token']/@value)"
[Asserts]
xpath "string(//p[@class='notice'])" == "This form expired before it was sent. Check your answers and send them again."
xpath "string(//input[@name='{{times}}']/@value)" == "7"
xpath "string(//input[@name='mondo_token']/@value)" != "{{decoyed}}x"

POST {{public_url}}/f/{{instrument}}/form
X-Forwarded-For: 198.51.102.10
Origin: {{public_url}}
Content-Type: application/x-www-form-urlencoded
[Options]
delay: 1100
`mondo_token={{renewed}}&mondo_revision=1&{{visited}}=no&{{times}}=7`
HTTP 200
[Asserts]
body contains "Your answers were received."

# Fields that name no question get a generic message and are never echoed.
GET {{public_url}}/f/{{instrument}}/form
X-Forwarded-For: 198.51.102.11
HTTP 200
[Captures]
probing: xpath "string(//input[@name='mondo_token']/@value)"

POST {{public_url}}/f/{{instrument}}/form
X-Forwarded-For: 198.51.102.12
Origin: {{public_url}}
Content-Type: application/x-www-form-urlencoded
[Options]
delay: 1100
`mondo_token={{probing}}&mondo_revision=1&next=https%3A%2F%2Fevil.example&{{visited}}=no&{{times}}=2`
HTTP 422
[Asserts]
body contains "The form sent a field it does not have."
body not contains "evil.example"

# A post without an origin, and from another origin, is refused.
POST {{public_url}}/f/{{instrument}}/form
X-Forwarded-For: 198.51.102.13
Content-Type: application/x-www-form-urlencoded
`mondo_token={{probing}}&mondo_revision=1&{{visited}}=no&{{times}}=2`
HTTP 403
[Asserts]
xpath "string(//h1)" == "Not allowed"

POST {{public_url}}/f/{{instrument}}/form
X-Forwarded-For: 198.51.102.14
Origin: https://elsewhere.example.net
Content-Type: application/x-www-form-urlencoded
`mondo_token={{probing}}&mondo_revision=1&{{visited}}=no&{{times}}=2`
HTTP 403

# The owner's success page, which a query cannot change.
PUT {{base_url}}/instruments/{{instrument}}/public-access
Authorization: Bearer {{owner_token}}
Idempotency-Key: hurl-form-access-success
Content-Type: application/json
{"enabled":true,"allowedOrigins":["https://www.example.com"],"successUrl":"https://www.example.com/thanks"}
HTTP 200

GET {{public_url}}/f/{{instrument}}/form
X-Forwarded-For: 198.51.102.15
HTTP 200
[Captures]
leaving: xpath "string(//input[@name='mondo_token']/@value)"
[Asserts]
header "Content-Security-Policy" contains "form-action 'self' https://www.example.com;"

POST {{public_url}}/f/{{instrument}}/form?next=https%3A%2F%2Fevil.example
X-Forwarded-For: 198.51.102.16
Origin: {{public_url}}
Content-Type: application/x-www-form-urlencoded
[Options]
delay: 1100
`mondo_token={{leaving}}&mondo_revision=1&{{visited}}=yes&{{times}}=4`
HTTP 303
[Asserts]
header "Location" == "https://www.example.com/thanks"

# An unavailable form is the same page for a read and a post.
GET {{public_url}}/f/instrument_01h455vb4pex5vsknk084sn0zz/form
X-Forwarded-For: 198.51.102.17
HTTP 404
[Asserts]
header "Content-Type" == "text/html;charset=utf-8"
xpath "string(//p)" == "This form is not available."

POST {{public_url}}/f/instrument_01h455vb4pex5vsknk084sn0zz/form
X-Forwarded-For: 198.51.102.18
Origin: {{public_url}}
Content-Type: application/x-www-form-urlencoded
`mondo_revision=1`
HTTP 404
[Asserts]
xpath "string(//p)" == "This form is not available."

# A static page's own form, with plain posts on.
PUT {{base_url}}/instruments/{{instrument}}/public-access
Authorization: Bearer {{owner_token}}
Idempotency-Key: hurl-form-access-plain
Content-Type: application/json
{"enabled":true,"allowedOrigins":["https://www.example.com"],"plainPost":true}
HTTP 200

POST {{public_url}}/f/{{instrument}}/form
X-Forwarded-For: 198.51.102.19
Origin: https://www.example.com
Content-Type: application/x-www-form-urlencoded
`mondo_revision=1&{{visited}}=yes&{{times}}=11&{{remark}}=From+the+static+page`
HTTP 200
[Asserts]
body contains "Your answers were received."

POST {{public_url}}/f/{{instrument}}/form
X-Forwarded-For: 198.51.102.20
Origin: https://www.example.com
Content-Type: application/x-www-form-urlencoded
`mondo_revision=1&{{visited}}=yes&{{times}}=11&{{remark}}=From+the+static+page`
HTTP 200

GET {{base_url}}/instruments/{{instrument}}/progress
Authorization: Bearer {{owner_token}}
HTTP 200
[Asserts]
jsonpath "$.visitorSubmissions" == 4

POST {{public_url}}/f/{{instrument}}/form
X-Forwarded-For: 198.51.102.21
Origin: https://www.example.com
Content-Type: application/x-www-form-urlencoded
`mondo_revision=1&{{times}}=twelve-q7&{{remark}}=secret-entered-value`
HTTP 422
[Asserts]
body contains "Did you visit before?"
body contains "This question needs an answer."
body contains "How many times?"
body not contains "secret-entered-value"
body not contains "twelve-q7"

POST {{public_url}}/f/{{instrument}}/form
X-Forwarded-For: 198.51.102.22
Content-Type: application/x-www-form-urlencoded
`mondo_revision=1&{{visited}}=no&{{times}}=12`
HTTP 403

POST {{public_url}}/f/{{instrument}}/form
X-Forwarded-For: 198.51.102.23
Origin: https://www.example.com
Content-Type: application/x-www-form-urlencoded
`{{visited}}=no&{{times}}=12`
HTTP 400

# With plain posts off, a static page's post needs a token.
PUT {{base_url}}/instruments/{{instrument}}/public-access
Authorization: Bearer {{owner_token}}
Idempotency-Key: hurl-form-access-plain-off
Content-Type: application/json
{"enabled":true,"allowedOrigins":["https://www.example.com"]}
HTTP 200

POST {{public_url}}/f/{{instrument}}/form
X-Forwarded-For: 198.51.102.24
Origin: https://www.example.com
Content-Type: application/x-www-form-urlencoded
`mondo_revision=1&{{visited}}=no&{{times}}=13`
HTTP 400
[Asserts]
body contains "This form can only be sent from its own page."

GET {{base_url}}/instruments/{{instrument}}/progress
Authorization: Bearer {{owner_token}}
HTTP 200
[Asserts]
jsonpath "$.visitorSubmissions" == 4

# The same revision can switch the fixed wording without republishing.
PUT {{base_url}}/instruments/{{instrument}}/public-access
Authorization: Bearer {{owner_token}}
Idempotency-Key: hurl-form-access-japanese
Content-Type: application/json
{"enabled":true,"locale":"ja"}
HTTP 200

GET {{public_url}}/f/{{instrument}}
X-Forwarded-For: 198.51.102.30
HTTP 200
[Asserts]
jsonpath "$.locale" == "ja"
jsonpath "$.attribution" contains "フォームの所有者が閲覧します。"

GET {{public_url}}/f/{{instrument}}/form
X-Forwarded-For: 198.51.102.31
Accept-Language: en
HTTP 200
[Captures]
japanese_token: xpath "string(//input[@name='mondo_token']/@value)"
[Asserts]
xpath "string(/html/@lang)" == "ja"
xpath "string(//button[@type='submit'])" == "送信"
body contains "回答は送信後30日間保存され、その後削除されます。"
body contains "How many times?"

POST {{public_url}}/f/{{instrument}}/form
X-Forwarded-For: 198.51.102.32
Origin: {{public_url}}
Content-Type: application/x-www-form-urlencoded
[Options]
delay: 1100
`mondo_token={{japanese_token}}&mondo_revision=1`
HTTP 422
[Asserts]
xpath "string(/html/@lang)" == "ja"
xpath "string(//p[@id='{{visited}}-problem'])" == "この質問には回答が必要です。"

POST {{public_url}}/f/{{instrument}}/form
X-Forwarded-For: 198.51.102.33
Origin: {{public_url}}
Content-Type: application/x-www-form-urlencoded
`mondo_token={{japanese_token}}&mondo_revision=1&{{visited}}=yes&{{times}}=1`
HTTP 200
[Asserts]
xpath "string(/html/@lang)" == "ja"
body contains "回答を受け付けました。"
