---
id: 4
slug: issue-invitations-and-links-to-a-fixed-audience
title: "Issue invitations and links to a fixed audience"
kind: exec-plan
created_at: 2026-12-16T05:48:34Z
intention: "intention_01m9yp1pqterkam6e98prekvdy"
master_plan: "docs/masterplans/1-bootstrap-mondo-the-invited-spine-on-the-keiro-runtime.md"
provenance:
  created_by:
    model: "claude-fable-5-2"
    harness: "claude-code"
    at: 2026-12-16T05:48:34Z
  reviews:
    - model: "gpt-6.3-astra"
      harness: "codex-cli"
      at: 2026-12-16T09:46:29Z
      verdict: "changes-requested"
      note: "Bind bulk retries to the full request and prevent disclosure of voluntary non-participation through issuance or facts."
  revisions:
    - model: "gpt-6.3-astra"
      harness: "codex-cli"
      at: 2026-12-16T09:56:45Z
      mode: "update"
      note: "Define batch recovery, live credential checks, timer ownership and voluntary disclosure tests."
    - model: "gpt-6.2-sol"
      harness: "codex-cli"
      at: 2026-12-16T16:10:40Z
      mode: "implement"
      note: "Record owner approval of repeat and interrupted invitation issuance."
---

# Issue invitations and links to a fixed audience

This ExecPlan is a living document. The sections Progress, Surprises & Discoveries,
Decision Log, and Outcomes & Retrospective must be kept up to date as work proceeds.
If durable project context changes, update or create ADRs in docs/adr/ in the same change.
Record friction met while implementing in the friction-log bundle as it occurs (see FRICTION.md).


## Purpose / Big Picture

After this plan the owner of an open instrument can ask people to answer it. They send a
list of subjects and get one invitation for each, tied to the revision that is current at
that moment. Sending the list again creates nothing new. For a person who does not sign in,
the owner issues an invitation link: an unguessable token that is shown once, expires, and
can be revoked. A signed-in subject lists their own invitations and can decline one. A link
holder reads their one invitation with the token and nothing else. An unknown token, an
expired one, and a revoked one get exactly the same answer. When a deadline passes, or the
instrument is closed, an outstanding invitation expires without anyone calling the service.
The webhook receives a fact when an invitation is issued, revoked, or expires.

No one can answer yet. This plan produces the invitation that a response is opened under.


## Progress

- [x] M1 (2026-12-16): The generated aggregate uses `snapshotPolicy = Never`.
      All 51 concrete behavior witnesses passed, including a stale expiry after
      extending and a replacement after explicitly revoking the first credential.
      The symbolic classifier verified 42 and left 9 unverified.
- [x] M2 (2026-12-16): Isolated PostgreSQL acceptance pinned each invitation's
      revision, kept the first member of an interrupted batch, rejected changes
      to the same key, and admitted one invitation from fifty callers racing
      with different keys.
- [x] M3 (2026-12-16): Isolated HTTP acceptance verified one-time issuance,
      concurrent rotation, uniform token refusals and token redaction in logs
      and spans. A voluntary replacement produced the same refusal before and
      after a decline.
- [x] M4 (2026-12-16): The isolated HTTP run exercised deadline expiry, stale timer
      retirement after an extension, and close expiry. The rebuild test preserved
      the active digest and fact count, then cancelled the timer and removed its
      application target mapping.
- [x] M5 (2026-12-16): The standalone HTTP suite passed the 14-request Invitations
      Hurl workflow and the typed forward and backward walks across tied issuance
      timestamps. The receiver checked signed issued, revoked, expired and
      redacted voluntary expiry facts.


## Surprises & Discoveries

- The deadline is a structural register with a presence flag and an instant.
  The released checker supports projections in guards and whole-value
  assignments to registers. The generated coverage ledger records the register
  even though the generated event stream disables snapshots.
- The compiler accepted a rebuild order that conformance rejected at runtime.
  Dependency-first order works with the foreign key because Keiro truncates the
  two authority targets together. See
  [FRIC-6](../friction-log/6-dsl-check-misses-invalid-projection-dependency-order.md).


