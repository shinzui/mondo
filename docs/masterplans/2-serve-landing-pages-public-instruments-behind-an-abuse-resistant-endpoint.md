---
id: 2
slug: serve-landing-pages-public-instruments-behind-an-abuse-resistant-endpoint
title: "Serve landing pages: public instruments behind an abuse-resistant endpoint"
kind: master-plan
created_at: 2026-12-16T20:01:35Z
intention: "intention_01ma06vyhjeg8b0wqk3erey3n1"
provenance:
  created_by:
    model: "claude-fable-5-2"
    harness: "claude-code"
    at: 2026-12-16T20:01:35Z
  revisions:
    - model: "gpt-6.3-astra"
      harness: "codex-cli"
      at: 2026-12-17T00:05:24Z
      mode: "update"
      note: "Reconcile MP-1 completion, visitor retry protection and the shared acceptance gates."
    - model: "claude-opus-5-5"
      harness: "claude-code"
      at: 2026-12-17T00:13:38Z
      mode: "implement"
      note: "Start EP-1 and track child progress"
    - model: "claude-opus-5-5"
      harness: "claude-code"
      at: 2026-12-17T01:25:41Z
      mode: "implement"
      note: "EP-1 and EP-2 complete; registry and cross-plan discoveries updated"
    - model: "claude-opus-5-5"
      harness: "claude-code"
      at: 2026-12-17T02:25:48Z
      mode: "implement"
      note: "EP-1 to EP-3 complete; registry, progress and cross-plan surprises updated"
    - model: "claude-opus-5-5"
      harness: "claude-code"
      at: 2026-12-17T15:35:36Z
      mode: "update"
      note: "Owner ratified section 16; added and completed EP-6; spec gate closed"
  reviews:
    - model: "gpt-6.3-astra"
      harness: "codex-cli"
      at: 2026-12-17T00:05:24Z
      verdict: "approved"
      note: "The five work streams have clear owners and an acyclic order. The combined drill preserves independent cleanup acceptance."
    - model: "claude-opus-5-5"
      harness: "claude-code"
      at: 2026-12-17T15:48:02Z
      verdict: "changes-requested"
      note: "Boundary review of c0bf9f6..5574157 against running processes (conformance run.8jnfHi): rows 3, 9, 10 fail (drop oracle; README statements); F2 global-bucket DoS and F3 public-role write reach to fix or accept in ADR-28; see .artifacts/boundary-review/report.md"
---

# Serve landing pages: public instruments behind an abuse-resistant endpoint

This MasterPlan is a living document. The sections Progress, Surprises & Discoveries,
Decision Log, and Outcomes & Retrospective must be kept up to date as work proceeds.
If durable project context changes, update or create ADRs in docs/adr/ in the same change.


## Vision & Scope

Mondo's second use case is the form behind a landing page. A founder publishes a short
instrument, for example a name, a work email address and one question in free text, marks it
public, and puts its form on a page that is hosted somewhere else. A visitor with no account
and no invitation fills it in and submits it once. The owner reads the submission with the
instrument's other results, reviews hourly counts and can discard spam that passed
the checks. The daily cap bounds the number of responses even if automation
passes every behavioral check.

The contract is [`docs/initial-spec.md`](../initial-spec.md), sections 10 and 17.4, and
acceptance scenario 3 of its section 15. Kikan describes the same need from the platform's
side in `mori://shinzui/kikan/okf/use-cases/concepts/UC-53`.

This initiative builds on
[the invited spine](1-bootstrap-mondo-the-invited-spine-on-the-keiro-runtime.md), completed on
2026-12-16 at `c0bf9f6`. Its registry, Progress and Outcomes record all seven children
and three gates complete, including removal after projection replay. The Haskell service runs
on the Keiro runtime in six packages, with three service executables (`mondo-migrate`, `mondo-server`, `mondo-worker`), three
aggregates (Instrument, Invitation, Response), owner results under the attributed identity
policy, facts delivered to a signed webhook, and removal of responses by retention,
withdrawal and operator erasure. Every respondent it knows is either a signed-in subject or
the holder of an invitation link.

When this initiative is complete:

- A person who owns an instrument marks it public and sets the page origins that may use it.
  An agent cannot. Turning public access off again stops intake at once and closes nothing.
- A fourth executable, `mondo-public`, serves the public boundary on its own origin and port.
  It offers two operations for a public instrument, reading the form and submitting it. It
  serves no read of any response or result and no route of the authenticated API. It sets no
  cookie and ignores any cookie or bearer token it is sent. Its database role cannot read
  the tables that hold answers.
- An unknown instrument, an instrument that is not public, and an instrument that is not open
  get one identical answer. A caller over a rate limit gets one identical refusal whether or not
  the instrument exists.
- An accepted submission is one command that creates one response, already submitted,
  against the current revision. It records the revision and therefore the consent text the
  visitor saw. Each answer is checked against its question's domain, and a refusal names
  every failing question. A replay under the same key is recorded once.
- Mondo serves the form as an HTML document that the allowed origins may embed, and accepts
  the same submission as a plain HTML form post from a static page when the owner has turned
  that on. Both submit the displayed revision, including the revision of the consent text.
- Limits on rate, size and number of fields apply before any storage. A built-in automation
  check (a decoy field, a signed form token with a minimum fill time, and optional proof of
  work) drops submissions that fail behavioral checks. A dropped submission becomes no response and publishes
  no fact, and it is counted. No visitor is asked for an account, given a cookie, or sent to
  a third party, and no client address is stored or logged.
- A daily cap bounds what one instrument can accept, and with it the storage and the webhook
  facts a flood can cause. Filling the cap adds one alert to the submission fact.
  Hourly accepted counts are durable. Refusals and drops are reported on a best-effort basis.
- The owner reads visitor responses with the instrument's results. The fact published for a
  visitor's submission names the instrument and no person. Retention removes visitor
  responses as it removes any other. The operator can erase one visitor response, and the
  owner can discard one visitor response or every visitor response submitted in a time
  window, through the audited hard delete the invited spine built.

This makes acceptance scenario 3 hold with PostgreSQL and nothing else running, and it
provisionally answers open decisions 2 (the public boundary) and 5 (one service or two) of
the specification's section 16.

The following are excluded. Each is later or separate work.

- Third-party challenge services. The owner chose the built-in check on 2026-12-16.
- Public instruments under the confidential or anonymous policy. Only the attributed policy
  exists, and the specification's section 9 makes an instrument that asks for contact
  details attributed.
- Decision programs. A visitor's submission causes no model call because Mondo has no model
  call to make. The plan that adds decision programs must refuse them on a public instrument.
- The Kikan binding and everything the platform composes from a submission: a party and an
  interaction in Jinmyaku, a signal through Kizashi, conversion counts in Kansoku, and the
  endpoint's domain and network isolation in Nagare.
