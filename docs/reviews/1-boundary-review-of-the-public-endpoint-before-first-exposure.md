---
type: Review
title: "Boundary review of the public endpoint before first exposure: changes requested"
description: "A model reviewer attacked mondo-public and visitor discards against running processes at 5574157; eleven of fourteen abuse cases pass, a dropped submission is distinguishable, two README statements are missing, and the global bucket and the public role's write reach must be fixed or accepted."
generated:
  by: "claude-code/claude-opus-5-5"
  at: "2026-12-17T18:03:50Z"
reviewId: REV-1
subject: "mori://shinzui/mondo"
subjectKind: component
component: mondo-public
reviewedSha: "5574157f0395d53db4bc46daf8a063d36adf27b3"
coverage: full
reviewedAt: "2026-12-17T15:48:02Z"
reviewerKind: model
reviewer: "process:claude-code"
provider: anthropic
model: claude-opus-5-5
effort: unspecified
outcome: changes-requested
dimensions:
  - security
  - correctness
  - documentation
  - test-coverage
produced:
  - "mori://shinzui/mondo/plans/14-close-the-boundary-review-findings-before-first-exposure"
  - "mori://shinzui/mondo/okf/adr/concepts/ADR-28"
context: "A fresh Claude Code session that had not written the code, on the same model as the author. The whole public endpoint (the mondo-public executable and the http-edge and public-endpoint libraries of mondo-server, its grants and migrations) was introduced in c0bf9f6..5574157 and examined in full; the visitor discard routes of mondo-server were examined only as abuse-table row 12. Scope was the abuse table of mori://shinzui/mondo/masterplans/2-serve-landing-pages-public-instruments-behind-an-abuse-resistant-endpoint plus a /security-review-style code review of c0bf9f6..5574157. HEAD moved from 1e91992 to 5574157 during the review; rows 1-11, 13 and 14 were attacked on 1e91992's binaries, whose code 5574157 does not touch, and row 12 and the drop oracle were repeated on 5574157. The slash command could not run without an origin remote, so an independent agent ran the same review."
---

# Boundary review of the public endpoint before first exposure

The reviewer filed this report at `.artifacts/boundary-review/report.md`. It is kept here
as written, with links made repository-relative. The verdict: **changes requested.** Row 3
fails because a dropped submission can be told apart from an accepted one. Rows 9 and 10
fail only on missing README statements. Findings F2 and F3 should be fixed or explicitly
accepted in ADR-28 before exposure.

## How I tested

- **Conformance.** `MONDO_BROWSER="/Applications/Google Chrome.app/Contents/MacOS/Google Chrome" nix develop -c ./scripts/http-conformance` passed as **`run.8jnfHi`** (exit 0, `LeaseReleased`). Browser: Chrome/159.0.8154.59. `browser-check.json` reports framing allowed only from the allowed origin, a cross-origin frame blocked by `frame-ancestors`, proof of work solved, static posts handled, and no cookies. The drill reports 3,947 `429`, 25 accepted, 25 facts, 1 limit alert, and 25 discarded with nothing left in 57 tables.
- **My own harness.** I did not use process-compose, which starts only PostgreSQL. I used a separate PostgreSQL with `log_statement=all` and the role on every log line, so every SQL statement and its parameters were visible. On it ran `mondo-server` (runtime role), `mondo-worker` (runtime and removal roles) and `mondo-public` (the role from `public-grants.sql`), started the way `tests/api/run-instruments` starts them. The public process ran with no trusted proxy for the forwarded-header checks, and trusting `127.0.0.1/32` elsewhere so that each request could name its own client in `X-Forwarded-For`. Every attack script is in [`tests/security/boundary-review/`](../../tests/security/boundary-review/), named in each row below.

## Abuse table

### 1. One address posts a form in a loop — **PASS**