## Decision Log

- Decision: Each invitation is its own event stream, with a TypeID of prefix `invitation`. A
  table row keyed by instrument and respondent, written in the transaction that creates the
  invitation, enforces one invitation per respondent.
  Rationale: `docs/initial-spec.md` section 6 allows a respondent at most one invitation to an
  instrument. An invitation has its own lifecycle and must later be removable alone when a
  person is erased.
  Date: 2026-12-16

- Decision: An invitation's stream never holds a response identifier.
  Rationale: The specification's section 17.3 will require, under the confidential policy,
  that the record of who submitted cannot be joined to the answers. Keeping the two apart
  from the start leaves one place, owned by the response plan, where they meet.
  Date: 2026-12-16

- Decision: A link is a token of 32 random bytes, shown once. Mondo stores its SHA-256
  digest. The API takes the token in a request header. Keep it out of URLs, receipts,
  diagnostic output and traces.
  Rationale: The specification requires a digest and not the link. A token in a URL path
  reaches access logs and trace attributes. Mondo serves no form in this initiative, so the
  page a link opens belongs to whoever hosts it.
  Date: 2026-12-16

- Decision: A retried issue of a link answers with the invitation and without the token. The
  caller then issues a replacement, which revokes the earlier link.
  Rationale: Mondo cannot return what it does not store. The alternative, deriving tokens from
  a server secret, would put every link at the mercy of one key.
  Date: 2026-12-16

- Decision: Only an invitation to a link holder has links. An invitation has at most one
  active link.
  Rationale: A signed-in subject already has a way in. One active link keeps revocation
  simple to reason about.
  Date: 2026-12-16

- Decision (owner-approved): Initial link issuance is available for voluntary
  invitations. Owner-initiated replacement is unavailable throughout the
  voluntary invitation's lifecycle.
  Rationale: A working replacement credential would confirm that the invitation
  is still outstanding.
  Date: 2026-12-16

- Decision (owner-approved): Inviting a subject whose invitation was revoked, declined, or has
  expired returns that invitation and creates no second one.
  Rationale: This is the literal reading of "at most one invitation". Asking the same person
  again is a later command, if it is wanted.
  Date: 2026-12-16

- Decision (owner-approved): An interrupted issuance retains each member accepted before the
  interruption. Retrying the request can finish the remaining members.
  Date: 2026-12-16

- Decision: A timer's command carries the deadline it was scheduled for and does nothing
  when the invitation's deadline has since changed.
  Rationale: Keiro timers fire at or after their time and are not removed by an extension. A
  stale timer must be harmless.
  Date: 2026-12-16


Revision 2026-12-16 following the modeling review. Keep eligibility and credentials
on Invitation. Only a response can start or be submitted, so remove the commands
that copied its history here. Move the submission race test to EP-5.

Revision 2026-12-16. Define the bulk retry boundary, atomic credential rotation,
voluntary disclosure limits and an erasable timer lookup.

## Outcomes & Retrospective

`nix develop -c just check` passed, including the standalone HTTP orchestration
and isolated PostgreSQL lease cleanup. The batch fixture verified the revision
pin across interruption, publication and a race with closing. The link fixture
checked byte-identical refusals and searched logs and recorded spans for the
issued credentials. The domain and generated conformance suites passed all 51
Invitation witnesses.

The run exercised framework timer cancellation and an authority rebuild. The
application mapping owns the Invitation identifier. Framework columns retain an
opaque timer identity and completion marker. FRIC-6 was accepted with its
dependency-first ordering and runtime conformance check.

See [ADR-12](../adr/12-pin-invitations-to-a-fixed-audience-and-revision.md) for
issuance, deadlines and rebuilds and [ADR-13](../adr/13-deliver-invitation-links-once.md)
for links and voluntary disclosure.


## Context and Orientation

See the [bounded-context decision](../adr/mondo-bounded-context.md).
An invitation owns the credential and pinned revision for one respondent.