- Confirmation messages and double opt-in. Mondo delivers nothing, so a consumer of the fact
  that writes to the address a visitor entered owns the confirmation step.
- Recognizing two submissions as the same person. Two submissions with the same email
  address are two responses when they use distinct keys. Identical keyless plain posts
  in the same UTC hour share a derived key, as described in the Decision Log.
- Partial saves, resuming, and withdrawal for a visitor. A visitor cannot be identified again.
- Showing or hiding a question in the browser as earlier answers change, forms that span
  several pages, file uploads, translation of the form's fixed wording, and a visual builder.
- Limiter state shared between replicas. Rate limits are per process. The daily cap is the
  limit that holds across replicas and restarts.
- A typed Haskell client for the public routes, an export of responses to a spreadsheet
  format, delivery of facts to a Kafka topic, and continuous integration.
- TLS termination, a content delivery network, and protection against a network-level flood.
  The operator's reverse proxy owns those.


## Decomposition Strategy

### Domain review before generation

The [bounded-context decision](../adr/mondo-bounded-context.md) keeps three aggregates and
names public access as a later capability. This initiative adds that capability without a
fourth aggregate.

| Aggregate | What this initiative adds | Invariants |
|---|---|---|
| Instrument | Public access: whether visitors may answer, the allowed page origins, whether plain form posts are accepted, whether proof of work is required, the daily cap, and where a plain post is sent after acceptance. | Only a person who owns the instrument changes it. It can change while the instrument is open. Turning it off stops intake at the next submission. A draft or closed instrument accepts no visitor. |
| Invitation | Nothing. | A visitor has no invitation. The rules for an invited respondent do not change. |
| Response | One command that creates a visitor's response already submitted. | The stream starts in the submitted state. It pins the current revision, which the visitor acknowledged. It has no subject, no reservation, no saves and no withdrawal. One key records one response. |

For an invited respondent, Invitation owns eligibility. For a visitor, eligibility is the
instrument's own public marking and open state, read under a lock in the transaction that
appends the response. No delayed projection admits a visitor.

Limits and the automation check are policy at the edge of the service. They hold no business
state and need no aggregate. The daily cap is one count taken under a lock in the append
transaction. Discarding spam is a removal with a new cause, carried out by the procedure the
invited spine built. Hourly intake counts are an operational table that names no respondent.

Use the following cases to review each child before it is implemented. Each child records
the observed outcome of its cases in its own acceptance evidence. EP numbers in this document
name rows of this MasterPlan's registry.

| Abuse or failure | Owner and authoritative state | Required outcome |
|---|---|---|
| One address posts a form in a loop | EP-3, per-client token bucket held in memory | `429` before any database work, identical for an instrument that exists and one that does not. Nothing is stored. |
| Many addresses post one form | EP-3, global bucket and the daily cap counted in the append transaction | Accepted responses per instrument per day never exceed the cap. Each acceptance produces one submission fact. Each newly filled cap produces one alert. Webhook retries reuse delivery IDs. |
| A script fails a behavioral check | EP-3 and EP-4, decoy field, signed form token with a minimum fill time, optional proof of work | The submission is dropped and counted. No response, no fact. The reply does not differ from an acceptance. |
| A captured submission is replayed | EP-1 receipt keyed by instrument and key, EP-3 single-use token | Recorded once. Different normalized answers under the same live key record nothing. Removal leaves only a spent key until expiry. |
| An oversized body, too many fields, or a stalled sender | EP-2, bounded body and field count, idle timeout | Reject oversized input and excess fields before instrument lookup. Close idle connections. |
| A caller probes for instruments | EP-2 and EP-3 | One `404` for unknown, private, draft and closed instruments. The limiter runs before the lookup. |
| A foreign site posts for the visitor or frames the form | EP-2 and EP-4, allowed origins, no cookies | A browser on an origin that is not allowed cannot read or submit through script, and cannot frame the form. No ambient credential exists to ride on. |
| The public process is used to reach private data | EP-2, route type and database role | No private route is mounted. The role is refused on the answer tables. |
| Markup or instructions are submitted as answers | EP-4 and every reader | An answer is data. The public endpoint never shows a stored answer. It echoes only the values of the request it is answering, escaped, under a policy that runs no script from them. The README tells consumers to treat answers the same way. |
| The address of someone else is submitted | Excluded | Mondo sends nothing. The README states that the consumer owns confirmation. |
| A redirect after submission is abused | EP-1 and EP-4 | The target is set by the owner and must lie under an allowed origin. Nothing in a request chooses it. |
| Spam passes every check | EP-5, removal audit and worklist | The owner previews and discards one response or a time window. It leaves results at once and is hard-deleted. The audit names no removed data. |
| Stored submissions grow without bound | EP-1 retention, EP-3 cap | Every visitor response has a retention timer from the transaction that created it. |
| The checks themselves cost the visitor privacy | EP-3 | No cookie, no fingerprint, no third party. A client address is a key in memory and appears in no table, log or span. |

### Execution order

The five child plans form a chain of four with one branch.

The first plan is the domain. It adds public access to Instrument and the one-command visitor
response to Response, with the receipt, the fact, the projections, the owner's reads and the
retention timer. It ships a core function and no visitor-facing route, so the write path can
be proved against the database before any unauthenticated listener exists.

The second plan is a walking skeleton of the boundary: the fourth executable, its database
role, its response headers, the one refusal for every unavailable instrument, the size and
field limits, and the two operations in JSON. It settles the mechanisms the next two plans
reuse, as the invited spine's second plan did for the authenticated API.

The third plan is abuse control. It comes before the HTML form on purpose. The served form
must embed the token, the decoy field and the proof-of-work script, so building the form
first would mean building it twice. It also means no form-encoded write path exists before
the checks do.

The fourth plan serves the HTML form and accepts plain form posts.

The fifth plan is cleanup after the fact. It depends only on the first, and it can be
implemented while the second, third and fourth proceed.

Alternatives considered and rejected:

- One plan for the endpoint and its abuse controls. The boundary's isolation and the limits
  are verified by different tests and fail for different reasons. Together they would be
  the largest plan by a wide margin.
- The HTML form before abuse control. Rejected for the reason given above.
- A seventh package for the public endpoint. The specification's section 17.5 expected one.
  The standard `mori://shinzui/keiro-runtime-patterns/docs/architecture-service-packages`
  makes six application packages the ceiling for a deployed service. The endpoint is a
  second executable in `mondo-server`, built from its own internal library, and the
  dependency check proves that library cannot reach the authenticated handlers.
- A separate service with its own database. A submission is one command on Response and must
  check Instrument in the same transaction.
