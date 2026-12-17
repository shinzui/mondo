POST {{base_url}}/instruments
Authorization: Bearer {{owner_token}}
Idempotency-Key: hurl-results-instrument
Content-Type: application/json
{"title":"Workshop results","identityPolicy":"attributed"}
HTTP 201
[Captures]
instrument: jsonpath "$.instrumentId"

PUT {{base_url}}/instruments/{{instrument}}/draft
Authorization: Bearer {{owner_token}}
Idempotency-Key: hurl-results-draft
Content-Type: application/json
{"consentText":"The workshop owner reads your feedback.","questions":[{"prompt":"Would you recommend it?","domain":{"kind":"yesNo"},"required":true},{"prompt":"What would you change?","domain":{"kind":"text","maxLength":100},"required":false}]}
HTTP 200
[Captures]
choice: jsonpath "$.definition.questions[0].id"
comment: jsonpath "$.definition.questions[1].id"

POST {{base_url}}/instruments/{{instrument}}/revisions
Authorization: Bearer {{owner_token}}
Idempotency-Key: hurl-results-publish
Content-Type: application/json
{"draftSequence":1,"expectedCurrentRevision":0}
HTTP 201

PUT {{base_url}}/instruments/{{instrument}}/settings
Authorization: Bearer {{owner_token}}
Idempotency-Key: hurl-results-settings
Content-Type: application/json
{"voluntary":false,"retentionDays":90}
HTTP 200
[Asserts]
jsonpath "$.minimumGroupSize" == 1

POST {{base_url}}/instruments/{{instrument}}/open
Authorization: Bearer {{owner_token}}
Idempotency-Key: hurl-results-open
Content-Type: application/json
{}
HTTP 200

POST {{base_url}}/instruments/{{instrument}}/invitations
Authorization: Bearer {{owner_token}}
Idempotency-Key: hurl-results-invite
Content-Type: application/json
{"subjects":[{"kind":"person","subject":"other"}]}
HTTP 200
[Captures]
invitation: jsonpath "$.members[0].invitation.invitationId"

POST {{base_url}}/my/invitations/{{invitation}}/response
Authorization: Bearer {{other_token}}
Idempotency-Key: hurl-results-response
Content-Type: application/json
{"acknowledgedRevision":1}
HTTP 200
[Captures]
response: jsonpath "$.responseId"

PUT {{base_url}}/my/invitations/{{invitation}}/response/answers
Authorization: Bearer {{other_token}}
Idempotency-Key: hurl-results-save
Content-Type: application/json
{"expectedSaveCount":0,"answers":[{"question":"{{choice}}","answer":{"kind":"boolean","value":true}},{"question":"{{comment}}","answer":{"kind":"text","value":"More practice time"}}]}
HTTP 200

POST {{base_url}}/my/invitations/{{invitation}}/response/submit
Authorization: Bearer {{other_token}}
Idempotency-Key: hurl-results-submit
Content-Type: application/json
{"expectedSaveCount":1}
HTTP 200

GET {{base_url}}/instruments/{{instrument}}/progress
Authorization: Bearer {{owner_token}}
HTTP 200
[Asserts]
jsonpath "$.asked" == 1
jsonpath "$.started" == 1
jsonpath "$.submitted" == 1
jsonpath "$.visitorSubmissions" == 0

GET {{base_url}}/instruments/{{instrument}}/invitations
Authorization: Bearer {{owner_token}}
HTTP 200
[Asserts]
jsonpath "$.edges[0].node.invitationId" == "{{invitation}}"
jsonpath "$.edges[0].node.invitationState" == "issued"
jsonpath "$.edges[0].node.participation" == "submitted"

GET {{base_url}}/instruments/{{instrument}}/results?revision=1
Authorization: Bearer {{owner_token}}
[Options]
retry: 25
retry-interval: 200
HTTP 200
[Asserts]
jsonpath "$.withheld" == false
jsonpath "$.responses" == 1
jsonpath "$.questions.edges" count == 2

GET {{base_url}}/instruments/{{instrument}}/results/questions/{{comment}}/answers?revision=1
Authorization: Bearer {{owner_token}}
HTTP 200
[Asserts]
jsonpath "$.answers.edges[0].node.answer.value" == "More practice time"
jsonpath "$.answers.edges[0].node.subject" == "other"

GET {{base_url}}/responses/{{response}}
Authorization: Bearer {{owner_token}}
HTTP 200
Cache-Control: no-store
[Asserts]
jsonpath "$.revision" == 1
jsonpath "$.subject" == "other"
jsonpath "$.path[0].questionId" == "{{choice}}"

GET {{base_url}}/instruments/{{instrument}}/responses?revision=1&first=1
Authorization: Bearer {{agent_token}}
HTTP 200
[Asserts]
jsonpath "$.revision" == 1
jsonpath "$.responses.edges[0].node.responseId" == "{{response}}"
jsonpath "$.responses.edges[0].node.respondentKind" == "person"

GET {{base_url}}/responses/{{response}}
Authorization: Bearer {{other_token}}
HTTP 404
[Asserts]
jsonpath "$.code" == "response_not_found"

GET {{base_url}}/instruments/{{instrument}}/results?revision=1
Authorization: Bearer {{other_token}}
HTTP 404
[Asserts]
jsonpath "$.code" == "instrument_not_found"