- Tried (`rate.py`): one client sent 6 submissions, then 20 to an existing instrument, 20 to an unknown one, and 5 HTML posts to a private one. Then I made the database unreachable for the public role (`ALTER ROLE mondo_public NOLOGIN` plus terminating its backends) and repeated it.
- Result: every refusal was `429 rate_limited` with `Retry-After`. Status, headers and body were byte-identical for the existing and the unknown instrument. The HTML route gets the fixed 429 page. PostgreSQL logged **0 statements by `mondo_public`** while the refusals were given. With the database unreachable, a fresh client got `503`, and the same client was refused `429` after six attempts, so the limiter needs no database.
- Code: `Mondo.Public.App` composes `bodyLimit` and then `rateLimit` before the routes, and `rateLimit` uses only the peer, the headers and the method (`mondo-server/public/Mondo/Public/RateLimit.hs:125-138`).

### 2. Many addresses post one form — **PASS** (see F2)

- Tried (`cap.py`): an instrument with `dailyCap: 5` and 30 valid tokens, submitted concurrently in two waves of 15, each from its own client.
- Result: exactly **5 accepted and 25 `429 rate_limited`**, each refusal with `Retry-After` until midnight UTC. The owner sees 5 visitor submissions. `fact_deliveries` holds 5 `response.submitted` with 5 distinct delivery IDs and **one** `instrument.intake_limit_reached` (`{"cap":5,"date":…}`). No fact contains an answer or an address. A retry of an accepted token after the cap is full still answers `200 received`. Webhook retries resend the stored body whose `eventId` is the delivery ID. The drill in `run.8jnfHi` confirms 25/25/1 at scale.
- The cap itself holds. F2 is about the process-wide bucket that comes before it.

### 3. A script fails a behavioral check — **FAIL** (F1)

- Tried (`oracle.py`, and the same by HTML post on `5574157`): one submission that waits past the minimum fill time, one sent at once, and one with the decoy filled. After each, the same token was sent again with different answers.
- Result: the first replies are byte-identical (`200 {"status":"received"}`, same headers), and nothing is stored for the drops. But a drop leaves the token's nonce unspent:
  - After a real acceptance, the retry gets **`409 request_key_conflict`**.
  - After a drop, the retry gets **`200`** and is **accepted**. The owner's count went from 3 to 9 when the three dropped tokens of this test and the timing test were reused.
  - Latency differs too: an acceptance takes 4–15 ms, a drop 0.8–2.8 ms (`oracle.py`, timing block).
- So one extra request, or the latency of one, tells an automated sender which check it failed, which is what the Decision Log meant to prevent. A token dropped for filling too fast can then be resubmitted after the wait.

### 4. A captured submission is replayed — **PASS**

- Tried (`replay.py`): the same token and body sent twice, then with the answers reordered, then with different answers. Also a token from another instrument, a token with a flipped nonce byte, a garbled signature, an empty token, a null token, a body revision that differs from the token's, and a tokenless `Idempotency-Key` with plain posts off.
- Result: the identical body and the reordered body were recorded once (count +1), and different answers got `409 request_key_conflict`. The token of another instrument, the tampered token, the garbled one and the empty string got `409 form_expired`. Null got `400 form_token_required`, the revision mismatch `409 form_changed`, and the tokenless key `400 form_token_required`.
- After removal (`discard.py`, last block): a response was discarded and the worker reported `complete`. The stream and the state row are gone. The same token then got `409 request_key_conflict` with the same answers and with different ones, and progress stayed at 0. Only the spent key remains, as ADR-18 proposes.

### 5. Oversized body, too many fields, stalled sender — **PASS**

- Tried (`size.py`):

  | Request | Result |
  |---|---|
  | 70 KB JSON or form body with a declared length (existing and unknown instrument) | `413 request_too_large`; the form path gets the fixed 413 page |
  | 201 JSON answer entries, unknown instrument | `400` (200 entries give `404`, so the count runs before the lookup) |
  | 201 form fields, a repeated reserved field or invalid UTF-8, unknown instrument | `400` |
  | 70 KB chunked body | `400 invalid_request` before the lookup (nit N1) |
  | 9 KB of headers | `400` |
  | 30,000-deep nested arrays | parsed in 10 ms |
  | `revision: 1e1000000000` | refused by aeson's exponent guard |
  | `text/plain` and `multipart` bodies | `415` |

- Slow senders: one header byte every 3 s was closed after 16 s, a valid JSON or form body trickled at 20 bytes every 3 s was closed after 15 s, and an idle connection after 15 s. These are Warp's 15 s timeout and slowloris threshold.