The repository root is the working directory for every command. This plan is the fourth
child of
[`docs/masterplans/1-bootstrap-mondo-the-invited-spine-on-the-keiro-runtime.md`](../masterplans/1-bootstrap-mondo-the-invited-spine-on-the-keiro-runtime.md)
and starts only when
[`docs/plans/3-model-instruments-questions-and-immutable-revisions.md`](3-model-instruments-questions-and-immutable-revisions.md)
is complete.

What exists when this plan starts: the six packages and three executables; the `Instrument`
aggregate with drafts, numbered immutable revisions, settings, and the states draft, open,
and closed; the tables `mondo.instruments`, `mondo.instrument_drafts`, `mondo.revisions`,
`mondo.instrument_state`, and `mondo.command_receipts`; and these pieces this plan uses:

- `mondo.instrument_state`, one row per instrument, maintained inline on admission changes. Its
  columns include `state`, `current_revision`, `identity_policy`, and
  `default_deadline`.
- `Mondo.Subject`, `Mondo.Authorization`, `Mondo.Receipt`, `Mondo.Server.Seam`,
  `Mondo.Api.Problem`, and `Mondo.Api.Auth`: the caller, the permission check, the request
  receipt seam, the problem type, and the `Authenticated` route marker.
- The fact contract for channel `mondo.v1` in `domain/mondo/contract.keiro`, the producer
  `Mondo.Integration.Producer`, and the outbox worker that delivers to the webhook.
- `Mondo.Workers.Registry`, where workers are registered, and `scripts/http-conformance`.

The service contract is [`docs/initial-spec.md`](../initial-spec.md). Sections 6, 11, and 12
govern this plan. Terms:

- An **invitation** asks one respondent to answer one instrument, usually by a deadline, and
  is tied to the revision that was current when it was issued.
- A **subject** is a signed-in person or agent, known to Mondo by an opaque reference. A
  **link holder** is a known person who does not sign in and is known only by the link they
  hold.
- An **audience** is the list of subjects the caller supplies. It is fixed when the
  invitations are issued.
- An invitation's **state** is `issued`, `declined`, `revoked` or `expired`.
  Issued means the invitation has no recorded ending. An **outstanding** invitation
  is issued and either unused or associated with an unfinished, available response.
  EP-5 adds that response check. Opening, answering and extending also require an
  open instrument and a deadline that has yet to pass, if one is set.
- A **durable timer** is a row that the runtime turns into a call at or after a set time,
  surviving restarts.
- A **precondition** is a check inside the transaction that appends an event; it can cancel
  the transaction. An **inline projection** writes a table in that same transaction.

Runtime facts, checked against the Keiro source in `mori://shinzui/keiro` on 2026-12-16.
Confirm each against the pinned release.

- `Keiro.Timer` exports `scheduleTimerTx`, `scheduleTimerOnceTx`, and `cancelTimerTx`, which
  run inside a transaction, and `runTimerWorker`, which polls for due timers. The guide is
  `mori://shinzui/keiro/okf/user-documentation/concepts/DOC-17`.
- `Keiro.Projection.runDomainCommandWithCatalogProjectionsGuarded` runs a command, its inline
  projections, and a precondition in one transaction. A unique-constraint violation raised
  in that transaction surfaces as a store error; Shiori's
  `shiori-core/src/Shiori/Command.hs` in `mori://shinzui/shiori` shows how to catch it and
  read the existing row.

Standards to read, resolved with `mori path <uri>`:
`mori://shinzui/keiro-runtime-patterns/docs/architecture-domain-design`,
`mori://shinzui/keiro-runtime-patterns/docs/keiro-identifier-domains`,
`mori://shinzui/keiro-runtime-patterns/docs/messaging-process-managers`,
`mori://shinzui/keiro-runtime-patterns/docs/keiro-dead-timer-resume`,
`mori://shinzui/keiro-runtime-patterns/docs/kiroku-transactions-and-projections`,
`mori://shinzui/keiro-runtime-patterns/docs/messaging-kiroku-subscriptions`,
`mori://shinzui/keiro-runtime-patterns/docs/messaging-outbox`, and
`mori://shinzui/haskell-jitsurei/docs/api-relay-pagination`.