- Open, save and submit as three commands in one transaction for a visitor. Section 17.4
  says an accepted submission is one command that creates one response stream.
- A quarantine state that keeps suspect submissions for review. Section 10 says a submission
  that fails the automation check becomes no response. Spam that passes is discarded by
  EP-5.
- Counting refused submissions in the store one row at a time. That would let a flood write
  to the database. EP-3 flushes aggregated counts at a bounded rate, and only for instruments
  that exist.
- Putting retention for visitor responses in the cleanup plan. Every response must have a
  retention timer from the transaction that creates it, so EP-1 owns it.

### Standards and evidence

Apply `mori://shinzui/haskell-jitsurei/docs/core-standards`,
`mori://shinzui/haskell-jitsurei/docs/api-servant-routes`,
`mori://shinzui/haskell-jitsurei/docs/api-rfc9457-problem-details` and
`mori://shinzui/haskell-jitsurei/docs/api-request-logging` throughout. Use
`mori://shinzui/keiro-runtime-patterns/docs/architecture-service-packages` and
`mori://shinzui/keiro-runtime-patterns/docs/architecture-vertical-slice-modules` for
packaging and module placement, `mori://shinzui/keiro-runtime-patterns/docs/keiro-evolution-and-rollout`
and `mori://shinzui/keiro-runtime-patterns/docs/keiki-event-schema-evolution` when a child
adds a command or an enum value to an aggregate that already has history, and
`mori://shinzui/keiro-runtime-patterns/docs/config-settei-service-standard` for settings.
The browser rules in
`mori://shinzui/keiro-runtime-patterns/docs/inspection-hosting-and-browser-access` apply
here too: explicit page origins, never a wildcard, and a check on the actual request and
not only on the preflight.

Local decisions that bind this initiative:

- [Keep structured questioning in one bounded context](../adr/mondo-bounded-context.md):
  three aggregates, admission decided in the append transaction, removal as a procedure.
- [Keep Mondo packages free of Kikan bindings](../adr/3-keep-mondo-packages-free-of-kikan-bindings.md):
  the six packages and the check over declared dependencies, which EP-2 extends.
- [Configure standalone caller identity with API tokens](../adr/7-configure-standalone-caller-identity-with-api-tokens.md)
  and [Authorize instrument operations by ownership](../adr/8-authorize-instrument-operations-by-ownership.md):
  the owner check, and that an agent never holds the publish permission, which EP-1 reuses
  for marking an instrument public and EP-5 for discarding.
- [Freeze reviewed revisions and question domains](../adr/10-freeze-reviewed-revisions-and-question-domains.md)
  requires a positive retention period at opening. An open instrument may publish a new
  revision. Every representation must acknowledge the revision displayed with consent.
- [Store accepted command receipts with the append](../adr/9-store-accepted-command-receipts-with-the-append.md):
  the receipt that makes a replay record once. EP-1 adds a scope for visitors.
- [Deliver committed facts through a signed webhook](../adr/11-deliver-committed-facts-through-a-signed-webhook.md):
  facts are saved in the guarded transaction and carry no answer.
- [Deliver invitation links once](../adr/13-deliver-invitation-links-once.md): the precedent
  for one identical answer to every unusable credential.
- [Validate answers against the pinned revision](../adr/14-validate-answers-against-the-pinned-revision.md):
  the validation and path rules EP-1 applies to a submission made in one step.
- [Reserve one response per invitation](../adr/15-reserve-one-response-per-invitation.md) and
  [Disclose results from submitted response projections](../adr/16-disclose-results-from-submitted-response-projections.md):
  both assume every response has an invitation. EP-1 revises the reads for a response that
  has none.
- [Suppress and hard delete responses from a worklist](../adr/17-suppress-and-hard-delete-responses-from-a-worklist.md):
  one transaction records the audit, writes the worklist and suppresses reads. A worker then
  hard-deletes with a dedicated database login and verifies. Retention is computed from a
  stored clock, and a due response is unavailable even while workers are paused. EP-1 and
  EP-5 extend this routine and must leave each of these properties intact.
- [Proposed visitor retry rule](../adr/18-prevent-visitor-replays-after-removal.md)
  extends receipt suppression to visitor keys without keeping the removed response.

Decisions in other repositories that this initiative follows:

- `mori://shinzui/shomei/okf/adrs/concepts/ADR-15`: a forwarded client address is trusted
  only from an explicitly configured proxy, and the rightmost untrusted hop is chosen.
- `mori://shinzui/shomei/okf/adrs/concepts/ADR-5` and
  `mori://shinzui/shomei/okf/capabilities/concepts/CAP-21`: an in-process token bucket ahead
  of routing and the database, refusals that leak no existence, and a body cap. Its
  implementation is `shomei-server/src/Shomei/Server/Middleware/` in `mori://shinzui/shomei`;
  an artifact-level URI for those source files is pending.
- `mori://shinzui/jinmyaku/okf/adrs/concepts/ADR-8`: the core imports no Kikan binding.
- `mori://shinzui/kikan/okf/research/concepts/RES-8`: the evidence for Mondo's boundary.

No ADR in this repository covers the public boundary, a second deployable, abuse limits, or
HTML rendering. The initiative should produce the ADRs listed at the end of Integration
Points.


## Exec-Plan Registry

| # | Title | Path | Hard Deps | Soft Deps | Status |
|---|-------|------|-----------|-----------|--------|
| 1 | Accept one visitor submission as one response on a public instrument | docs/plans/8-accept-one-visitor-submission-as-one-response-on-a-public-instrument.md | None | None | Complete |
| 2 | Stand up the isolated public endpoint with a JSON form read and submission | docs/plans/9-stand-up-the-isolated-public-endpoint-with-a-json-form-read-and-submission.md | EP-1 | None | Complete |
| 3 | Bound public intake with limits and a built-in automation check | docs/plans/10-bound-public-intake-with-limits-and-a-built-in-automation-check.md | EP-2 | None | Complete |
| 4 | Serve the embeddable HTML form and accept plain form posts | docs/plans/11-serve-the-embeddable-html-form-and-accept-plain-form-posts.md | EP-3 | None | Complete |
| 5 | Discard visitor responses singly and in bulk | docs/plans/12-discard-visitor-responses-singly-and-in-bulk.md | EP-1 | EP-3 | Complete |
| 6 | Let an agent acting for the owner discard visitor responses | docs/plans/13-let-an-agent-acting-for-the-owner-discard-visitor-responses.md | EP-5 | None | Complete |
| 7 | Close the boundary review findings before first exposure | docs/plans/14-close-the-boundary-review-findings-before-first-exposure.md | EP-6 | None | Complete |