### 6. A caller probes for instruments — **PASS** (see F6)

- Tried (`probe.py`): JSON read, HTML read, `OPTIONS`, JSON post, form post, `HEAD` and `PUT` against private, draft, public-off, closed, unknown and malformed identifiers.
- Result: for every route, all six unavailable kinds gave byte-identical status, headers (minus `Date`) and body: `404 form_not_found`, the fixed 404 page, or `405` alike. The limiter runs before the lookup (row 1).
- Timing: over 1,500 interleaved loopback samples, unknown has a median of 182 µs against 190–197 µs for private, closed and off. A single sample classifies only 61% correctly. Low (F6).

### 7. A foreign site posts for the visitor or frames the form — **PASS**

- Tried (`origin.py`): reads and preflights from the allowed origin, a foreign origin, `null`, an `http` downgrade and a suffix lookalike (`good.example.evil.example`). A JSON post with a valid token from a foreign origin. Form posts from a foreign origin, from `Origin: null`, without `Origin`, and as `text/plain`. Cookie and bearer headers sent to the public process.
- Result:
  - `Access-Control-Allow-Origin` appears only for an allowed origin, never as `*` and never with credentials.
  - A preflight from a foreign origin answers `204` with no allow headers.
  - A JSON post from a foreign origin gets `403 origin_not_allowed`. Form posts from a foreign origin, `null` or no origin get `403`, and `text/plain` gets `415`.
  - No `Set-Cookie` anywhere, and cookie and bearer headers change nothing.
  - The served form has `frame-ancestors https://good.example`, `form-action 'self'`, and a hash-only `script-src` and `style-src`. Chrome blocked a cross-origin frame in `run.8jnfHi`.

### 8. The public process is used to reach private data — **PASS** for the stated outcome; see F3

- Routes: every path in `docs/openapi.json`, with GET or POST and the owner's bearer token, gave `404 route_not_found` from the public port. So did traversal paths, `/openapi.json` and `/metrics`. Only `/health/live` and `/health/ready` answer.
- Role (`role.sh`, `role2.sh`, run as `mondo_public` after `ANALYZE`):
  - `mondo.responses`, `response_answers`, `response_path_steps`, `response_identity`, `invitation_identity`, `instrument_drafts`, `removal_audit` and `removal_streams` all give **permission denied**.
  - `kiroku.events` shows 0 rows, `pg_stats` shows nothing for it, and `INSERT … RETURNING data` is refused by RLS.
  - Every table the role can read was searched for the invited marker answer, the visitor answers and the instrument titles: **0 hits**.
  - `response_state` and `timer_targets` show visitor rows only.
- But the role can read and write well beyond what it needs (F3).
- `scripts/CheckPortsBoundary.hs` forbids the `public-endpoint`, `http-edge` and `mondo-public` components from depending on the main library, the workers or the client.

### 9. Markup or instructions submitted as answers — **FAIL (README only)**; the code passes

- Tried (`echo.py`): a served-form post with `"><script>…</textarea><img onerror>` in free text and an attribute-breaking value in the email field. The owner's prompt and consent also contained markup.
- Result: everything is entity-escaped in the `422` page, both in the `<textarea>` body and in `value="…"`. The only `<script>` is the hashed `work.js`, which writes only `textContent` and a hidden value. The CSP allows no other script. The static-page error lists prompts and echoes no value. The JSON document returns definitions as data under `nosniff`.
- Gap: the required outcome says "The README tells consumers to treat answers the same way." The README has no such statement.

### 10. The address of someone else is submitted — **FAIL (README only)**

- Required: "Mondo sends nothing. The README states that the consumer owns confirmation."
- Mondo sends nothing; no route or worker writes to a visitor's address. But the README says only that Mondo "delivers no notifications" (line 54). It never says that a consumer who writes to an address a visitor entered owns confirmation or double opt-in.

### 11. A redirect after submission is abused — **PASS**