ADRs in `docs/adr/` when this plan starts cover the cohort pin, the ports boundary, caller
identity, authorization, request receipts, the instrument stream, revisions and question
identity, and the fact contract. Read them. This plan writes ADRs for the invitation stream
and for link tokens.

Two rules from the MasterPlan bind this plan. An answer never appears outside a response's
stream, so nothing here stores one. And timer payloads, outbox payloads, receipts, logs, and
error bodies carry identifiers only: never a token, and never a recipient reference.

User-level rules that apply: use `mori` to locate dependency sources, never search `/` or
`/nix/store`, write cross-repository references as `mori://` URIs, use Conventional Commits,
and commit on the current branch.


## Plan of Work

**Milestone 1: the aggregate.** Add the member `domain/mondo/invitation.keiro` and register
it in `domain/mondo.keiro-workspace`. Declare `InvitationId` with prefix `invitation` in
`shared.keiro`. The aggregate `Invitation` has the states `Missing`, `Issued`,
`Declined`, `Revoked`, and `Expired`, and registers for the deadline and the
last issued link number and a separate active flag. Disable snapshots so erasing
an invitation removes its subject and recipient details. Its commands, each with an event that
copies its fields:

- `InviteSubject`: invitation, instrument, revision, identity policy, whether the instrument
  is voluntary, subject, subject kind, optional deadline, issuer, time.
- `InviteLinkHolder`: the same without a subject, and with an optional recipient reference,
  an opaque text of at most 256 characters that the issuer chooses and Mondo never
  interprets.
- `IssueLink`: link number, digest, expiry, issuer, time. Accepted only for a link holder's
  outstanding invitation before the deadline while the instrument is open. Increment the last issued number even after revocation.
  Rotation invalidates the
  earlier credential in the same transaction.
- `RevokeLink`, `RevokeInvitation`, and `ExtendDeadline`. An extension must be later than the
  current deadline. Permit extension only before expiry on an outstanding invitation
  while the instrument is open. Validate the effective deadline at append. Revoking a
  credential only disables that credential, including after submission. Revoking an
  outstanding invitation ends eligibility. EP-5 expires its unfinished response.
- `DeclineInvitation` ends an outstanding invitation for its respondent.
- `ExpireInvitation` carries the scheduled deadline. It does nothing unless the
  invitation is outstanding, the deadline still matches and it has passed.
- `ExpireInvitationOnClose` expires only outstanding invitations of a closed instrument.

Both invite commands move `Missing` to `Issued`. The only subsequent state change is
one ending. Changes to credentials and deadlines preserve the invitation state.
Keep the outstanding check in `Mondo.Invitation.Precondition` in the append transaction.
No response command writes to this stream.

Declare the operations that route each command to the stream named by the invitation
identifier. Scaffold, paste the Cabal fragment, and cover every transition in the domain
harness, including each no-op.

**Milestone 2: issuing to an audience.** Add a migration for `mondo.invitation_identity`:
invitation (primary key), instrument, subject and subject kind (null for a link holder),
recipient reference (null unless given), revision, state, deadline, and updated at. Add a
unique index on instrument, subject kind and opaque reference for subjects, and one on instrument
and recipient reference where that is not null. An inline projection writes this row in the
transaction of every invitation command.

The precondition for both invite commands reads the instrument's row in
`mondo.instrument_state` with `FOR SHARE` and refuses with `instrument_not_open` unless the
state is open. The handler takes the revision, the identity policy, the voluntary flag, and
the default deadline from that row. Recheck every copied value at append, including
the effective deadline when it was defaulted. On mismatch reread and retry with a
bounded budget. Because closing an instrument updates the same row, no
invitation can be created after a close commits. Put the preconditions of all invitation
commands in one module, `mondo-core/src/Mondo/Invitation/Precondition.hs`;
`docs/plans/5-collect-responses-along-condition-paths.md`
extends every check that requires an outstanding invitation.