Status values: Not Started, In Progress, Complete, Cancelled.
Hard Deps and Soft Deps reference other rows by their # prefix (e.g., EP-1, EP-3).
A whole-child hard dependency requires that child to be Complete. If only a milestone's
accepted output is needed, name it explicitly (e.g., EP-1 M1) and explain it below.

The row number and the file number differ. EP-1 of this MasterPlan is the file
`docs/plans/8-…`, and EP-5 is `docs/plans/12-…`. Where this document means a child of the
invited spine it says so and gives the file path.


## Dependency Graph

[MP-1](1-bootstrap-mondo-the-invited-spine-on-the-keiro-runtime.md) is complete.
The starting point includes migrations through `0015-store-response-retention-clocks.sql`,
the signed webhook and the removal worker. No MP-1 milestone remains on the critical path.

EP-2 needs what EP-1 produces: the public access record on the instrument state row, the
function that reads a public form, the function that accepts a visitor's submission, the
visitor receipt scope, and the problem codes for the two.

EP-3 needs the skeleton from EP-2: the executable and its middleware stack, in which the
order of checks is fixed, the public settings record, the public route record, the request
log, and the conformance runner that starts the fourth process. It also needs EP-1's guard in
the append transaction, to which it adds the daily cap.

EP-4 needs EP-3's token issue and verification, the decoy field, the proof-of-work
parameters and the rule for a submission that carries no token. This is a hard dependency on
the whole child. The MasterPlan requires that no form-encoded write path exists before the
checks that protect it.

EP-5 needs EP-1's visitor responses and its extension of the removal routine to a response
that has no invitation. It needs nothing from EP-2, EP-3 or EP-4 and may be implemented in
parallel with them by a second contributor. Its soft dependency on EP-3 is the hourly intake
report, which is how an owner finds the window to discard. Without it the owner chooses the
window from the submission times in the results.

The last of EP-3 and EP-5 to finish owns the combined flood and discard check in
Progress. Neither waits for the other to pass its own acceptance. EP-4 reruns the
drill with HTML enabled if it lands later.

EP-6 was added on 2026-12-17, when the owner replaced the provisional person-only discard
rule. It needs EP-5 complete and nothing else.

No interleaving of milestones is required. With one contributor the registry order is the
execution order.


## Integration Points

**Public access record.** `Mondo.Instrument.PublicAccess` in `mondo-core`, the mapped value
`PublicAccess` in `domain/mondo/shared.keiro`, the command `SetPublicAccess` in
`domain/mondo/instrument.keiro`, and the column `mondo.instrument_state.public_access`, all
defined by EP-1. EP-1 defines every field now: `enabled`, `allowedOrigins`, `plainPost`,
`proofOfWork`, `dailyCap` and `successUrl`. The value is stored as versioned JSON in which an
absent field has a stable meaning. Resolve configured defaults when accepting the command
and persist them so replay cannot change policy.
EP-2 reads `enabled` and `allowedOrigins`. EP-3 reads `plainPost`, `proofOfWork` and
`dailyCap`. EP-4 reads `successUrl`. No later plan adds a command for these settings.

**Visitor submission.** `Mondo.Response.Visitor` in `mondo-core`, defined by EP-1:
`readPublicForm` and `submitVisitorResponse`, with the types `PublicForm`,
`VisitorSubmission`, `VisitorRefusal` and `VisitorAccepted`. EP-2 passes the access settings checked at the edge with the submission.
EP-1 compares them with locked authority before append, including changes made
without publishing a revision. EP-3 adds the daily cap and the cap fact inside the
guard of `submitVisitorResponse` and adds no parameter that a caller could omit. EP-4 calls
the same two functions for the HTML representation.

**Response aggregate and the respondent kind.** `domain/mondo/response.keiro` gains the
command `SubmitVisitorResponse` and the event `VisitorResponseSubmitted`, and
`domain/mondo/shared.keiro` gains the respondent kind `visitor`, all in EP-1. EP-1 also updates `domain/mondo/read-side.keiro` for the authority lookup,
the exact opaque codec checks in `scripts/check-keiro-coverage.jq` and the diagrams.
EP-1 runs `just keiro-diff` and records that existing response history replays unchanged. No other
child changes a `.keiro` member except EP-3, which adds one event to
`domain/mondo/contract.keiro`.

**Where a visitor's answer may exist.** The rule of the invited spine holds: an answer is
written to the response's own stream and to tables the removal drop registry names. The
public endpoint adds no table that holds an answer. A form token, a receipt, a counter, a
log line, a span and a problem document carry no answer and no client address.
The served form may redisplay escaped values from the same request on validation
failure. Document that distinction in section 13 before exposure. Never read
stored answers back into a public page.

**Reads that assumed an invitation.** `Mondo.Results.Reader.submittedResponses`,
`Mondo.Results.Responses` and `Mondo.Results.Progress` find responses through
`mondo.response_identity`, which is keyed by invitation. EP-1 revises them so that a visitor
response is found through `mondo.response_state`, which gains a `visitor` flag, and adds the
total `visitorSubmissions` to progress beside the three overlapping totals, which keep
counting invitations only. EP-5 proves that a discarded response leaves every one of these
reads.

**Visitor receipts.** `Mondo.Receipt` gains the actor `VisitorActor`, scoped to the
instrument, in EP-1. The key is a key the page supplies in EP-2, the token's nonce once EP-3
exists, and for a plain post without one a key EP-4 derives from the submission's content
and the hour. The receipt window must exceed the token lifetime, and EP-3 adds the
settings rule that enforces it. EP-1 removes the recoverable
receipt at suppression, leaving only a spent key through expiry as proposed in ADR-18.
EP-5 verifies that retries cannot recreate a discarded or erased response.

**Removal routine.** `Mondo.Removal` in `mondo-core`, defined by the invited spine's seventh
plan (`docs/plans/7-remove-responses-by-retention-withdrawal-and-erasure.md`). EP-1 extends `Mondo.Response.Retention`, `Mondo.Removal` and
`mondo.removal_streams` for targets without invitations. The live authority writer
schedules retention after inserting the state row, inside the append transaction.
Replay uses `projectLiveTarget` and never schedules a timer. EP-5 adds the cause `discard`, the operator's erasure of one
visitor response, and the owner's discard routes. Any child that adds a table to the
`mondo` schema names it in `removalDrops` or `removalExemptions` in the same change. EP-3's
`mondo.public_intake_counts` is an exemption.

**Fourth executable and internal libraries.** EP-2 adds to the `mondo-server` package the
internal library `http-edge` (the probe-aware listener, the request log, the problem
formatting and the body limit, moved out of the main library), the internal library
`public-endpoint` (`Mondo.Public.*`), and the executable `mondo-public`. `public-endpoint`
depends on `http-edge`, `mondo-core` and `mondo-api`, and never on the main `mondo-server`
library. EP-2 extends `scripts/CheckPortsBoundary.hs` to fail on that dependency. EP-2 owns the
shared middleware and its component checks. EP-3 and
EP-4 extend `public-endpoint` and the public contract. EP-3 also changes core admission
and adds the authenticated report.