- Tried (`redirect.py`): 18 success URLs through the owner API.
- Refused with `422`: a lookalike host, `user@host`, `\@`, `%2F@`, scheme-relative, `javascript:`, `http:`, a non-default port, CR LF, a tab, and over 2,048 characters.
- Accepted, all on the allowed host: a path, `%0d%0a` kept encoded, a fragment, a query, `/../@…`.
- An agent gets `403` and another owner `404`. A success URL outside the allowed origins gets `422`.
- A post carrying `successUrl` in the body is refused as an unknown field. One carrying it in the query string, or with a foreign `Referer`, redirects `303` to the stored URL only. The target comes only from `current.access.successUrl` (`mondo-server/public/Mondo/Public/Handler.hs:316-320`).
- Functional nit N2: `https://GOOD.EXAMPLE/…` and `https://good.example:443/…` are accepted but never used.

### 12. Spam passes every check — **PASS**, re-tested at `5574157`

- At `1e91992` (`discard.py`):

  | Case | Result |
  |---|---|
  | The owner's agent | `403 discard_requires_person` |
  | Another owner, on the owner's instrument | `404` |
  | Another owner's response under the owner's own instrument path | `404 response_not_found` |
  | The owner's response under another owner's instrument path | `404` |
  | An invited response on the owner's own instrument | `409 response_not_discardable` |
  | A stale window count | `409 discard_count_changed` |
  | A window ending in the future | `400` |
  | A preview | counts visitor responses only |
  | Owner discards | `202`; progress drops to 0 at once |
  | Discard status read by another owner, or under another instrument | `404` |
  | `POST /operator/erasures` by a non-operator | `403` |
  | Operator erasure of an invited response by `responseId` | removes nothing |

- At `5574157`: the owner's agent may now discard (`202`), and the audit records `owner-agent` with the instrument and no identity. The owner's agent still gets `404` on another owner's instrument, its preview or another owner's response, and `409` on an invited response. Another person gets `404`.
- The audit row is `(removal_id, discard, owner|owner-agent|operator, started, completed, count, instrument)`, with no removed data. Deletion after the worker finishes is shown in row 4.
- An operator-flagged agent token (`operator: true`, acting for another owner) discards on any instrument (`202`). That is consistent with operator erasure but worth knowing (I3).

### 13. Stored submissions grow without bound — **PASS**

