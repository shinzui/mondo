---
id: 14
slug: close-the-boundary-review-findings-before-first-exposure
title: "Close the boundary review findings before first exposure"
kind: exec-plan
created_at: 2026-12-17T18:03:37Z
intention: "intention_01ma06vyhjeg8b0wqk3erey3n1"
master_plan: "docs/masterplans/2-serve-landing-pages-public-instruments-behind-an-abuse-resistant-endpoint.md"
provenance:
  created_by:
    model: "claude-opus-5-5"
    harness: "claude-code"
    at: 2026-12-17T18:03:37Z
  revisions:
    - model: "claude-opus-5-5"
      harness: "claude-code"
      at: 2026-12-17T18:41:11Z
      mode: "implement"
      note: "M1-M4: role confined per row, drop memory, /48 bucket and XFF walk, counter budgets, chunked 413, host setting, ADR-28"
---

# Close the boundary review findings before first exposure

This ExecPlan is a living document. The sections Progress, Surprises & Discoveries,
Decision Log, and Outcomes & Retrospective must be kept up to date as work proceeds.
If durable project context changes, update or create ADRs in docs/adr/ in the same change.
Record friction met while implementing in the friction-log bundle as it occurs (see FRICTION.md).


## Purpose / Big Picture

The first independent boundary review of the public endpoint requested changes:
[REV-1](../reviews/1-boundary-review-of-the-public-endpoint-before-first-exposure.md). The
public endpoint is `mondo-public`, the process that serves public forms to visitors without
authentication. The endpoint must not be exposed until every finding is either fixed or
accepted as a named risk. After this plan:

- **Row 3 passes.** A submission dropped by a behavioral check can no longer be told apart
  from an accepted one: not by its reply, not by retrying its token, and not by its latency.
- **The process-wide rate limit is harder to drain.** One IPv6 network can no longer exhaust
  the submission limit for every instrument.
- **The forwarded-for header is read safely.** One unparsable hop no longer moves a client
  into the proxy's bucket.
- **Counts survive a flood of invented identifiers.** Such a flood no longer wipes out the
  counts kept for real instruments.
- **The public database role is confined to one visitor submission.** It cannot:
  - forge or hide other streams' history;
  - postpone timers or rewrite pending deliveries;
  - delete live receipts, or force any instrument's day count to its cap;
  - read private instruments.
- **The small findings are fixed:**
  - an oversized chunked body answers 413;
  - a success URL with an upper-case host or `:443` works;
  - the CORS echo is canonical;
  - the stale texts left by the agent-discard change are corrected;
  - the public process can bind to one interface.
- **The README says what consumers owe.** It tells them:
  - to treat stored answers as data;
  - that whoever writes to an address a visitor entered owns its confirmation;
  - that a static page's key must be unique per submission;
  - that the operator flag belongs only on operator tokens.
- **ADR-28 names the remaining accepted risks.**

A second boundary review by a different model then reruns the harness in
`tests/security/boundary-review/` against these fixes.


## Progress

- [x] M1: The public role is confined. `cabal test mondo-server-public-role --enable-tests`
      passes and proves each write path REV-1 F3 found is refused. A visitor submission
      still succeeds under the role.
      (2026-12-17: `verifyConfinement` refuses every write path F3 found, and the
      role sees one of two instruments. In the REV-1 harness, `role3.sql` and `cap.py`
      against the new grants: each forged write refused, five submissions accepted.)
- [x] M2: A drop is indistinguishable. Tests in `mondo-server-public` or `mondo-server-form`
      check three things, for both JSON and form posts:
      - a dropped token retried with the same answers answers as received;
      - a dropped token retried with other answers answers `409 request_key_conflict`;
      - a drop with invalid answers answers 422, like an acceptance would.
      The REV-1 `oracle.py` shows no difference between a drop and an acceptance.
      (2026-12-17: `mondo-server-public` covers the three cases for JSON, and the served
      form covers the replay cases; the form's invalid drop already answered 422 with
      the form. `oracle.py` on the rebuilt process: identical first replies and headers
      for an acceptance, a too-fast drop and a decoy drop, and `409 request_key_conflict`
      for each retry with other answers. Latency over loopback, 20 samples each:
      acceptance p10/p50/p90 3.9/7.0/9.6 ms, drop 4.9/9.3/11.9 ms; see Surprises.)
