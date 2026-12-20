POST {{base_url}}/instruments
Authorization: Bearer {{owner_token}}
Idempotency-Key: hurl-authoring-create
Content-Type: application/json
{"title":"Authoring suite","identityPolicy":"attributed"}
HTTP 201
[Captures]
instrument: jsonpath "$.instrumentId"

PUT {{base_url}}/instruments/{{instrument}}/draft
Authorization: Bearer {{agent_token}}
Idempotency-Key: hurl-authoring-draft
Content-Type: application/json
{
  "consentText": "The team reads these answers.",
  "questions": [
    {"prompt":"Would you recommend it?","domain":{"kind":"yesNo"},"required":true},
    {"prompt":"Which tool did you use?","domain":{"kind":"singleChoice","options":[{"key":"web","label":"Web"}]},"required":true,"section":{"title":"About your team"}},
    {"prompt":"How easy was it?","domain":{"kind":"scale","low":1,"high":5,"lowLabel":"Hard","highLabel":"Easy"},"required":true},
    {"prompt":"Why?","domain":{"kind":"text","maxLength":500},"required":false,"section":{}}
  ]
}
HTTP 200
[Captures]
question: jsonpath "$.definition.questions[0].id"
[Asserts]
jsonpath "$.sequenceNumber" == 1
jsonpath "$.problems" count == 0

POST {{base_url}}/instruments/{{instrument}}/revisions
Authorization: Bearer {{agent_token}}
Idempotency-Key: authoring-agent-refused
Content-Type: application/json
{"draftSequence":1,"expectedCurrentRevision":0}
HTTP 403
[Asserts]
jsonpath "$.code" == "publish_requires_person"

POST {{base_url}}/instruments/{{instrument}}/revisions
Authorization: Bearer {{owner_token}}
Idempotency-Key: authoring-revision-one
Content-Type: application/json
{"draftSequence":1,"expectedCurrentRevision":0}
HTTP 201
[Asserts]
jsonpath "$.revision" == 1
jsonpath "$.definition.questions[0].prompt" == "Would you recommend it?"

GET {{base_url}}/instruments/{{instrument}}/revisions/1
Authorization: Bearer {{owner_token}}
HTTP 200
[Asserts]
jsonpath "$.definition.questions[0].section" not exists
jsonpath "$.definition.questions[1].section.title" == "About your team"
jsonpath "$.definition.questions[3].section" exists
jsonpath "$.definition.questions[3].section.title" not exists

PUT {{base_url}}/instruments/{{instrument}}/draft
Authorization: Bearer {{agent_token}}
Idempotency-Key: hurl-authoring-draft
Content-Type: application/json
{
  "consentText": "The team reads these answers.",
  "questions": [
    {"prompt":"Would you recommend it?","domain":{"kind":"yesNo"},"required":true},
    {"prompt":"Which tool did you use?","domain":{"kind":"singleChoice","options":[{"key":"web","label":"Web"}]},"required":true,"section":{"title":"About your team"}},
    {"prompt":"How easy was it?","domain":{"kind":"scale","low":1,"high":5,"lowLabel":"Hard","highLabel":"Easy"},"required":true},
    {"prompt":"Why?","domain":{"kind":"text","maxLength":500},"required":false,"section":{}}
  ]
}
HTTP 200
[Asserts]
jsonpath "$.sequenceNumber" == 1
jsonpath "$.definition.questions[0].id" == "{{question}}"

PUT {{base_url}}/instruments/{{instrument}}/draft
Authorization: Bearer {{agent_token}}
Idempotency-Key: hurl-authoring-draft
Content-Type: application/json
{
  "consentText": "The team reads these answers.",
  "questions": [
    {"prompt":"Would you recommend it?","domain":{"kind":"yesNo"},"required":true},
    {"prompt":"Which tool did you use?","domain":{"kind":"singleChoice","options":[{"key":"web","label":"Web"}]},"required":true,"section":{"title":"About your role"}},
    {"prompt":"How easy was it?","domain":{"kind":"scale","low":1,"high":5,"lowLabel":"Hard","highLabel":"Easy"},"required":true},
    {"prompt":"Why?","domain":{"kind":"text","maxLength":500},"required":false,"section":{}}
  ]
}
HTTP 409
[Asserts]
jsonpath "$.code" == "request_key_conflict"

POST {{base_url}}/instruments/{{instrument}}/open
Authorization: Bearer {{owner_token}}
Idempotency-Key: authoring-reject-open
Content-Type: application/json
{}
HTTP 422
[Asserts]
jsonpath "$.code" == "retention_period_required"