**Order of checks at the edge.** EP-2 bounds the bytes, counts fields during bounded
decoding and retains the request for later validation. EP-3 inserts its client and
process limits after the byte limit and before field counting. Next come lookup,
origin, automation (EP-3), revision and answer validation, then guarded admission.
EP-4 uses the same sequence for form data. EP-3 tests which refusal wins, including
when the database is unavailable. Within the guard, serialize cap decisions, resolve
duplicates before rejecting for capacity and commit the increment only with a new receipt.

**Automation interface.** EP-3 owns `Mondo.Public.FormToken` and
`Mondo.Public.Automation.checkSubmission`. A valid token supplies the key. A permitted
tokenless request must supply a valid explicit key for JSON. EP-4 may derive a missing
HTML key only after normalization. EP-4 owns the HTML response policy and tests
native submission from a frame. All forms, including static copies, carry a revision.

**Public route record and OpenAPI.** `Mondo.Public.Api.PublicApi` in `mondo-api` and
`docs/openapi-public.json`, defined by EP-2. EP-3 adds fields to the form document and the
submission. EP-4 adds the HTML form and the form-encoded post as two routes beside them,
`GET` and `POST /f/{instrumentId}/form`, and fixes the reserved field names of a form post.
`just openapi` writes both documents and `just openapi-check` compares both. The
authenticated routes added by EP-1, EP-3 and EP-5 go into `Mondo.Api.ServiceApi` and
`docs/openapi.json` as before.

**Problem responses.** `Mondo.Api.Problem`. EP-1 adds `public_access_requires_person` and
`public_access_invalid`. EP-2 adds `form_not_found`, `form_changed` and
`origin_not_allowed` and uses the existing `request_too_large` for 413. EP-3 adds `rate_limited`, `form_expired` and `form_token_required`.
EP-5 adds `discard_requires_person`, `response_not_discardable`, `discard_count_changed` and
`discard_too_large`. A refusal for a visitor never carries an answer. EP-6 retires
`discard_requires_person`, since an agent acting for the owner may discard.

**Database role.** `mondo-migrations/public-grants.sql`, defined by EP-2 beside
`runtime-grants.sql` and `removal-grants.sql`. EP-3 adds the grant for its counter table.
Any child that makes the public process touch another table adds the narrowest grant there
and a test that the role is still refused on `mondo.responses`, `mondo.response_answers`,
`mondo.response_path_steps`, invitation and removal tables, `mondo.instrument_drafts`
and stored event payloads. Prove both startup and a real append without exposing
answer history. A failed isolation test blocks EP-2.

**Settings.** `Mondo.App.Settings` holds what every process shares. EP-1 adds
`limits.public-daily-cap` and its maximum there because the server validates the owner's
setting against them. EP-1 defines `MONDO_VISITOR_LOOKUP_KEY` for processes accepting
visitor writes. EP-2 supplies it to the public role test and listener. EP-2 adds `Mondo.Public.Config` for the public process: the port, the
public body limit and the field limit. EP-3 adds the trusted proxies, the rate limits, the
form-token key with its previous keys, the token's minimum and maximum age, and the
proof-of-work difficulty. EP-4 adds the endpoint's own base URL. EP-5 adds
`limits.discard-responses` to the shared settings. Each child documents its keys in
`README.md`.

**Application schema.** Migrations under `mondo-migrations/migrations/application/` with the
strict manifest. EP-1 adds `public_access` to `mondo.instrument_state`, `visitor` to
`mondo.response_state`, the widened respondent checks on `mondo.responses`, and the
`visitor` receipt scope and optional invitation on response worklist targets.
EP-3 adds `mondo.public_intake_counts`. EP-5 widens the cause and
authority checks on `mondo.removal_audit` and records the instrument of a discard there.
EP-2 adds a boolean readiness function in a migration. EP-4 changes no schema.
EP-1 establishes the migration baseline. EP-2, EP-3 and EP-5 allocate their own
migrations against the latest manifest, reconcile numbering
before applying and rerun migration and removal tests on the combined schema.

**Facts.** The `mondo` contract in `domain/mondo/contract.keiro`. A visitor's submission
publishes the existing `response.submitted` with no subject, from EP-1, with no change to
the contract. EP-3 adds `instrument.intake_limit_reached`. A dropped or refused submission
publishes nothing. A discard publishes nothing, as retention and operator erasure publish
nothing.

**Shared service files.** EP-1 owns the initial changes to `Mondo.Api.ServiceApi`,
`Mondo.Server.App`, authenticated route logging, `Mondo.Api.Problem`, shared settings,
the client, Cabal test stanzas and the removal fixtures. EP-3 and EP-5 extend them
for their routes and update the runner's log assertions. EP-2 owns the two-document
OpenAPI generator and public log templates. Regenerate both documents after merging
concurrent route changes. Each feature owner maintains its README and specification
sections. The contributor closing MP-2 checks the combined documents.

**Black-box suites.** `scripts/http-conformance` and `tests/api/run-instruments`, defined by
the invited spine. EP-1 adds the suite `public-access` against the authenticated server.
EP-2 extends `tests/api/trace-collector.py` to accept public spans and
makes the runner build and start `mondo-public` under its own role and adds the suite
`public` with the parameter `public_url`. EP-3 adds `intake` and the drill, and EP-4 adds `form`. Every suite runs against one
isolated migrated database with the real server, worker and public process. EP-5 needs no
public process: its suites run the authenticated server in process and create visitor
responses through the core function.

**Representative early checks.** EP-1 M1 proves the generated one-event history and
projection writes. M3 checks the guarded append and timer, M4 the owner's reads and
M5 deletion after replay. EP-2's first milestone proves that a guarded Response command runs
under the restricted database role, including startup without catalog registration
or direct access to the response projection. EP-3's first milestone
proves that the rate limiter refuses while PostgreSQL is unreachable, and its third that
fifty concurrent submissions cannot exceed a cap of ten. EP-4's first milestone proves that
the form-encoded body of the served form decodes to the same answers as the JSON body.
EP-5's first milestone proves that a discard of a thousand responses finishes in bounded
transactions.

Decisions that should become ADRs as the plans reach them: public access on Instrument and
who may change it (EP-1); a visitor response as one command with no invitation, and the
reads that follow (EP-1); answers to skipped questions in a one-step submission (EP-1); the
public boundary as a second executable inside six packages with its own database role
(EP-2); one answer for every unavailable form and the fixed order of checks (EP-2 and EP-3);
the built-in automation check, what a dropped submission is told, and what the checks cost a
visitor's privacy (EP-3); the daily cap and its fact (EP-3); HTML rendering and the embedding
policy (EP-4); and discarding as a removal cause held by a person who owns the instrument
(EP-5).