- [x] M3: The limiter and the counters hold. Tests show:
      - 256 /64s of one /48 cannot take more than the network's allowance;
      - an `unknown` hop on the left no longer changes the client key;
      - a flood of unknown identifiers does not displace a found instrument's counts;
      - an oversized chunked body answers 413;
      - `MONDO_PUBLIC_HTTP_HOST` binds the listener.
      (2026-12-17: unit tests in `mondo-server-public` for the /48 (240 of 256 reads,
      another /48 unaffected), the right-to-left walk and `ClientUnknown`, the found-form
      budget, and the chunked 413 through the in-process application. Live in the REV-1
      harness: a 70,000-byte chunked post through Warp answered 413; with
      `MONDO_PUBLIC_HTTP_HOST=127.0.0.1`, `lsof` showed the listener on
      `127.0.0.1:<port>` only; `global.py` admitted 26 of 89,811 flood requests from one
      /56, and five other visitors reached validation instead of 429.)
- [x] M4: The documents, the small fixes and ADR-28 are done:
      - the README statements for rows 9 and 10, I2 and I3;
      - N2, N3 and N4;
      - ADR-28;
      - `nix develop -c just check` exits 0.
      (2026-12-17: README, ADR-28 and an ADR-23 amendment written; N2–N4 fixed, with
      tests for a success URL that names its default port and for an origin spelled in
      capitals. The first `just check` failed in conformance: `intake.hurl` asserted that
      a decoy wins over invalid answers, the order this plan reverses. The suite now
      expects 422, then received, then `409` for a retry with other answers.
      `just check` exits 0 as `run.SHVPyf`.)


## Surprises & Discoveries

- Neither `keiro.keiro_timers` nor `keiro.keiro_outbox` needs `UPDATE` for a visitor
  submission: both inserts are `ON CONFLICT DO NOTHING`. The grant was simply wider than
  the statements. Evidence: the public role's statements, logged with `log_statement=all`
  in the REV-1 harness while `cap.py` submitted.
- A drop still runs a few milliseconds slower than an acceptance at the median. It waits
  for a sampled acceptance latency on top of its own validation work, so the two
  distributions overlap but are not equal. The difference was accepted in ADR-28 rather
  than tuned, because the extra-request oracle (F1) was the strong signal. Evidence: the
  latency samples under M2.
- The intake counters needed to know whether the handler found the form, which only the
  handler knows. The counting middleware now gets a report of whether the form was found as
  well as of the outcome (`reportFound`).


## Decision Log

- Decision: Confine the public role on Kiroku's tables with row-level security tied to
  the stream the same statement created, using `currval` of `kiroku.streams_stream_id_seq`,
  rather than moving the append into a `SECURITY DEFINER` function.
  Rationale:
  - Kiroku owns the append SQL, and Mondo cannot replace it without forking the store.
  - A policy's subquery cannot see rows that another part of the same statement inserted,
    so a policy cannot look the new stream up. `currval` is session-local and is set by the
    stream insert that precedes every link in the append statement.
  - The `$all` version can still be advanced by the role, so a trigger scoped to the role
    allows only an increase of one, which is what one visitor event takes.
  Date: 2026-12-17

- Decision: Make a drop behave like an acceptance on retry, by remembering the dropped
  key and a fingerprint of its normalized answers in memory for the token's maximum age.
  Validate a dropped submission's answers first, and pad its latency to recent
  acceptances.
  Rationale: REV-1 showed that an extra request or the timing tells a sender which
  check caught it. Storing drops in the database would let a flood write to it, which the
  MasterPlan forbids.
  Date: 2026-12-17