Add `Mondo.Invitation.Api` and `Mondo.Invitation.Handler`. `POST /instruments/{id}/invitations`
takes a list of subjects, each with a kind, and an optional deadline. It refuses a list
longer than the configured limit, 1,000 by default, with `413 audience_too_large`. Require a
canonical duplicate-free list.
Bind the parent receipt to operation, owner, instrument, complete audience and deadline
before processing any member. Use the existing receipt table with child rows keyed by
parent and member identity. Persist resumable progress and creation dispositions with
each accepted append. An interrupted request with the same key can resume pending
members. Changing the list or deadline returns 409 before any further write. Lock the
winning subject reservation at issuance. On a uniqueness loss verify the existing row.
Do not translate other store failures into success.

This is a fixed list, with one decision per invitation. A publication between members
can change the pinned revision for later members. Closing stops remaining members.
Report each existing or newly issued invitation and unissued members explicitly.
Never imply all-or-nothing issuance. On voluntary instruments omit state on both
new and duplicate issuance, including replay. Store no raw audience in a receipt.
Index receipt dependencies by invitation so erasure can invalidate a whole affected
batch without replaying the removed member.

**Milestone 3: links.** Add a migration for `mondo.invitation_links`: digest (`bytea`,
primary key), invitation, link number, expires at, and revoked at. An inline projection
writes it from `LinkIssued`, `LinkRevoked`, and from revocation, decline and expiry of the
invitation. Submission alone
preserves an unexpired credential. Enforce one active link per invitation. For the
initial issue, include digest, number 1 and expiry in `InviteLinkHolder` and create
both rows in that append. Use `IssueLink` only for replacement. A duplicate recipient
reference returns the existing invitation without authorizing a fresh credential.
Without a recipient reference each fresh intent defines a separate link holder.

Add `Mondo.Invitation.Link` in `mondo-core`: `newLinkToken`, which draws 32 bytes from the
operating system's generator and encodes them as base64url without padding;
`linkDigest`; and `resolveLink`, which looks a digest up and returns the invitation only when
the active digest matches, the link is unrevoked and unexpired and the invitation
is issued. This authenticates a credential. Each operation separately checks access.
EP-5 permits an existing valid link to read a submitted response even after close
or the invitation deadline. EP-7 also permits withdrawal until the link expires or
is revoked, subject to removal and retention. Every other resolution outcome
is one value, `LinkRefused`, with no reason attached.

Define the `Mondo-Link` marker in `Mondo.Invitation.Api`. Read and resolve the
token in the server. For outstanding invitations check close and deadline even if
the worker is behind. Recheck the active generation, digest and time on each authorized
write and before a receipt or read is returned. `LinkRefused`, a missing header, and a
malformed token all produce `404 link_not_found` from one code path with one body.

Routes: `POST /instruments/{id}/link-invitations` creates a link holder's invitation and its
first link and answers with the token; `POST /invitations/{id}/links` issues a replacement
and revokes the active link; `POST /invitations/{id}/links/{number}/revoke`;
`POST /invitations/{id}/revoke`; and `PUT /invitations/{id}/deadline`. The owner needs the
`Ask` permission for each. A link's expiry defaults to the invitation's deadline, or to a
configured lifetime of 30 days when there is none, and may not exceed a configured maximum of
180 days. Add the settings for both lifetimes.

For the link holder: `GET /link/invitation` returns the invitation, the instrument's title,
and the deadline, and `POST /link/decline` declines it. For a subject:
`POST /my/invitations/{id}/decline`.

The receipt for a link issue stores the invitation and the link number and never the token
or the digest. A link holder's decline is already scoped to this invitation.
Never return a credential to a concurrent twin. Add a test that searches the server's log output
and the recorded spans of a
full link exchange for the token and finds nothing.
Document the audience cap in OpenAPI for the bounded batch result.