## Progress

EP-1, [the visitor response](../plans/8-accept-one-visitor-submission-as-one-response-on-a-public-instrument.md),
and EP-2, [the isolated public endpoint](../plans/9-stand-up-the-isolated-public-endpoint-with-a-json-form-read-and-submission.md),
are complete, and so are EP-3,
[bounded intake](../plans/10-bound-public-intake-with-limits-and-a-built-in-automation-check.md),
and EP-4, [the HTML form](../plans/11-serve-the-embeddable-html-form-and-accept-plain-form-posts.md),
and EP-5, [discarding](../plans/12-discard-visitor-responses-singly-and-in-bulk.md). EP-6,
[agent discards](../plans/13-let-an-agent-acting-for-the-owner-discard-visitor-responses.md),
was added on 2026-12-17 and is complete. Every child is complete. The endpoint remains
local until the boundary review passes. Both halves of the drill pass in conformance.
Only the boundary review gate remains open. The first review,
[REV-1](../reviews/1-boundary-review-of-the-public-endpoint-before-first-exposure.md),
requested changes. EP-7,
[closing its findings](../plans/14-close-the-boundary-review-findings-before-first-exposure.md),
is complete: each finding is fixed, or accepted in
[ADR-28](../adr/28-confine-the-public-role-per-row-and-accept-the-residual-boundary-risks.md).
A second review by a different model decides the gate.

Four gates span the initiative.

- [x] Standalone acceptance of scenario 3: with only PostgreSQL running,
      `scripts/http-conformance` passes every suite, and the `public`, `intake` and `form`
      suites together show a browser-style request with no session accepted, no cookie set,
      no response or results read offered, the same rate-limit refusal for an instrument that exists and one
      that does not, a replay recorded once, and an error per field for the served form and
      for a static page's own form.
      (2026-12-17: `run.TDmd3V` passed every suite. `public` and `form` assert no
      `Set-Cookie`, the same rate page and problem for an existing and an unknown form,
      a replay recorded once, and messages per field for the served form and by prompt
      for a static page. The public route table offers no read of a response or result.
      The browser check found no cookie in Chrome for Testing 159.)
- [ ] EP-3 runs 4,000 attempts against one instrument capped at 25. With successful
      counter flushes, reconcile all 4,000 outcomes, exactly 25 responses, 25 distinct
      submission facts and one cap alert. A genuine submission succeeds on a second
      instrument after refill. Once EP-5 is also complete, preview and discard the first
      window, verify suppression and deletion after replay, and confirm the count stays at
      25. Retrying a discarded token creates nothing. The second instrument is unaffected.
      (2026-12-17: `run.FpOEqx` and the `just check` run `run.MVZHfj`. The drill's
      `discard`, `rewind` and `replayed` phases:
      - A fresh preview counts 25; a stale count is `409`. The discard is `202` with
        count 25, and progress shows no submission at once.
      - The removal completes with no stream left. All 25 tokens answered `200` are
        retried, and all 25 are `409`, creating nothing.
      - Admissions and the report still count 25, no fact is delivered for the
        discard, and the second form keeps its response.
      - After the response projection replays from position 0, none of the 25
        identifiers is in any of 57 tables.)