- Decision: Add a network bucket per IPv6 /48, with four times one client's allowance,
  checked with the client's own bucket. Leave the remaining distributed exhaustion of the
  process-wide bucket to ADR-28 and to a per-prefix limit at the proxy.
  Rationale: A /48 is one end site under RFC 6177, so four clients' worth does not block a
  household or an office. Several /48s or hundreds of IPv4 addresses are a distributed
  flood, which the MasterPlan excludes from what the process itself must withstand.
  Date: 2026-12-17


## Outcomes & Retrospective

(2026-12-17) Every REV-1 finding is fixed or accepted:
- F1 (drop oracle): fixed.
- F2 (global bucket): partly fixed by the /48 bucket, the rest accepted.
- F3 (role reach): fixed down to what a submission itself needs, the rest accepted.
- F4 (XFF walk), F5 (counter displacement) and N1–N4: fixed.
- F6 (identifier timing), I1 and I3: accepted.
- I2, rows 9 and 10: stated in the README.
- I4: the host setting.
[ADR-28](../adr/28-confine-the-public-role-per-row-and-accept-the-residual-boundary-risks.md)
names what was accepted.

What remains is the second boundary review, by another model, which decides the
MasterPlan's gate. The drop memory is per process; with replicas a retry can land
elsewhere, which ADR-28 records.


## Context and Orientation

Mondo is a Haskell service, built with cabal inside `nix develop` from the repository root.
The public endpoint is the executable `mondo-public`. Its code lives in `mondo-server`:

- `mondo-server/app-public` holds `Main`.
- `mondo-server/public` is the internal library `public-endpoint`: the handlers in
  `Mondo.Public.Handler`, the automation check in `Mondo.Public.Automation`, the rate
  limiter in `Mondo.Public.RateLimit`, the client key in `Mondo.Public.ClientKey`, the
  intake counters in `Mondo.Public.Counters`, and the security headers in
  `Mondo.Public.Headers`.
- `mondo-server/edge` is the internal library `http-edge`, shared with the authenticated
  server: the body limit in `Mondo.Http.Problem` and the listener in
  `Mondo.Http.Listener`.

The public process connects as its own PostgreSQL role. `mondo-migrations/public-grants.sql`
grants it what one submission needs, and the operator applies the script after every
upgrade. Tables the role must touch only partly are confined with row-level security: a
permissive policy `mondo_unrestricted` keeps every other role unchanged, and a restrictive
policy applies to this role alone. `mondo-server/test/PublicRoleTest.hs`, the cabal suite
`mondo-server-public-role`, proves the grants.

Kiroku is the event store, `mori://shinzui/kiroku`. Its tables live in schema `kiroku`.

- `streams` has one row per stream, plus the `$all` row with `stream_id = 0`, whose
  `stream_version` is the global position. `category` is generated from the stream name's
  prefix, so a visitor's stream is `response`.
- `events` holds payloads.
- `stream_events` links an event into its stream and into `$all`. Its primary key is
  `(event_id, stream_id)`, `(stream_id, stream_version)` is unique, and a `$all` link must
  carry a category.

A new stream's append is one statement (`appendNoStreamSQL` in Kiroku's
`Kiroku.Store.SQL`):

1. insert the stream;
2. insert the events;
3. link them into the stream;
4. add their count to `$all`'s version;
5. link them into `$all`.

A visitor submission appends exactly one event, `VisitorResponseSubmitted`.

The other statements of a visitor submission, as logged in the REV-1 harness, are:

- inserts into `mondo.response_state`, `mondo.timer_targets`, `mondo.fact_deliveries`,
  `mondo.command_receipts` and `keiro.keiro_timers`;
- an upsert into `mondo.public_intake_counts`;
- an insert into `keiro.keiro_outbox` with `ON CONFLICT DO NOTHING`;
- a delete of expired receipts for the same key;
- a delete of the response's timer targets.

