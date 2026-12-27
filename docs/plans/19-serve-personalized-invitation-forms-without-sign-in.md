---
id: 19
slug: serve-personalized-invitation-forms-without-sign-in
title: "Serve personalized invitation forms without sign-in"
kind: exec-plan
created_at: 2026-12-27T02:44:57Z
intention: "intention_01matp4ebhe8y8byxray2nxgvt"
provenance:
  created_by:
    model: "gpt-6.3-astra"
    harness: "codex-cli"
    at: 2026-12-27T02:44:57Z
  reviews:
    - model: "gpt-6.3-astra"
      harness: "codex-cli"
      at: 2026-12-27T03:59:43Z
      verdict: "changes-requested"
      note: "Resume bypasses revision acknowledgement. Browser navigation can leak fragments on timeout, and the HTTP log check rejects /link/form."
  revisions:
    - model: "gpt-6.3-astra"
      harness: "codex-cli"
      at: 2026-12-27T03:59:43Z
      mode: "update"
      note: "Align resume and race recovery with the API, isolate private browser checks, and specify attribution, precision and route evidence."
    - model: "gpt-6.2-sol"
      harness: "codex-cli"
      at: 2026-12-27T04:28:23Z
      mode: "implement"
      note: "Implement attributed owner reads and the private invitation form with browser conformance."
---

# Serve personalized invitation forms without sign-in

This ExecPlan is a living document. The sections Progress, Surprises & Discoveries,
Decision Log, and Outcomes & Retrospective must be kept up to date as work proceeds.
If durable project context changes, update or create ADRs in docs/adr/ in the same change.
Record friction met while implementing in the friction-log bundle as it occurs (see FRICTION.md).


## Purpose / Big Picture

When a member cancels, the membership service can put a personal feedback link in its
automated email. The member opens the link on a phone, sees who can read the answers,
and answers a short questionnaire without signing in or typing an email address. An
authorized owner can match the submitted feedback to that cancellation. Someone who
receives a forwarded link can act for the recipient, so describe the result as feedback
from the holder of that member's invitation. Possession alone does not verify identity.

Demonstrate this with a trial member and a paying member. Give each an appropriate
first question, ask a follow-up only when relevant, and prove that the owner sees one
correctly attributed submission per invitation. Let the sender specify when a link
expires or rely on the service default.


## Progress

- [x] Milestone 1 (2026-12-27). Both owner reads return the submitted link’s recipient reference, including across pagination. Focused schema and definition tests, schema regeneration, and HTTP conformance verified visibility and removal with the worker paused and after cleanup.
- [x] Milestone 2 (2026-12-27). HTTP conformance and Chrome verified the fixed page, clean address, consent preview without a reservation, and one submitted response with the expected recipient reference.
- [x] Milestone 3 (2026-12-27). Chrome verified all eight question domains, decimal and scale precision, branch clearing, resume with the pinned revision, a lost save reply, concurrent edits and a late save after submission.
- [x] Milestone 4 (2026-12-27). `just check` passed with Chrome. The trial and paid fixtures each produced one attributed submission on their pinned revision. The HTTP suite verified both expiry orderings, and the browser verified uniform refusals and redacted evidence.


## Surprises & Discoveries

2026-12-26. In `tests/api/browser-check.ts`, `navigate` waits for the original
URL even after the form has removed the fragment. On timeout `until` reports the
URL and page text. An otherwise successful invitation load would fail the test and
could put the credential or answers in the evidence. Use a separate private wait.


## Decision Log

2026-12-26. Use Mondo's existing link invitation for each personal form. It already
binds one recipient to a fixed questionnaire and one response. Keep the private page on
the server that handles link credentials. The visitor service must remain unable to
read invitations or answers.

2026-12-26. Let the authenticated sender choose a published questionnaire from trusted
membership data when the cancellation occurs. This keeps billing facts outside Mondo
and makes the choice stable even if the membership changes later. Use authored
conditions for changes driven by answers. Separate questionnaires have separate
results. Combining them, evaluating arbitrary customer rules in Mondo and sending
mail are outside this change.