- [ ] Boundary review before first exposure: a reviewer who did not write the code walks the
      abuse cases in Decomposition Strategy against the running processes, and
      `/security-review` runs over the public endpoint's changes. Findings are fixed or
      recorded as accepted risks in an ADR. `mondo-public` is deployed nowhere before this.
      (2026-12-17: Open. The author cannot be the reviewer, so this needs a person or
      session that did not write the endpoint. The evidence is ready for them:
      - The browser check reruns with `MONDO_BROWSER`.
      - The drill evidence is in `.artifacts/http-conformance/run.*`.
      - The README's Status says the process is not ready to expose.)
- [x] The specification is reconciled: sections 1.2, 10, 11, 12, 13, 16 and 17 of
      `docs/initial-spec.md` and `README.md` state what was built, and each provisional
      answer below is either ratified in section 16 or replaced.
      (2026-12-17: The text is reconciled. Sections 1.2, 10, 11, 12, 13, 16, 17.2 and 17.4
      of the specification and the README's Status, "Public forms" and "Discarding spam
      from a public form" state what was built. Section 16 lists every provisional answer,
      and open decision 5, as built and awaiting approval. Ratifying them is the owner's
      decision, so the gate stays open until the owner approves or replaces each one.
      2026-12-17: The owner approved every answer and open decision 5, the defaults as
      starting values to revisit after the first public instrument. The discard answer
      was replaced: an agent acting for the owner may discard. EP-6 built it, and the
      gate closed with EP-6's `just check` run `run.7qAueW`.)


## Surprises & Discoveries

- 2026-12-17 (EP-1): `visitor` is a read-side respondent kind only. Adding it to the shared
  `RespondentKind` enum changes the stored `ResponseOpened` payload and makes replay
  `affected`, so no later child should add it there. A visitor response is identified by
  `mondo.response_state.visitor`, never by a missing reservation.
- 2026-12-17 (EP-1): Two acceptance checks move to EP-2 because they need a route that
  accepts a visitor: the absence of visitor answers from server log lines and exported
  spans, and the owner's results over HTTP with one invited and two visitor submissions
  (`mondo-server-visitor` already proves the latter in process).
- 2026-12-17 (EP-1): Every process that accepts visitor writes needs the same
  `MONDO_VISITOR_LOOKUP_KEY` of at least 32 bytes and fails closed without it. EP-2's
  executable and its conformance runner must set it. EP-2 supplies the key source (token
  nonce, explicit key or derived) and the access snapshot it checked to
  `submitVisitorResponse`; a derived key covers the normalized answers in one UTC hour.

- 2026-12-17 (EP-2): The public role is confined by row-level security, not by grants
  alone ([ADR-22](../adr/22-serve-visitors-from-a-separate-process-under-a-restricted-role.md)).
  Keiro hydrates every command with a read that names `kiroku.events.data`, so the role
  may select events but sees none. Every later child that adds a statement to the public
  path (EP-3's limiter and cap tables, EP-4's form routes, EP-5 if it ever runs there) must
  add its grant or policy to `mondo-migrations/public-grants.sql` and extend
  `mondo-server-public-role`. A missing grant shows up only as `dependency_unavailable`
  ([FRIC-9](../friction-log/9-a-failed-guarded-response-command-reports-no-cause.md)).
- 2026-12-17 (EP-2): `Mondo.Public.App.mkPublicApp` composes request log, response
  headers, rejection formatting, body limit, then routes; EP-3 inserts its limiter between
  the body limit and the routes. The CORS grant travels through a per-request vault cell
  that `Mondo.Public.Headers` reads, so EP-4's HTML routes get the same headers by
  granting through it. `mondo-public` starts only through
  `Mondo.App.Config.withVerifiedAppConfig`, after the server has registered the catalog.
- 2026-12-17 (EP-2): The submission route receives any JSON value and reads
  `Idempotency-Key` leniently, so EP-3 can replace the required header with the token's
  nonce without changing the refusal order. `docs/openapi-public.json` marks the key
  required until then.

- 2026-12-17 (EP-3): The public middleware order is now request log, response headers,
  outcome counting, rejection formatting, body limit, rate limit, then routes
  (`Mondo.Public.App.mkPublicAppWith`). EP-4's HTML routes are counted, limited and
  checked like the JSON ones if they report their outcome through
  `Mondo.Public.Counters.reportOutcome`. A route that does not report one is counted by
  status alone. `Mondo.Public.Automation.checkSubmission` already returns
  `DeriveAfterValidation` for a tokenless form post from an allowed origin when plain
  posts are on, and EP-4 derives the key after validating the answers.
- 2026-12-17 (EP-3): A full daily cap is a thrown `429` with `Retry-After`, not a member
  of the route's `Result` union, so an HTML form page must render it from the status. The
  cap counts acceptances in `mondo.public_intake_counts`, and EP-5's discard must not
  decrease that count ([ADR-24](../adr/24-cap-a-public-instruments-daily-intake-and-announce-the-full-cap.md)).
  The drill leaves its instrument, token list and question IDs in the runner's
  scratch file `drill`, so EP-5 can add the discard half of the gate as a third phase.
- 2026-12-17 (EP-3): Under Kiroku every guarded append is serialized by the store-wide
  append lock, so per-instrument locks inside a guard are uncontended and no test can
  show they matter. EP-5's bulk discard runs in the same store and inherits the same
  ordering.
- 2026-12-17 (EP-4): `mondo-public` now requires `MONDO_PUBLIC_BASE_URL`, its own origin,
  which a post of the served form must name. Every runner that starts the process sets it.
  The public route table has `/f/{instrumentId}/form`, and the runner's log check allows
  it. A form post without `Origin` is refused, unlike a JSON post
  ([ADR-25](../adr/25-render-the-public-form-as-html-and-let-only-allowed-origins-frame-it.md)).
- 2026-12-17 (EP-4): `scripts/http-conformance` clears every `MONDO_` variable and the
  leased runner inherits nothing. An opt-in for the runner goes through the scratch
  directory, as `MONDO_BROWSER` now does
  ([FRIC-10](../friction-log/10-the-conformance-runner-drops-its-caller-s-environment-in-two-places.md),
  resolved). The browser check is opt-in, so the boundary review can rerun it against
  the same processes.
- 2026-12-17 (EP-3): FRIC-7 recurred. EP-3's migration `0019` again needed a hand-written
  file and manifest line, after EP-1's two. It costs minutes once known, and it is still
  `logged` against `mori://shinzui/pg-migrate`. It is the candidate for promotion if EP-4
  or EP-5 needs a migration
  ([FRIC-7](../friction-log/7-creating-a-migration-yields-an-unnamed-file-that-breaks-the-migrate-cli.md)).

- 2026-12-17 (EP-5): FRIC-7 cost effort under EP-1, EP-3 and EP-5, whose migration `0020`
  was again written by hand. Promoting it means filing an issue with
  `mori://shinzui/pg-migrate`, which this session did not do without the owner's word.
  The entry stays `logged` as the initiative's one recurring friction
  ([FRIC-7](../friction-log/7-creating-a-migration-yields-an-unnamed-file-that-breaks-the-migrate-cli.md)).
- 2026-12-17 (EP-5): Physical cleanup is now batched at 100 targets for every removal
  cause, and completion requeues any target an application table still names. Visitor
  retention takes the removal lock before the row lock, the order a discard uses
  ([ADR-26](../adr/26-let-the-owner-discard-visitor-responses-as-a-removal-cause.md)).
- 2026-12-17 (EP-5): The ports boundary forbids `mondo-server` tests to depend on
  `mondo-workers`. A server suite that needs a worker's effect projects with a catalog
  rebuild and calls `finishRemoval` itself, catching the response view up before each
  step because removal waits on its checkpoint.
- 2026-12-17 (EP-5): A running deployment has no rebuild command, so the drill's
  "rebuild" is a replay of the response subscription from position 0. The response view
  deduplicates a replay. The full rebuild is proven in `mondo-workers-removal`.

The 2026-12-16 review against MP-1 found three integration risks.

- `Mondo.Response.Retention` joins reservations in both the scan and the timer path.
  `Mondo.Removal.finishRemoval` selects 100 streams at a time, but `drops` locks every
  target. The visitor work must cover both retention paths and bound cleanup separately.
- `dropReceipts` deletes by response ID. Without the invited flow's spent reservation,
  deletion would let a still-valid visitor token create a second response.
- `withAppConfig` also calls `responseViewNeedsReplay` against `mondo.responses`.
  Verifying the catalog alone cannot prove that the public role can start.

Other constraints verified against MP-1 follow.

- Results and the owner's read of one response find a response through
  `mondo.response_identity`, whose primary key is the invitation. A visitor response has no
  row there, so without a change it would be accepted and never shown. Evidence:
  `submittedResponses` in `mondo-core/src/Mondo/Results/Reader.hs` and the lookup in
  `mondo-core/src/Mondo/Results/Responses.hs`. The same query hides a response whose
  `retention_due_at` in `mondo.response_state` has passed, so a visitor response needs that
  value from the transaction that creates it.
- The removal routine's request type names an invitation for withdrawal and for retention
  (`RespondentWithdrawal` and `PolicyRetention` in `mondo-core/src/Mondo/Removal.hs`), and
  the worklist table requires an invitation for each target. A visitor response has none.
- `mondo.responses` checks that the respondent kind is one of three and that only a link
  holder has no subject. `mondo.command_receipts` checks the actor kind against a fixed
  list. Both need a migration before the first visitor response can be written.
- `Mondo.App.Config.withAppConfig` registers the projection catalog in PostgreSQL at startup
  and fails the process when it cannot. A process with a narrow role may need a way to start
  that verifies and does not register.
- An event declared as `fields(Command)` copies its command. The public access settings are
  therefore one mapped JSON value, as the revision definition is, so that a field added
  later does not change the event.
- The standard for service packages caps a deployed service at six application packages,
  while the specification's section 17.5 expected a package for the public endpoint. The
  Decision Log records the choice.
- Mori indexes no HTML rendering library used by a sibling project and no standard for
  server-rendered pages. EP-4 is the first use in this family of services and records what
  it chose.
- Shomei's request limiter is deliberately in memory and per process, and it resolves the
  client address only through explicitly trusted proxies. EP-3 follows both and adds a
  durable cap because a landing page's storage, unlike a login, grows with every accepted
  request.


## Decision Log

- Decision: The initiative covers public access on an attributed instrument, the public
  endpoint with its JSON and HTML representations, abuse control, and cleanup of visitor
  responses. It excludes the items listed in Vision & Scope.
  Rationale: The project owner asked on 2026-12-16 for the landing-page use case to follow
  the invited spine and for abuse to be taken care of. Scenario 3 of the specification is
  the acceptance for the first half. Prevention, containment and cleanup are the three
  parts of the second.
  Date: 2026-12-16

- Decision (owner-approved, part of open decision 2): The automation check is built in. It
  uses a decoy field, a signed form token with a minimum fill time, and optional proof of
  work for the served form, and an origin check, the decoy field and the limits for a plain
  post. No third-party challenge is called.
  Rationale: The owner chose this on 2026-12-16. It costs a visitor no cookie, no account
  and no disclosure to another company.
  Date: 2026-12-16

- Decision (owner-approved): The owner of an instrument can discard one visitor response, or
  every visitor response submitted in a time window. The operator can do the same.
  Rationale: The owner chose this on 2026-12-16. Spam that passes the checks should not have
  to wait for the retention period.
  Date: 2026-12-16

- Decision (provisional, open decision 5): One service with two HTTP deployables. The public
  endpoint is the executable `mondo-public` in the `mondo-server` package, built from an
  internal library that cannot depend on the authenticated handlers, and connected with its
  own database role. No seventh package is added.
  Rationale: The specification proposes one service with an isolated endpoint. The package
  standard caps a service at six. An internal library gives the build-time separation a
  package would give.
  Date: 2026-12-16

- Decision (provisional): Marking an instrument public needs the publish permission, which
  an agent never holds. Public access can change while the instrument is open, unlike the
  settings fixed at opening. Turning it off is the owner's switch for stopping intake.
  Rationale: Marking an instrument public opens a write path to anyone. Closing is
  permanent, so the owner needs a way to stop a flood that closes nothing.
  Date: 2026-12-16

- Decision (provisional): A visitor's submission is validated in one step. Answers to
  questions that the computed path skips are dropped before validation and are never stored.
  Rationale: A single page shows every question, and a visitor cannot know which the path
  will skip. The invited flow refuses such an answer because it shows one question at a
  time. The same answers still produce the same path.
  Date: 2026-12-16

- Decision (provisional): A submission that fails a behavioral check (the decoy field, the
  minimum fill time, the proof of work) is answered exactly as an accepted one. A token
  that is missing, not authentic, expired, or for a revision that is no longer current gets
  a refusal a page can act on by reading the form again.
  Rationale: A distinct refusal tells an automated sender which check to defeat. A token
  problem is what a real visitor meets, and a key rotated without its predecessor must fail
  loudly and not swallow every real submission.
  Date: 2026-12-16

- Decision (provisional, part of open decision 2): Defaults are 64 KiB for a public request
  body, six submissions a minute and sixty form reads a minute for one client, twenty
  submissions a second for the whole process, a token valid from two seconds to two hours
  after issue, and 1,000 accepted visitor responses for one instrument in one UTC day. All
  are configuration.
  Rationale: Some bound must exist before the first unauthenticated route accepts input. A
  UTC day fixes the reset. Raising the cap can produce another alert when the new
  threshold is filled.
  Date: 2026-12-16

- Decision (provisional): A plain form post with no token is accepted only when the owner
  has turned it on for the instrument, and never together with proof of work. Without a key
  of its own it is recorded once for identical content in one hour.
  Rationale: A static page with no script cannot fetch a token or make a key, so its post
  passes only the origin check, the decoy field and the limits. The weaker path should be a
  choice.
  Date: 2026-12-16

- Decision (provisional): The public endpoint never shows an instrument's title. A visitor
  sees the consent text, the attribution statement, the retention period and the questions.
  Rationale: The title is the owner's working label and is already kept out of traces.
  Date: 2026-12-16

- Decision (provisional): Progress keeps its three overlapping totals for invitations and
  reports visitor submissions as a fourth, separate total.
  Rationale: A visitor was not asked. Adding visitors to the submitted total would break the
  rule that each total is a subset of the one before it.
  Date: 2026-12-16

- Decision (provisional): Discarding needs the owner as a person, applies only to visitor
  responses, publishes no fact, and does not lower the day's intake count. A window discard
  states the count it expects, taken from a preview.
  Rationale: A hard delete cannot be undone. An invited respondent's response is theirs to
  withdraw. Retention and operator erasure publish nothing either, and a consumer that kept
  a reference learns of the removal when it reads. Room freed by a discard could be filled
  by the same flood on the same day.
  Date: 2026-12-16

- Decision: The owner approved the provisional answers in specification section 16 item 2
  and open decision 5 on 2026-12-17. The defaults are approved as starting values, to be
  revisited once the first public instrument has run. The discard answer is replaced: an
  agent acting for the owner may discard a single response or a window, up to the same
  limit, and the audit records the role `owner-agent` and no identity. EP-6 builds it.
  Rationale: The owner's decision. A triage agent should be able to clear a flood. The
  previewed count still guards a window. ADR-17 keeps audits free of identities.
  Date: 2026-12-17

- Decision: REV-1's findings are closed by EP-7, added after EP-6, rather than by reopening
  EP-2, EP-3 and EP-4. Accepted risks are named in ADR-28. The boundary review gate is
  decided by a second review by another model.
  Rationale: The findings cut across three completed children, so one plan can fix them
  together and be checked against REV-1 as a whole. The first review ran on the author's
  model, so a different model checks the fixes.
  Date: 2026-12-17

- Decision: Abuse control is implemented before the HTML form, and the retention timer for
  a visitor response is set by the plan that creates the response.
  Rationale: Given under Execution order.
  Date: 2026-12-16

- On 2026-12-16 the review retained the five work streams. EP-1 owns the retry and
  retention guarantees needed by both branches. The combined discard drill belongs
  to integration so the cleanup plan remains independently testable.

- On 2026-12-16 the review proposed requiring the displayed revision on static
  forms. Inferring it from the latest publication could associate an answer with
  consent the visitor never saw. The served form uses a same-origin referrer
  policy to support the native POST. EP-4 owns browser verification.


## Outcomes & Retrospective

Revision 2026-12-16. Reconciled the handoffs with completed MP-1 and made the
role, replay, consent and flood checks explicit before implementation.