The automation check (`checkSubmission`) runs in this order: the token, then its age (too
fast is a drop), then the decoy, then proof of work. A drop currently returns before the
answers are validated and before `submitVisitorResponse`, which is the function in
`mondo-core/src/Mondo/Response/Visitor.hs` that validates, looks up the receipt and appends.
Normalization is `Mondo.Response.Path.normalizeSubmission`, and the receipt fingerprint
values are `visitorFingerprintValues`.

ADRs that bear on this work:

- [ADR-22](../adr/22-serve-visitors-from-a-separate-process-under-a-restricted-role.md):
  the separate process and role.
- [ADR-23](../adr/23-check-public-submissions-for-automation-without-a-third-party.md):
  drops answer as accepted.
- [ADR-24](../adr/24-cap-a-public-instruments-daily-intake-and-announce-the-full-cap.md):
  in-memory limits.
- [ADR-18](../adr/18-prevent-visitor-replays-after-removal.md): spent keys after removal.

M4 adds ADR-28.


## Plan of Work

**M1, the public role.** Change `mondo-migrations/public-grants.sql`.

1. **`kiroku.streams`:**
   - Enable row-level security, with `mondo_unrestricted` for every other role.
   - Allow the public role to insert only `category = 'response'`.
   - Allow it to update only the `$all` row, and only `stream_version`, by column grant.
   - Allow it to select only `$all` and `response` streams.
   - Add a `BEFORE UPDATE` trigger whose `WHEN` names the role. It refuses any change to
     `$all` other than an increase of one.
2. **`kiroku.events`:** allow inserts only of `VisitorResponseSubmitted`.
3. **`kiroku.stream_events`:**
   - Enable row-level security.
   - Every link the role inserts must have `original_stream_id = currval('kiroku.streams_stream_id_seq')`
     and `original_stream_version = 1`.
   - A link into the stream itself must also have `stream_version = 1`.
   - A link into `$all` must have category `response`.
4. **`keiro.keiro_timers` and `keiro.keiro_outbox`:** revoke `UPDATE`.
5. **`mondo.command_receipts`:** allow `DELETE` only of expired visitor rows.
6. **`mondo.public_intake_counts`:**
   - An inserted `accepted` row must have a count of 1.
   - A trigger scoped to the role allows an `accepted` count to grow by exactly one.
7. **`mondo.instrument_state`:**
   - Allow selecting only rows whose public access is enabled.
   - Allow `revisions` and `question_domains` only for such instruments.

Then extend `PublicRoleTest` with one negative case per path and run the suite.

**M2, drops.** In `Mondo.Response.Visitor`, export a pure normalization of a visitor's
answers. `Mondo.Public.Automation.Verdict`'s `Drop` gains the visitor key it would have
used.

Add a module `Mondo.Public.DropMemory`. It is a bounded, expiring in-memory map from a
visitor key to a fingerprint, and it keeps recent acceptance latencies.

In both handler paths:

1. Validate the answers before acting on a drop. Invalid answers answer as they would
   otherwise.
2. A drop records its key and fingerprint, then waits until its total time matches a
   recent acceptance's, and answers as received.
3. Any submission whose key is in the memory answers from it instead:
   - the same fingerprint answers as received;
   - another fingerprint answers `request_key_conflict`.
4. Acceptances record their duration in the memory.

**M3, the limiter, the counters and the edge:**

- **Limiter.** `ClientKey` gains `NetworkV6` for a /48. `takeRequest` takes a token from
  the client's bucket and from its network's, with four times the allowance, and the
  process-wide bucket as before.
- **Client key.** `clientKey` walks `X-Forwarded-For` from the right. It skips trusted
  proxies, stops at the first other hop, and never parses anything left of it. That hop
  keys the client, and an unparsable hop keys one shared `ClientUnknown` bucket.
- **Counters.** The handler marks a request whose form it found. The buffer keeps found
  instruments in their own budget, so unverified identifiers cannot displace them.