2026-12-26. Treat expiry as optional input under the existing finite lifetime policy.
An omitted expiry uses the effective invitation deadline or the configured default.
This preserves the expiry guarantee in section 6 of [the specification](../initial-spec.md).

2026-12-26. Use a small JavaScript page that sends the credential in the existing
header. This requires JavaScript and lets email preview tools fetch the page without
starting a response. The person must explicitly start before any answer can be saved.

2026-12-26. Require the same revision acknowledgement on Resume as on Start.
Section 13 of [the specification](../initial-spec.md) requires both. The open
operation already returns an existing draft without changing its answers.


## Outcomes & Retrospective

The private form uses the existing link response protocol. The same consent
screen precedes Start and Resume. The browser uses each confirmed server
response to replace its question path and review state. Both owner reads
disclose the recipient reference on retained attributed link-holder
submissions. See [ADR-13](../adr/13-deliver-invitation-links-once.md) and
[ADR-16](../adr/16-disclose-results-from-submitted-response-projections.md).

The [cancellation recipe](../../README.md#private-cancellation-feedback) covers
the sender’s questionnaire choice, retry and email delivery. In the final
`browser-check.json`, `invitationForm` reports two cancellation submissions,
eight question domains, one lost-reply retry, and passing conflict and privacy
checks. The HTTP fixture lease was released successfully.

FRIC-12 in `docs/friction-log/` records a fixture worker that stalled at
shutdown. A second TERM to the fixture worker let that run finish. The
friction was accepted with the observed recovery.


## Context and Orientation

Mondo is a Haskell service. An **instrument** is a reusable questionnaire. A
**revision** is a frozen published version of its questions and consent text. An
**invitation** selects that revision for one respondent. A **response** is the draft
and eventual submission reserved for that invitation. **Attributed** means the owner
may read who supplied which answers. A **recipient reference** is an opaque string the
sender can match to a member in its own records. A **link token** is the secret that
allows whoever has it to use one invitation. These two values have different jobs.

The following features are already implemented in this checkout.

[Invitation issuance](4-issue-invitations-and-links-to-a-fixed-audience.md) lives in
`mondo-server/src/Mondo/Invitation/LinkHandler.hs`. The owner calls
`issueLinkInvitation` with the request defined in `mondo-api/src/Mondo/Invitation/Api.hs`.
The database in `mondo-migrations/migrations/application/0004-store-invitation-authority.sql`
enforces one invitation per instrument and non-null recipient reference. The winning
request alone receives a token. Mondo keeps a digest, a value used to recognize the
token without retaining the secret. `mondo-core/src/Mondo/Invitation/Link.hs` defines
the token format, reference validation and `effectiveLinkExpiry`.
`mondo-core/src/Mondo/Invitation/Precondition.hs` checks whether an invitation can
still be used for outstanding work. `mondo-core/src/Mondo/Invitation/Persistence.hs`
checks the active link number, revocation and expiry against the database clock.

[Invited responses](5-collect-responses-along-condition-paths.md) already work over
JSON. `mondo-server/src/Mondo/Response/Handler.hs` resolves the `Mondo-Link` header,
previews consent and implements open, read, save and submit. The contracts are in
`mondo-api/src/Mondo/Response/Api.hs`. Preview in
`mondo-core/src/Mondo/Response/Preview.hs` leaves participation untouched.
Opening or resuming in `mondo-core/src/Mondo/Response/Opening.hs` requires the
revision the respondent saw.
`mondo-core/src/Mondo/Response/Participation.hs` distinguishes `not_started`,
`in_progress`, `submitted`, `expired` and `unavailable` in the preview.
A **reservation** is the durable association from invitation to response. It survives
a rebuild of query tables. The **path** records which questions the answers made
applicable. The server returns only currently asked questions with their prompts and
answer types, plus the first unanswered question.

[Owner results](6-serve-results-and-progress-under-the-identity-policy.md) have a gap.
`respondentDetails` in `mondo-core/src/Mondo/Response/Admission.hs` correctly gives a
link holder no signed-in subject. `submittedResponses` in
`mondo-core/src/Mondo/Results/Reader.hs` checks live state and the reservation but
selects only the worker's copy of submitted data. `responseRows` in
`mondo-core/src/Mondo/Results/Responses.hs` therefore cannot return the reference stored
on the invitation. The existing HTML page in `mondo-server/public/Mondo/Public/Html.hs`
belongs to a separate executable for uninvited visitors. It has different attribution,
validation and access rules.

The relevant architecture decisions constrain this work as follows.

[ADR-8](../adr/8-authorize-instrument-operations-by-ownership.md) limits issuance and
result reads to authorized owners acting directly or through supported delegation.
[ADR-9](../adr/9-store-accepted-command-receipts-with-the-append.md) stores a receipt
for each accepted command so a retry with the same key and input can recover it.
[ADR-10](../adr/10-freeze-reviewed-revisions-and-question-domains.md) and
[ADR-12](../adr/12-pin-invitations-to-a-fixed-audience-and-revision.md) freeze the
published content, policy and effective deadline chosen at issuance.
[ADR-13](../adr/13-deliver-invitation-links-once.md) requires one-time disclosure,
uniform refusals and fresh authorization on each operation. Owners cannot replace
links on voluntary invitations.

[ADR-14](../adr/14-validate-answers-against-the-pinned-revision.md) requires typed
answers, explicit optional blanks and clearing answers that leave the path.
[ADR-15](../adr/15-reserve-one-response-per-invitation.md) protects the single
reservation and requires acknowledgement on open and resume.
[ADR-16](../adr/16-disclose-results-from-submitted-response-projections.md)
restricts individual and list reads to visible submissions under the identity policy.
[ADR-17](../adr/17-suppress-and-hard-delete-responses-from-a-worklist.md) removes
visibility immediately, before physical deletion. A removed response leaves the
invitation spent.

[ADR-22](../adr/22-serve-visitors-from-a-separate-process-under-a-restricted-role.md)
and [ADR-28](../adr/28-confine-the-public-role-per-row-and-accept-the-residual-boundary-risks.md)
keep the visitor process and its database role isolated.
[ADR-25](../adr/25-render-the-public-form-as-html-and-let-only-allowed-origins-frame-it.md)
provides a precedent for escaping content and limiting browser resources.
[ADR-29](../adr/29-mirror-the-response-path-in-the-served-form-s-script.md) describes
the visitor page's local path calculation. The invited page uses the server's
updated questions after each save.
[ADR-30](../adr/30-group-a-revision-s-questions-into-sections-and-page-through-them-in-the-browser.md)
leaves section headings out of the invited endpoint.
[ADR-31](../adr/31-select-form-wording-by-instrument-and-fixed-pages-by-process.md)
selects the visitor form's language through public access. The private page needs
neither public access nor its settings.


## Plan of Work

### Milestone 1. Return the recipient reference with submitted feedback

Start with a failing case in `tests/api/results-acceptance.py`. Use its `setup`,
`issue_link`, `complete` and `visible` helpers to issue two links with distinct
`recipientReference` values on the same attributed instrument, submit different
answers in reverse order, and wait for the worker. Check both
`GET /responses/{responseId}` and `GET /instruments/{instrumentId}/responses?revision=1`.
Today the reference is absent. The test should pass only when the two associations are
correct on both reads. Request `first=1`, then pass the first page's
`responses.pageInfo.endCursor` as `after` with the same revision. Match each
`responses.edges[].node` by response ID to the reference and answer expected for
that invitation. Run the case from the existing `threshold` phase.

Add nullable `recipientReference` to `AttributedResponse` in
`mondo-core/src/Mondo/Results/Responses.hs` and `OwnerResponse` in
`mondo-api/src/Mondo/Results/Api.hs`. In `responseRows`, after the existing visibility
filter, left join `mondo.response_identity` on response, instrument and revision, then
`mondo.invitation_identity` on invitation, instrument and revision. Select
`recipient_ref` only when `scoped.respondent_kind` is `link-holder` and the
invitation's `identity_policy` is `attributed`. Keep the projected columns
qualified and decode the nullable column in the same position in `responseRow`
in `mondo-core/src/Mondo/Results/Responses.hs`. Pass it through the positional
constructor in `renderOwnerResponse` in `mondo-server/src/Mondo/Results/Handler.hs`. Keep
`respondentKind` equal to `link-holder` and `subject` null. This read also works for
existing retained invitations with a reference. Document that disclosure on upgrade.

Keep the reference out of answer history, progress, aggregates, webhooks, respondent
JSON and public pages. Leave the reference null for visitors, people, agents and
unreferenced links. In `tests/api/removal-acceptance.py`, add references to the
withdrawal and retention fixtures. Add a separate link-holder erasure using
`POST /operator/erasures` with `invitationId` since the current subject erasure
leaves the link holder intact. Check each association before removal. While the
worker is paused, require a direct 404 and absence from the list as soon as
withdrawal or erasure is accepted or retention falls due. Check again after
cleanup. Withdrawal and retention leave the surviving invitation spent. Operator
erasure also removes the invitation.
Preserve voluntary non-participation privacy, the list's minimum group size and the
owner's direct read of one submitted response. Regenerate the authenticated schema
and run the API and HTTP checks below. Verify that a different owner still gets 404
and that no unsubmitted answer is returned.


### Milestone 2. Open a private form directly from an email

Add `invitationFormPath :: LinkIssueResponse -> Maybe Text` in
`mondo-client/src/Mondo/Client.hs`. Return `/link/form#` followed by the newly disclosed
token only when both the link and its token are present. Test initial issue, replacement,
replay and duplicate recipient in `mondo-client/test/InstrumentClientTest.hs` against the
running service. Use an open, non-voluntary fixture and run this once under
`MONDO_RESULTS_FIXTURE` in `tests/api/run-instruments`. The suite invokes the
client several times and only the first issue discloses a token.

Other languages can use the same concatenation. The sender prepends
its configured, trusted HTTPS origin, the scheme and host serving the link routes.
Never derive the host from the incoming request. Keep the resulting URL as private as
the original token.

Expose `GET /link/form` as a fixed HTML document in `ServiceApi` in
`mondo-api/src/Mondo/Api.hs`. Reuse the `HTML` and `HtmlPage` media types from
`mondo-api/src/Mondo/Public/Api.hs` without importing the public server library. Wire
both server records in `mondo-server/src/Mondo/Server/App.hs`, the fixed route label
in `mondo-server/src/Mondo/Server/RequestLog.hs` and the operation `getInvitationForm`
in `mondo-api/src/Mondo/Api/OpenApi.hs`. Add `/link/form` to the permitted server
routes in the final log assertion in `tests/api/run-instruments`. Make an
uncredentialed request in `tests/api/invitation-acceptance.py` using `request`
with `token=None` and `raw_response=True` for HTML. Require a logged
`GET /link/form` with status 200 even on runs without a browser. Test the
HTML content type, absence of credential requirements and route separation in
`mondo-api/test/OpenApiTest.hs`. Regenerate `docs/openapi.json`. There must be no
change to `docs/openapi-public.json` or `mondo-migrations/public-grants.sql`.

Add `mondo-server/src/Mondo/Invitation/Form.hs` and
`mondo-server/assets/invitation-form.js`. Register the module and embedded source in
`mondo-server/mondo-server.cabal`. Put the script in `extra-source-files` and add
`file-embed` to the main library's `build-depends` using the existing public
component's declaration. Follow `embedStringFile` in the public HTML module.

Serve identical HTML without looking up any invitation. Keep the existing
`no-store` protection. Add `Referrer-Policy: no-referrer`,
`X-Content-Type-Options: nosniff` and a Content Security Policy, the browser rule
that restricts executable code and network destinations. Deny resources by default,
allow only the exact hashes of the bundled script and style, restrict connections to
the same origin, and forbid framing, base URL changes and native form posts. Use
plain text for all supplied content. Include a clear JavaScript-required message.
Check the response headers and identical document bytes with and without a
query string. Verify that a frame cannot display it and that the top-level page
can execute the bundled script.

The part after `#` is a [URL fragment](https://developer.mozilla.org/en-US/docs/Web/URI/Reference/Fragment).
The browser keeps it out of the request to the server. Capture it in memory, immediately
[replace the current history entry](https://developer.mozilla.org/en-US/docs/Web/API/History/replaceState)
with `/link/form`, then accept only a 43-character unpadded base64url token in the
format checked by `parseLinkToken`. The server remains authoritative. Accept no
credential or user choice from query parameters. Send the secret only as `Mondo-Link`
to fixed same-origin link API paths with cookies omitted and redirects refused. Keep
it out of page content, browser storage, diagnostics and test artifacts. Clear state
when leaving the page and prevent a restored page from showing an old response.
After refresh, include advice to reopen the email in the generic unavailable
message. Handle a second link opened in the same tab even when only the fragment
changes. Clear the previous form, ignore late replies for the old invitation and
preview the new credential before allowing any action.

Build the first browser test before expanding controls. Extend `tests/api/browser-check.ts`
with a private, one-question yes/no instrument using its owner helpers without the
public-access step. Create a fresh, isolated browser context for the invitation.
Send the real URL only to `Page.navigate`. Wait for the cleaned `/link/form` path,
empty query and fragment, and the expected screen. Give private waits and owner
calls fixed failure messages that omit URLs, bodies and browser exceptions. Force
one timeout and verify its diagnostic contains only the scenario label.

Read `GET /link/invitation` for title, consent, attribution, retention, voluntary
status and any disclosed deadline. Show these before Start. Verify that opening
the email twice leaves participation `not_started`. For that state only Start
calls `POST /link/response` with `invitation.revision` from the preview and
collection mode `form`. Save one answer, review and explicitly submit with the
contracts below. A successful submission shows a confirmation. Reopening a
submitted invitation shows confirmation without a new open or editable answers.
Run the browser check and verify one owner-visible response for the expected
reference. Use this working path for the next milestone.


### Milestone 3. Support branching, resumption and recovery

Expand `mondo-server/assets/invitation-form.js` into a keyboard-accessible form with
one question at a time, a visible Save and continue action, an explicit Skip for
optional questions, and a review screen with Edit and Submit. Focus the new prompt
or its error after each transition. Use the returned `questions`, `nextQuestion`
and `saveCount` for every step. For `in_progress`, offer Resume after consent.
Send the same `POST /link/response` as Start with a fresh key and the displayed
revision. Use the returned draft. Continue at the next unanswered question or
review when `nextQuestion` is null. Reserve `GET /link/response` for refreshing
an already acknowledged draft. A saved answer must survive reopening the email
on another device.

Use `mondo-core/src/Mondo/Instrument/Definition.hs` for question formats,
`mondo-core/src/Mondo/Response/Answer.hs` for answer formats and
`mondo-core/src/Mondo/Response/Path.hs` for blank and branch semantics. Send only
the changed question on each save. If the member changes an earlier answer, replace
the displayed path with the save result and discard stale local controls. Do not
resend answers from a branch the server cleared. Respect labels, bounds and option
keys. Preserve decimal values exactly on save and resume, including digits beyond
JavaScript's ordinary number precision. Read the response as text and preserve
numeric tokens for answers and bounds before ordinary JSON parsing can round
them. Use a text control for decimals. Emit only a validated JSON number as an
unquoted value, encoding all strings with the JSON encoder. Use the same care
for large integer scales. In the test, bypass `ownerCall`'s ordinary `JSON.parse`
for the precision check. Save `0.1234567890123456789` in a zero-to-one range,
resume, review, submit and compare the owner's raw answer as an exact decimal.
Equivalent exponent notation is acceptable.

Show validation errors from `errors` beside the relevant control, retaining the
entered value on 422. Disable repeat clicks while a request is pending. For a
dropped reply, retry the identical action with its original key. A replay in
`mondo-server/src/Mondo/Response/Handler.hs` reads the current response, so even
a successful save reply may contain another tab's later changes. Check `state`
first, then use the returned answers and count for review. Never submit a stale
review with a newer count.

On `409 response_changed` refresh the acknowledged draft and explain that it
changed. Require another explicit review before submitting. For a write that
returns `409 response_ended` or `404 link_not_found`, clear the controls and
recheck the preview once. A concurrent submission can make an outstanding write
ineligible in `mondo-core/src/Mondo/Response/Admission.hs`. Show confirmation
only on an authoritative `submitted` state. Treat a missing or invalid token,
preview 404, `expired` or `unavailable` participation alike. Clear private data
and show the generic unavailable message. Offer retry on a temporary outage.

Extend `tests/api/browser-check.ts` with a saved draft reopened in another tab,
a conflicting edit, a corrected invalid answer, an optional blank and a follow-up
that is cleared and then reintroduced. Observe the Resume POST with the pinned
revision and require the original response ID, answers and save count. Simulate
a lost save reply after the server accepts it. Check that retry increments the
count only once. Submit in one tab while another still has an edit open. A late
save must leave the submission unchanged and the losing tab read-only. Verify
every answer type against the owner's record. Include a question containing
literal markup to prove it remains text.
Run the browser check below. Passing means the member can resume and finish once,
and the stored answers and path agree with what was reviewed.


### Milestone 4. Prove and document the cancellation workflow

In `tests/api/browser-check.ts`, act as the cancellation service outside the
respondent tab. Create two private, open, attributed instruments with consent,
a positive retention period and minimum group size one. For a trial cancellation,
ask whether the member finished setup. For a paid cancellation, ask whether price
was a factor and conditionally ask what price would have worked. Use a fixed
mapping from the membership type at cancellation to the appropriate instrument ID.
For an unknown type use a preselected generic questionnaire or decline to issue.
For this fixture decline to issue. Record the chosen ID with the cancellation so a
retry uses the same target. Publish a new revision after issuing one link and show
the original recipient still sees the earlier wording. Try changing the instrument
or recipient via the URL and submitted JSON. The stored association and questions
must remain the ones selected at issuance. Also switch between the two email
links in one tab before Start and verify that only the current invitation's
consent and questions can be used. Repeat the cancellation event with its
original key and assert no second email or response.

Extend `tests/api/invitation-acceptance.py` and `tests/api/response-acceptance.py`
for lifetime and retry cases. `timestamp_in` uses the test host clock. Use
`sql` to bracket issuance with database timestamps and `eventually` to poll
`clock_timestamp()` for a short expiry. Use fresh references for each case
because an existing reference takes the duplicate path before expiry validation.
Check omitted expiry with and without a deadline. When both dates are supplied,
check both orderings. The credential keeps its requested expiry in either case.
A new issuance with a past or over-limit expiry returns `422 invalid_deadline`.
Exercise rotation, revocation and instrument closure between preview and Start,
and credential expiry between save and submit while the invitation deadline is
still in the future. Exercise the reverse order with a later credential expiry.
Require
`404 link_not_found` for each blocked operation, no reservation for blocked starts
and no owner-visible submission for blocked submits. In the browser check the
same unavailable screen for invalidated links. Retain existing rules for reading
or withdrawing a previously submitted response with a still-valid credential.

Add a cancellation recipe in `README.md` using the request and email handoff below.
Cover the sender's choice of questionnaire, secure delivery, handling a missing
token, owner lookup, JavaScript requirement and the consequences of forwarding.
Describe the deployed HTTPS origin serving only the necessary link routes to email
recipients. Keep owner and operator routes behind their existing controls. Disable
click tracking, redirects and header capture for this flow. Explain that the user
reference stays private to the sender and authorized owner, while the chosen prompts
can reveal the selected variant to anyone with the link.

Update sections 6, 7, 9 and 15 of `docs/initial-spec.md` to describe the served
invitation, the reference on attributed submissions and the acceptance example.
Keep the acknowledgement rule in section 13. Record the durable delivery and
disclosure decisions alongside ADR-13 and ADR-16 during implementation. Follow
`agents/skills/exec-plan/ADR.md` for the profiled bundle in `docs/adr/`, including its
log. Run the final gate below with a browser and retain only redacted evidence.


## Concrete Steps

Run all commands from the repository root. Enter the development environment once.

```bash
nix develop
```

At milestone 1 and again after adding the HTML route, regenerate the descriptions
of the API and run the focused checks. All four commands must succeed. Expect no
differences for generated files in `openapi-check` and no change to the public
schema or grants in the final comparison.

```bash
just openapi
cabal test mondo-api-openapi mondo-core-definition --test-show-details=direct
just openapi-check
git diff --exit-code HEAD -- docs/openapi-public.json mondo-migrations/public-grants.sql
```

After milestone 1 run the HTTP suite. It starts a temporary PostgreSQL instance,
builds and starts the server, visitor process and worker, runs the typed client
and HTTP tests, then releases the database. No live account or mail provider is
needed. The entry points are `scripts/http-conformance` and `tests/api/run-instruments`.

```bash
just http-conformance
```

Expect exit zero and a line like the following. Use the actual printed directory
to inspect `suite.log` and `lease.json` on failure.

```text
HTTP conformance evidence is in .../.artifacts/http-conformance/run.XXXXXX
```

For milestones 2 and 3, set the browser executable to an installed Chrome or
Chromium. This example uses the standard macOS location. Check it exists before
running, since an unset variable skips browser tests.

```bash
export MONDO_BROWSER="/Applications/Google Chrome.app/Contents/MacOS/Google Chrome"
test -x "$MONDO_BROWSER" && just http-conformance
```

Add an `invitationForm` result to the existing `browser-check.json` in that run's
evidence directory. Record the scenarios passed and counts only. Require an entry
for the simple case in milestone 2, then extend it with the later cases. At
milestone 4 run the full repository gate from the same shell. It includes browser
conformance when the variable is exported. Inspect that run's browser evidence too.

```bash
test -x "$MONDO_BROWSER" && just check
git diff --check
```

Both commands must exit zero. The public role, existing visitor form and invited
API tests must still pass. If the browser is absent, record the missing browser
run and leave the corresponding milestone open.


## Validation and Acceptance

The decisive test starts from two simulated emails. Each contains a single link.
Opening either in a clean browser shows consent without a login prompt. The
respondent supplies neither an account ID nor an email. Scanning the page makes
no reservation. The trial member never sees the paid question. The paying member
who selects Yes sees the price follow-up and can change to No to remove it.
After submission, wait for the worker and read each instrument's submitted responses
as the owner. Match the exact reference, instrument, pinned revision, path and
answer for each link. Poll the owner list for up to 15 seconds with the pinned
revision explicit. The worker updates this list asynchronously and the default
revision can change. Confirm collection mode `form`, null subject and one response
per invitation. A repeated issuance or a reopened submitted link leaves the counts unchanged.

With a valid link open in two tabs, let one tab save and confirm the second cannot
silently replace that answer. A link that expires while the member is filling
the form cannot submit. Malformed, unknown, expired, replaced and revoked links
show the same unavailable page. Refreshing the cleaned URL or using Back after
leaving the form must reveal no answers. With JavaScript disabled, a real email
link shows only the script requirement and makes no API calls. In that case the
fragment remains in the address bar because no script can clear it. Verify that
`GET /link/form` on the visitor server returns 404 and that neither instrument
needs public access enabled.

Inspect browser network events in memory. Only link API requests may carry the
secret, in their header. Confirm no owner authorization, cookies, credential in
an HTTP request URL, third-party requests or persisted browser storage. Check
that the browser address is clean after script initialization. Assert that logs, traces
and saved browser evidence contain no token, recipient reference or answer marker.
The existing log checks in `tests/api/invitation-acceptance.py` provide the pattern.
Keep expected secret values out of failure messages as well.


## Idempotence and Recovery

An **idempotency key** identifies one logical write across delivery retries. The
sender saves a stable opaque event key, target instrument, reference and any
absolute dates before issuing. Retry exactly that request on transport failure.
The same key with a different input conflicts while the receipt lives. A successful
replay returns no token, and a duplicate reference under a new key returns the
same invitation without a link. Neither case should trigger a broken email.
For later cancellations by the same person on the same instrument, use a separate
opaque cancellation reference that the sender maps back to the member. A stable
member-only reference deliberately limits that person to one response there.

Keep the first returned link in the sender's protected delivery queue only as long
as needed. Deduplicate sends by cancellation. If the secret was lost before it
could be queued, an authorized owner may replace an eligible non-voluntary link
with `POST /invitations/{invitationId}/links`, invalidating the previous generation.
For a voluntary invitation the existing replacement refusal stands. Surface the
delivery failure to the sender without bypassing it or inventing a new reference.

Use nonempty printable ASCII keys up to 128 characters as checked by
`parseRequestKey` in `mondo-core/src/Mondo/Receipt.hs`. The browser uses a
separate fresh key for each Start, Resume, edit and submission. If it
loses its in-memory state, the original email can resume saved work while eligible.
Never write answers on preview or restore a removed response. The plan requires
no migration, data backfill, or new privileges. Deploy the server before enabling
email generation. To pause rollout stop new sends, preserve the page for outstanding
links and revoke compromised links through the existing owner route. A server
rollback removes the page and new owner field, leaving stored responses intact.
Rerun conformance with its fresh disposable database after a failed test.


## Interfaces and Dependencies

The authenticated sender calls `POST /instruments/{instrumentId}/link-invitations`
with its owner bearer credential, `Idempotency-Key` and JSON. For a member whose
cancellation is recorded as `cancel_B42`, the complete request body can be as small
as the following.

```json
{"recipientReference":"cancel_B42"}
```

Require a nonempty opaque reference in this workflow. Existing callers may still
omit it. Mondo permits up to 256 printable characters. For a seven-day window
compute one UTC timestamp seven days after the event and use it as `expiresAt`.
Set `deadline` too if participation itself must end then even after link replacement.
When omitted, the deadline inherits the instrument default, if any. With no
`expiresAt`, use that effective deadline or `MONDO_LINK_DEFAULT_DAYS` (30).
`MONDO_LINK_MAXIMUM_DAYS` (180) bounds the chosen credential expiry. A deadline
beyond the limit requires an earlier explicit link expiry. Outstanding submissions
must satisfy both clocks. Extending a deadline alone never renews a credential.

On HTTP 201 read `invitation.invitationId`, `invitation.revision`, `link.token`
and `link.expiresAt` when available. A sender in any language can implement the
same handoff as the typed client. Here `origin` is the configured HTTPS origin
without a trailing slash and `issued` is the decoded response.

```javascript
function invitationUrl(origin, issued) {
  const token = issued.link?.token;
  return token ? origin + "/link/form#" + token : null;
}
```

The browser uses the existing APIs in this order. Start and Resume both use
the first POST below. Substitute the preview's actual `invitation.revision`,
the question identifier supplied by the server and the last returned save count.
Each write carries JSON, `Mondo-Link` and its own `Idempotency-Key`.
The reads carry only the link credential for authentication.

```http
GET /link/invitation HTTP/1.1
Mondo-Link: <token>

POST /link/response HTTP/1.1
Mondo-Link: <token>
Idempotency-Key: <open-key>
Content-Type: application/json

{"acknowledgedRevision":1,"collectionMode":"form"}

PUT /link/response/answers HTTP/1.1
Mondo-Link: <token>
Idempotency-Key: <save-key>
Content-Type: application/json

{"expectedSaveCount":0,"answers":[{"question":"<question-id>","answer":{"kind":"boolean","value":true}}]}

POST /link/response/submit HTTP/1.1
Mondo-Link: <token>
Idempotency-Key: <submit-key>
Content-Type: application/json

{"expectedSaveCount":1}
```

Each successful operation above returns 200. Submit only after the member reviews
the current saved response. For a skipped optional answer send `blank` set to true
instead of `answer`. Map yes/no to `boolean`, single choice to `option` with one
key, multiple choice to `options` with a list of distinct keys, scale to `scale`,
decimal to `number`, calendar day to `date` and either text domain to `text`.

Use the current Haskell packages, existing PostgreSQL storage and worker, and
the repository's Bun-driven browser harness. No new identity provider, external
membership lookup or mail service belongs in the runtime. This standalone plan
has no pending parent milestone.


## Revision Notes

2026-12-26. Corrected Resume to acknowledge consent, separated private browser
checks from diagnostics that expose form data, and made route, attribution,
precision and retry checks reproducible against the current service.