**Milestone 4: deadlines.** Compose timer handlers and `runTimerWorker` in
`Mondo.Workers.Registry`. Keep invitation behavior in `Mondo.Invitation.Worker`.
For `invitation-deadline` store the invitation and expected deadline in a new
`mondo.timer_targets` row. Give Keiro an opaque timer identity with no respondent,
invitation or response in framework fields. Resolve that identity at firing. Missing
targets and stale deadlines do nothing. Prove that cancellation through the runtime
and deletion of the Mondo mapping leave no target reference even for a fired timer.
Keep the mapping until a successful or obsolete decision can be retried safely.

Schedule the timer in the transaction of the command that sets a deadline: both invite
commands and `ExtendDeadline`. An extension schedules a new timer and leaves the old one to
fire as a no-op.

Add a subscription in `Mondo.Invitation.Worker` over `InstrumentClosed`. For that instrument it
selects issued candidates from `mondo.invitation_identity` and issues
`ExpireInvitationOnClose` to each. Recheck outstanding status at append. Repeating
the scan or encountering a completed response in EP-5 is harmless.

**Milestone 5: query, facts, and proof.** Add the table `mondo.invitations` as a subscription
read model declared in `domain/mondo/read-side.keiro`: invitation, instrument, subject,
invitation state, deadline, issued at and any ending time. EP-5 adds participation
to the read without changing this table. `GET /my/invitations` returns
the caller's invitations with the instrument's title, newest first, paginated as
`mori://shinzui/haskell-jitsurei/docs/api-relay-pagination` describes. Reuse
the revision list's Relay contract. Order by issuance time and unique invitation id,
test the 400 `RelayPageError` and walk ties in both directions with conformance.

Extend the contract and producer for `invitation.issued`, `invitation.revoked`
and `invitation.expired`. Map the DSL names `InvitationIssued`,
`InvitationRevoked` and `InvitationExpired` to those wire names. Include instrument,
revision, invitation and applicable deadline, with the subject only for attributed
subjects. For a voluntary expiry omit the subject, invitation, deadline and all joinable
participant references, including correlation metadata. Check the payload against
earlier issuance facts. Withhold individual non-participation on every owner surface
including duplicate invites, command outcomes and expired or declined cases. Return a
uniform acknowledgement for owner commands whose response would expose that state.
No fact contains a token, digest, recipient reference, answer or group count.

Regenerate `docs/openapi.json`, extend `mondo-client`, add `tests/api/invitations.hurl` as
the suite `invitations`, and write the two ADRs.


## Concrete Steps

After each change to a `.keiro` file:

```bash
nix develop -c just keiro-check
nix develop -c just keiro-scaffold
nix develop -c cabal test mondo-core:mondo-core-domain
nix develop -c just keiro-conformance
```

For the whole plan:

```bash
nix develop -c cabal test mondo-core
nix develop -c cabal test mondo-migrations:mondo-migrations-test
nix develop -c cabal test mondo-server:mondo-server-test
nix develop -c cabal test mondo-workers:mondo-workers-test
nix develop -c just openapi
nix develop -c ./scripts/http-conformance
nix develop -c just check
```

Issuing a link by hand, against a server on port 8080:

```bash
curl -s -X POST http://127.0.0.1:8080/instruments/$INSTRUMENT/link-invitations \
  -H "Authorization: Bearer $MONDO_TOKEN" -H 'Idempotency-Key: link-1' \
  -H 'Content-Type: application/json' -d '{"recipientReference":"crm:4411"}'
```

```text
{"invitationId":"invitation_01...","invitationState":"issued","link":{"number":1,"token":"q3Zk...","expiresAt":"2027-01-15T00:00:00Z"}}
```

Repeating that command answers with the same invitation and `"token":null`. Then:

```bash
curl -s -i http://127.0.0.1:8080/link/invitation -H "Mondo-Link: $TOKEN"
curl -s -i http://127.0.0.1:8080/link/invitation -H 'Mondo-Link: AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA'
```

The first answers 200 with the invitation. The second answers `404` with the code
`link_not_found`. Field names are this plan's to settle; the OpenAPI document is the record.

Commit after each milestone with a Conventional Commit message and these trailers:

```text
MasterPlan: docs/masterplans/1-bootstrap-mondo-the-invited-spine-on-the-keiro-runtime.md
ExecPlan: docs/plans/4-issue-invitations-and-links-to-a-fixed-audience.md
Intention: intention_01m9yp1pqterkam6e98prekvdy
```


## Validation and Acceptance

The plan is accepted when `nix develop -c just check` and `nix develop -c ./scripts/http-conformance`
exit zero and the `invitations` suite shows:

- Inviting three subjects to an open instrument creates three invitations on the current
  revision. Sending the same list with a new key creates none and returns the same three.
- Inviting to a draft or a closed instrument answers 409 `instrument_not_open`.
- After a second revision is published, a new invitation is tied to revision 2 and the
  earlier ones stay on revision 1.
- A link token opens its own invitation. The response bodies for an unknown token, a revoked
  link, an expired link, and a link whose invitation was revoked are byte for byte the same.
- Issuing a replacement link makes the earlier token answer `link_not_found`.
- A subject sees their invitation in `GET /my/invitations` and does not see another
  subject's. Declining moves it to declined.

And these, outside the suite:

- A server test invites the same subject from fifty concurrent requests with different keys.
  One invitation stream exists afterwards.
- A workers test issues an invitation with a deadline two seconds ahead and observes the
  state expired, with one `invitation.expired` fact, without any further request. Extending
  the deadline before it passes leaves the invitation issued when the first timer fires.
- Close an instrument with an issued and a declined invitation. Only the first
  expires. Repeat the scan and verify a single expiry fact. EP-5 repeats with
  unfinished and submitted responses.
- Interrupt a batch after one member, change the audience under the same key and
  verify 409. Resume the original after a publication, then race close against the last
  member. Verify each pinned revision, every disposition and one fact per new invitation.
- Race link issue and replacement. Lose the initial reply and retry. One active
  credential survives, no retry reveals it and an old generation cannot authorize a write.
- Replay issuance and match facts against a voluntary audience. No individual decline
  or expiry appears through an invitation id, status, deadline or subject.
- The log and span test of Milestone 3 finds no token.
- A fact for an invitation contains no token, no digest, and no recipient reference.

This demonstrates acceptance scenario 4 of the specification as far as the invitation goes.
`docs/plans/5-collect-responses-along-condition-paths.md` completes it with the response a link opens.


## Idempotence and Recovery

Every command here is safe to repeat: an invite finds the existing row, a revocation of a
revoked invitation is a no-op, and a stale timer does nothing. The close worker resumes from
its subscription position after a restart and issues the same no-op commands again.
Migrations are forward-only. If a link token is lost before the caller received it, issue a
replacement; the lost one is revoked by that.


## Interfaces and Dependencies

Prerequisite: `docs/plans/3-model-instruments-questions-and-immutable-revisions.md` is Complete.
Reuse the verified crypto and pagination libraries.

What later plans depend on:

- The `Invitation` aggregate and its ending events `InvitationRevoked`,
  `InvitationDeclined`, `InvitationExpired` and the event of `ExpireInvitationOnClose`.
  The EP-5 worker uses these to expire unfinished responses.
- `mondo.invitation_identity`, written in each invitation command's transaction.
  `docs/plans/5-collect-responses-along-condition-paths.md` reads its state, revision, deadline,
  and respondent inside its own transactions.
  `docs/plans/7-remove-responses-by-retention-withdrawal-and-erasure.md` reads it to find a
  person's invitations and deletes from it.
- `mondo.invitation_links` and `mondo.invitations`.
  `docs/plans/7-remove-responses-by-retention-withdrawal-and-erasure.md` deletes from both.
- The link marker in `Mondo.Invitation.Api`, its server resolver, and
  `Mondo.Invitation.Link.resolveLink`.
- `Mondo.Invitation.Precondition`, which `docs/plans/5-collect-responses-along-condition-paths.md` extends.
- `Mondo.Workers.Registry` and `mondo.timer_targets` for timers.
  `docs/plans/7-remove-responses-by-retention-withdrawal-and-erasure.md` adds kinds to it.
- The route prefixes `/my/` for a subject's own resources and `/link/` for a link holder's.