- **Body limit.** `bodyLimit` buffers a chunked body up to the limit and answers 413
  beyond it.
- **Listener.** `MONDO_PUBLIC_HTTP_HOST` sets Warp's host for the public listener.

**M4, documents and small fixes:**

- **N2.** `successOrigin` compares parsed origins through a shared `successUrlOrigin` in
  `Mondo.Instrument.PublicAccess`.
- **N3.** The CORS grant echoes `originText` of the parsed origin.
- **N4.** Fix the comment in `Mondo.Removal` and the preview description in
  `Mondo.Api.OpenApi`, then regenerate `docs/openapi.json`.
- **README.** Add the statements for rows 9 and 10, I2 and I3, and document the new
  network bucket, the host setting and the proxy-level limit.
- **ADR-28.** Accept:
  - F6, the timing of an unknown identifier;
  - I1, the forged `Origin` on plain-post instruments;
  - the distributed exhaustion of the process-wide bucket;
  - the `$all` version the role can still advance by one per append.

  Update the MasterPlan.


## Concrete Steps

Run everything from the repository root.

```bash
nix develop -c cabal build all --enable-tests
nix develop -c cabal test mondo-server-public-role mondo-server-public mondo-server-form --enable-tests
nix develop -c just openapi
nix fmt
nix develop -c just check
```

The REV-1 harness reruns the attacks against a live build:

```bash
nix develop -c tests/security/boundary-review/up.sh
tests/security/boundary-review/q.sh tests/security/boundary-review/fixtures.sh
tests/security/boundary-review/q.sh python3 tests/security/boundary-review/oracle.py
nix develop -c tests/security/boundary-review/down.sh
```


## Validation and Acceptance

- **M1.** As the public role, each of the following fails or changes 0 rows, while the
  fixture submission still succeeds:
  - `UPDATE kiroku.streams SET deleted_at = now()`;
  - a version change on a non-`$all` stream;
  - a `$all` change other than plus one;
  - inserting a stream of another category, or an event of another type;
  - linking into an existing stream;
  - `UPDATE keiro.keiro_timers` and `UPDATE keiro.keiro_outbox`;
  - `DELETE FROM mondo.command_receipts` of a live row;
  - setting an accepted count to the cap;
  - reading a private instrument's state or revision.
- **M2.** Over HTTP, for a too-fast token:
  - the same answers again answer `200 received`;
  - other answers answer `409 request_key_conflict`;
  - a too-fast submission with a missing required answer answers 422.

  In `oracle.py`, a dropped token and an accepted token behave the same.
- **M3.**
  - Unit tests of `takeRequest` with a fake clock: 256 /64s of one /48 get at most the
    network allowance, and another /48 is unaffected.
  - `clientKey` with `unknown, 192.0.2.5` behind a trusted proxy keys `192.0.2.5`.
  - The counters keep a found instrument's reads under 1,200 invented identifiers.
  - A 70 KB chunked body answers 413.
- **M4.** `nix develop -c just check` exits 0 and `just okf-check` validates ADR-28.


## Idempotence and Recovery

`public-grants.sql` stays idempotent. Every policy and trigger is dropped if it exists and
then created again. Applying it twice in the role test proves this. To roll back the
confinement, apply the previous script and drop the new policies and triggers by name.
The in-memory structures hold nothing durable.


## Interfaces and Dependencies

This plan requires EP-6 to be complete, which it is. It changes:

- `Mondo.Public.Automation.Verdict`, whose `Drop` carries an optional `VisitorKey`;
- `Mondo.Public.ClientKey.ClientKey`, which gains `NetworkV6` and `ClientUnknown`;
- `Mondo.Response.Visitor`, which exports `normalizeVisitorAnswers`;
- `Mondo.Instrument.PublicAccess`, which exports `successUrlOrigin`;
- the public settings, which gain `MONDO_PUBLIC_HTTP_HOST`.

No API shape changes. Kiroku's tables gain row-level security, which every other role
passes through `mondo_unrestricted`.