All 12 visitor responses in my database have a non-null `retention_due_at` (submission + 30 days, the instrument's period) and a `timer_targets` row. Both are written in the append transaction (`Mondo.Response.Visitor.submitVisitorResponse`), and the drill's discard and replay phases pass.

### 14. The checks themselves cost the visitor privacy — **PASS**

- Searches covered every test client address (`198.51.100.*`, `203.0.113.*`, `192.0.2.*`, `2001:db8:…`, random `10.*`), the string `X-Forwarded`, and every submitted answer.
- My harness: **0 hits** in a full data dump of `mondo`, `keiro` and `kiroku`, in the public, server and worker logs, and in **every SQL statement and bound parameter PostgreSQL received**.
- `run.8jnfHi`: 0 hits in the logs, spans (`*.otlp`), `postgres.log` and `webhook.jsonl`.
- Log lines carry only `event, method, route (template), status, duration_us, trace_id, span_id`, and the caller's trace context is ignored. Span attributes are `http.*`, `keiro.*`, `db.system.name` and `code.*`.
- No cookie. The page loads nothing (`default-src 'none'`), uses no third party and has no fingerprinting script.

## Further findings, by severity

### F1 — Medium: a dropped submission is distinguishable, and its token stays usable (row 3)

- Where: `mondo-server/public/Mondo/Public/Automation.hs:95,109-112` returns `Drop` without spending anything. `mondo-server/public/Mondo/Public/Handler.hs:123-128` (JSON) and `:209-214` (HTML) answer as received and return before `submitVisitorResponse`, so the nonce never reaches `mondo.command_receipts`.
- Reproduce: `tests/security/boundary-review/oracle.py`.
  1. Read the form and submit at once, which is too fast.
  2. Submit the same token again after 2 s with other answers: `200`, accepted.
  3. Do the same after a genuine acceptance: `409 request_key_conflict`.
  4. Latency: accept 4–15 ms, drop about 1 ms.
- Suggested fix:
  - Remember dropped nonces in memory for the token's maximum age, bounded like the limiter's map, and treat any later submission with that nonce as a drop. This adds no database write per drop.
  - Pad a drop's reply to the latency of an acceptance, for example a randomized delay drawn from recent acceptance timings.
  - Alternatively accept the risk in ADR-28, noting that the decoy and the fill time are cheap to learn anyway. The plan says the opposite, so this is the owner's call.

### F2 — Medium: one IPv6 /56 or about 200 IPv4 addresses deny every public form

- Where: `mondo-server/public/Mondo/Public/RateLimit.hs:90-105`, where one process-wide submission bucket (`globalSubmissionsPerSecond`, 20) is spent before routing, for any instrument, existing or not. `mondo-server/public/Mondo/Public/ClientKey.hs:22-25,80-83` keys IPv6 per /64.
- Reproduce: `tests/security/boundary-review/global.py`, with the public process trusting the loopback proxy as it would trust a real one.
  1. 256 `/64`s of one `/56` post to an **unknown** instrument for 6 s.
  2. 256 × 6/min of refill is 25.6/s, more than 20/s.
  3. Five distinct visitors on another tenant's **public** instrument all got `429`.
  - The same needs about 200 IPv4 addresses. Residential and cloud IPv6 allocations are commonly /56 or /48.
- Suggested fix, any of:
  - Key IPv6 hierarchically, with buckets per /64 and per /48 (or /56).
  - Divide the global budget so that one instrument path cannot take all of it, for example a per-instrument-path bucket checked before the global one.
  - Accept it in ADR-28 and require a proxy-level limit per network prefix in the deployment notes. The MasterPlan excludes network floods, but this needs neither a flood nor more than one small allocation.

### F3 — Medium (defense in depth): the public role can change rows it never needs

- Where: `mondo-migrations/public-grants.sql:33-35,39,41,46`. ADR-22 and the script's header say that where a privilege "would also expose or change other rows, row-level security confines the role". That holds for `instrument_state`, `response_state`, `timer_targets` and the receipts' reads. It does not hold for `kiroku.streams`, `kiroku.stream_events`, `kiroku.events` (INSERT), `keiro.keiro_timers` and `keiro.keiro_outbox`.
- Reproduce: `tests/security/boundary-review/role3.sql`, as `mondo_public`, each block rolled back.
  1. Updated a **private** instrument's stream version and `$all`, inserted an event with a client-chosen ID, and linked it into both streams (`forged … linked: 2`).
  2. `UPDATE keiro.keiro_timers SET fire_at='infinity'` changed **15** rows, every retention timer including invited respondents'.
  3. `UPDATE keiro.keiro_outbox SET status='published'` changed **37** rows, every pending webhook delivery of every tenant.
  4. `DELETE FROM mondo.command_receipts` deleted **11** visitor receipts, the spent keys that stop retries after a discard.
  5. The role can also set any instrument's day count to its cap.
  6. `UPDATE mondo.instrument_state SET public_access=…` was refused, correctly.
- Reads beyond need: every row of `mondo.instrument_state`, which names every instrument's owner, private ones included, and every published definition in `mondo.revisions` and `mondo.question_domains`, private instruments included. None holds answers. The outbox carries delivery IDs only, and timers are opaque.
- The independent review adds two more write paths. UPDATE on `kiroku.streams` can set `deleted_at` on any stream, and UPDATE on `keiro_outbox` can rewrite `payload_bytes`. It also notes that `mondo-server/test/PublicRoleTest.hs` tests none of these tables.
- Impact: none without a compromised public process. But the separate role exists to bound that compromise. As granted, a compromised process can forge or hide history for any aggregate, postpone retention for everyone, and suppress or redirect every webhook.
- Suggested fix:
  - Restrictive policies for `mondo_public` on `kiroku.streams` (`category = 'response' OR stream_id = 0`), `kiroku.stream_events` (WITH CHECK `category = 'response'`) and `kiroku.events` (INSERT WITH CHECK on the visitor submission's event type).
  - On `keiro.keiro_timers` and `keiro.keiro_outbox`, confine UPDATE to rows the same transaction created, or to `process_manager_name = 'response-retention'` and fact deliveries for visitor responses, or remove UPDATE if the upsert allows it.
  - On `command_receipts`, allow DELETE only of expired rows.
  - A `SELECT` policy on `instrument_state` limited to `public_access->>'enabled'`, with `revisions` and `question_domains` joined to it.
  - Alternatively, move the visitor append into one `SECURITY DEFINER` function.
  - Extend `mondo-server-public-role` with these negative cases.

### F4 — Low: one unparsable `X-Forwarded-For` hop discards the whole header

- Where: `mondo-server/public/Mondo/Public/ClientKey.hs:57-58`. `traverse parseHop` fails on any hop, including the client-controlled ones on the left, and the key falls back to the proxy's address.
- Reproduce (curl block in the row 1–2 session, trusting `127.0.0.1/32`):
  1. Seven posts with `X-Forwarded-For: unknown, 192.0.2.5` were refused on the 7th.
  2. The same client as plain `192.0.2.5` still had its own six.
  3. An unrelated visitor behind a Squid-style `unknown, 198.51.100.9` was refused at once, because it shares the proxy's bucket.
- Fix: walk from the right, stop at the first hop that is not a trusted proxy, and never parse anything to its left. If that hop is unparsable, use a key for it rather than the proxy's.

### F5 — Low: invented identifiers wipe the best-effort intake counts

- Where: `mondo-server/public/Mondo/Public/Counters.hs:138-141,156-166`. Counts are buffered under any identifier that parses, before anything knows whether it exists, and only 1,000 identifiers fit per 10-second interval.
- Reproduce (counter block): 1,120 `GET /f/<real prefix + random tail>` (all `404`), then 10 reads of a real public instrument in the same interval. In 3 of 3 trials, **0 of 10** reads were stored, against 10 of 10 without the flood.
- Accepted counts are unaffected, since they are written in the append transaction. The plan calls the rest best-effort.
- Fix: buffer only outcomes the handler reports for a form it found, and count everything else once under no instrument. Or accept the risk.

### F6 — Low: an unknown instrument answers about 10 µs faster

- Where: `mondo-core/src/Mondo/Response/Visitor.hs:94-100`. A missing authority row skips the row lock and its work.
- Reproduce: the timing block above, `probe.py`.
- Accept as risk: identifiers are 128-bit TypeIDs, the gap is far below network jitter, and reads are limited to 60 a minute per client.

### Nits and information

- **N1.** A chunked body over the limit answers `400 invalid_request`, not `413` (the body limit throws inside the Servant parser). It is still refused before the lookup.
- **N2.** A success URL with an upper-case host or an explicit `:443` passes `validatePublicAccess` (`mondo-core/src/Mondo/Instrument/PublicAccess.hs:198-208`). But `successOrigin` (`Handler.hs:430-433`) compares text, so the owner silently gets the confirmation page. Normalize the URL when storing it, or compare parsed origins.
- **N3.** `Access-Control-Allow-Origin` echoes the raw `Origin` once it parses, for example `HTTPS://GOOD.EXAMPLE` or `:443`. It is harmless, since only printable ASCII without spaces parses. Echoing `originText parsed` would be tidier.
- **N4.** Stale after `5574157`:
  - The comment "An agent acting for the owner may not." at `mondo-core/src/Mondo/Removal.hs:322`.
  - The preview description in `mondo-api/src/Mondo/Api/OpenApi.hs:86` and `docs/openapi.json`, which still says "an agent gets 403 discard_requires_person".
- **I1.** On a plain-post instrument, a non-browser client can forge an allowed `Origin` and post JSON with its own `Idempotency-Key`. That skips the token, the fill time and proof of work, leaving the rate limits, the decoy and the cap. The README states this trade-off; listed only so ADR-28 can name it.
- **I2.** The README invites a static page to send `mondo_key`. A key written into a static page's markup is shared by every visitor: the first is recorded, and later ones get `409` or are treated as replays. The README should say the key must be unique per submission and so needs server-side rendering.
- **I3.** An agent token with `operator: true` can discard visitor responses on every instrument, as it can already erase. Provision the operator flag only on tokens meant for it.
- **I4.** `mondo-public` binds every interface (`TCP *:<port>`), and there is no host setting. Behind a proxy, a client that reaches the port directly bypasses the proxy's own limits. Bind to the proxy's network or add a host setting.

## Independent code review (`/security-review`)

`/security-review` could not run as a slash command here. Its prompt computes `git diff origin/HEAD...`, and this repository has no `origin` remote, so it fails before reviewing anything. I did not create a fake `origin/HEAD` ref, because that would change the repository. I ran the same review as an independent agent instead. It got the same scope and method (`c0bf9f6..HEAD`, code only, confidence ≥ 0.8, trace each candidate to a sink) and none of my findings.

**Result: one finding at confidence ≥ 0.8, and nothing a visitor can exploit directly over HTTP.**

- **Finding (Medium, confidence 0.8): the public database role reaches far beyond one submission.** This is the same as F3 above, found independently:
  - `public-grants.sql:33-35` and `:46-47` give unconfined INSERT and UPDATE on `kiroku.streams`, `stream_events` and `events`, and on `keiro_timers` and `keiro_outbox`.
  - `:27-28` gives full SELECT on `instrument_state`, `revisions` and `question_domains`.
  - `mondo-server/test/PublicRoleTest.hs` does not check any of these tables.
  - It adds that UPDATE on `kiroku.streams` can set `deleted_at` on any stream, and that UPDATE on `keiro_outbox` can rewrite `payload_bytes` or mark rows sent or dead.
  - It recommends the same restrictive policies as F3, plus adding these tables to the `PublicRoleTest` denials.
- **One correction from live testing.** The review says reading `keiro_outbox` reveals subjects from `response.submitted` and `invitation.*` facts. I read the outbox as `mondo_public` (`role2.sh`), and every `payload_bytes` was only `{"deliveryId":"delivery_…"}`. The fact bodies, which carry `actor_subject` and `recipient_subject`, are in `mondo.fact_deliveries`, where the role has INSERT only. So the outbox read reveals delivery IDs and nothing about people. The write side of the finding stands.
- **Candidates investigated and rejected**, with the review's reasons:
  - **SQL injection:** every value in the snippet-built SQL goes through `Sql.param` or array encoders.
  - **Header splitting:** the `Origin`, `Location` and `Retry-After` values are validated or numeric.
  - **HTML injection:** everything goes through Blaze escaping, and `preEscapedText` is used only for the constant, hash-pinned style and script.
  - **CSP and framing:** `frame-ancestors` and `form-action` come only from validated origins.
  - **Open redirect:** only the owner sets the URL, it must lie under an allowed origin, and it is checked again before use.
  - **Cross-site form posts:** these need an allowed or base `Origin`, and no cookie authenticates anything.
  - **Token forgery and replay:** HMAC-SHA256 with a constant-time compare, bound to the instrument and revision. The nonce is the receipt key, the token's maximum age is below the receipt window, and suppressed receipts survive a discard.
  - **Cap and receipt races:** a per-instrument advisory lock after `FOR SHARE`, a receipt recheck under the lock, and a claim with `ON CONFLICT DO NOTHING`.
  - **Discard authorization:** handler and core both require the operator or `callerOwner == owner`, targets are filtered by instrument and visitor flag, and status lookups are scoped to the instrument.
  - **Existence probing:** one `FormNotFound` for every unavailable kind.
  - **Logs and spans:** route templates only, and caller trace context ignored.
  - **`X-Forwarded-For` spoofing:** believed only from configured proxies, using the rightmost untrusted hop.
  - **Unbounded parsing:** a body cap, entry caps before the lookup, a 9-digit revision, aeson's exponent guard.
  - **Limiter-map overflow and counter-buffer exhaustion:** the review called these documented, degrade-only DoS. My live tests show they are cheaper than that suggests: see F2 and F5.
- The review did not raise F1, F4 or F6. Those came from live testing, not from reading the code.

## Evidence

- Conformance: `.artifacts/http-conformance/run.8jnfHi` (a local, untracked directory), including `browser-check.json`, `intake-drill*.json`, `*.log` and `*.otlp`. The console output is in `.artifacts/boundary-review/conformance.out`.
- Attack scripts: [`tests/security/boundary-review/`](../../tests/security/boundary-review/). `up.sh` starts the harness and `down.sh` stops it, by saved PID only. Their absolute paths were made repository-relative when the review was filed; nothing else changed.