PUT {{base_url}}/instruments/{{instrument}}/settings
Authorization: Bearer {{owner_token}}
Idempotency-Key: authoring-settings
Content-Type: application/json
{"voluntary":true,"retentionDays":90}
HTTP 200
[Asserts]
jsonpath "$.retentionDays" == 90

POST {{base_url}}/instruments/{{instrument}}/open
Authorization: Bearer {{owner_token}}
Idempotency-Key: authoring-open
Content-Type: application/json
{}
HTTP 200
[Asserts]
jsonpath "$.state" == "open"

PUT {{base_url}}/instruments/{{instrument}}/draft
Authorization: Bearer {{owner_token}}
Idempotency-Key: authoring-new-draft
Content-Type: application/json
{"consentText":"The team reads these answers.","questions":[{"id":"{{question}}","prompt":"Would you recommend the tool?","domain":{"kind":"yesNo"},"required":true}]}
HTTP 200
[Asserts]
jsonpath "$.sequenceNumber" == 2

POST {{base_url}}/instruments/{{instrument}}/revisions
Authorization: Bearer {{owner_token}}
Idempotency-Key: authoring-revision-two
Content-Type: application/json
{"draftSequence":2,"expectedCurrentRevision":1}
HTTP 201
[Asserts]
jsonpath "$.revision" == 2

GET {{base_url}}/instruments/{{instrument}}/revisions?first=1
Authorization: Bearer {{owner_token}}
HTTP 200
[Captures]
first_cursor: jsonpath "$.pageInfo.endCursor"
[Asserts]
jsonpath "$.edges[0].node.definition.questions[0].prompt" == "Would you recommend it?"

GET {{base_url}}/instruments/{{instrument}}/revisions?first=1&after={{first_cursor}}
Authorization: Bearer {{owner_token}}
HTTP 200
[Asserts]
jsonpath "$.edges[0].node.revision" == 2

GET {{base_url}}/instruments/{{instrument}}/revisions?first=1&last=1
Authorization: Bearer {{owner_token}}
HTTP 400
Content-Type: application/json
[Asserts]
jsonpath "$.code" == "mixed_pagination_directions"

PUT {{base_url}}/instruments/{{instrument}}/draft
Authorization: Bearer {{owner_token}}
Idempotency-Key: authoring-section-blank
Content-Type: application/json
{"consentText":"The team reads these answers.","questions":[{"id":"{{question}}","prompt":"Would you recommend the tool?","domain":{"kind":"yesNo"},"required":true,"section":{"title":"  "}}]}
HTTP 200
[Asserts]
jsonpath "$.sequenceNumber" == 3
jsonpath "$.problems[0].code" == "section_title_required"
jsonpath "$.problems[0].questionId" == "{{question}}"

POST {{base_url}}/instruments/{{instrument}}/revisions
Authorization: Bearer {{owner_token}}
Idempotency-Key: authoring-publish-blank-section
Content-Type: application/json
{"draftSequence":3,"expectedCurrentRevision":2}
HTTP 422
[Asserts]
jsonpath "$.code" == "definition_invalid"
jsonpath "$.errors[0].code" == "section_title_required"
jsonpath "$.errors[0].questionId" == "{{question}}"

PUT {{base_url}}/instruments/{{instrument}}/draft
Authorization: Bearer {{owner_token}}
Idempotency-Key: authoring-section-long
Content-Type: application/json
{"consentText":"The team reads these answers.","questions":[{"id":"{{question}}","prompt":"Would you recommend the tool?","domain":{"kind":"yesNo"},"required":true,"section":{"title":"aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"}}]}
HTTP 200
[Asserts]
jsonpath "$.sequenceNumber" == 4
jsonpath "$.problems[0].code" == "section_title_too_long"
jsonpath "$.problems[0].questionId" == "{{question}}"

POST {{base_url}}/instruments/{{instrument}}/revisions
Authorization: Bearer {{owner_token}}
Idempotency-Key: authoring-publish-long-section
Content-Type: application/json
{"draftSequence":4,"expectedCurrentRevision":2}
HTTP 422
[Asserts]
jsonpath "$.code" == "definition_invalid"
jsonpath "$.errors[0].code" == "section_title_too_long"
jsonpath "$.errors[0].questionId" == "{{question}}"

POST {{base_url}}/instruments/{{instrument}}/close
Authorization: Bearer {{owner_token}}
Idempotency-Key: authoring-close
HTTP 200
[Asserts]
jsonpath "$.state" == "closed"
jsonpath "$.currentRevision" == 2
