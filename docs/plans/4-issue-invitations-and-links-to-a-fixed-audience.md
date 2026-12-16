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

- [ ] M1: The `Invitation` aggregate is declared, generated, and proven by the domain
      harness.
- [ ] M2: Inviting a list of subjects creates one invitation per subject, only for an open
      instrument, and a second call creates none.
- [ ] M3: A link is issued, resolved, replaced, and revoked, and every refusal of a token is
      the same response.
- [ ] M4: The timer worker runs in `mondo-worker`, a passed deadline expires an invitation,
      and closing an instrument expires its outstanding invitations.
- [ ] M5: The my-invitations query, the three facts, the routes, and the `invitations` Hurl
      suite are complete.


## Surprises & Discoveries

(None yet.)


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
  digest. The API takes the token in a request header and never in a URL. The operator may
  configure a URL template, and the issue response then also returns the template with the
  token filled in.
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

- Decision (provisional): Inviting a subject whose invitation was revoked, declined, or has
  expired returns that invitation and creates no second one.
  Rationale: This is the literal reading of "at most one invitation". Asking the same person
  again is a later command, if it is wanted.
  Date: 2026-12-16

- Decision: A timer's command carries the deadline it was scheduled for and does nothing
  when the invitation's deadline has since changed.
  Rationale: Keiro timers fire at or after their time and are not removed by an extension. A
  stale timer must be harmless.
  Date: 2026-12-16


## Outcomes & Retrospective

(To be filled during and after implementation.)


## Context and Orientation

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

- `mondo.instrument_state`, one row per instrument, written in the transaction of every
  instrument command. Its columns include `state`, `current_revision`, `identity_policy`, and
  `default_deadline`.
- `Mondo.Subject`, `Mondo.Authorization`, `Mondo.Receipt`, `Mondo.Server.Seam`,
  `Mondo.Api.Problem`, and `Mondo.Api.Auth`: the caller, the permission check, the request
  receipt seam, the problem type, and the `Authenticated` route marker.
- The fact contract `mondo.v1` in `domain/mondo/contract.keiro`, the producer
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
- An invitation's **state** is asked, started, submitted, declined, revoked, or expired.
- A **durable timer** is a row that the runtime turns into a call at or after a set time,
  surviving restarts.
- A **precondition** is a check inside the transaction that appends an event; it can cancel
  the transaction. An **inline projection** writes a table in that same transaction.

Runtime facts, checked against the Keiro source in `mori://shinzui/keiro` on 2026-12-16.
Confirm each against the pinned release.

- `Keiro.Timer` exports `scheduleTimerTx`, `scheduleTimerOnceTx`, and `cancelTimerTx`, which
  run inside a transaction, and `runTimerWorker`, which polls for due timers. The guide is
  `docs/user/process-managers-and-timers.md` in `mori://shinzui/keiro`; no document URI is
  registered for it yet.
- `Keiro.Projection.runDomainCommandWithCatalogProjectionsGuarded` runs a command, its inline
  projections, and a precondition in one transaction. A unique-constraint violation raised
  in that transaction surfaces as a store error; Shiori's
  `shiori-core/src/Shiori/Command.hs` in `mori://shinzui/shiori` shows how to catch it and
  read the existing row.

Standards to read, resolved with `mori path <uri>`:
`mori://shinzui/keiro-runtime-patterns/docs/architecture-domain-design`,
`.../docs/keiro-identifier-domains`, `.../docs/messaging-process-managers`,
`.../docs/keiro-dead-timer-resume`, `.../docs/kiroku-transactions-and-projections`,
`.../docs/messaging-kiroku-subscriptions`, `.../docs/messaging-outbox`, and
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
`shared.keiro`. The aggregate `Invitation` has the states `Missing`, `Asked`, `Started`,
`Submitted`, `Declined`, `Revoked`, and `Expired`, and registers for the deadline and the
number of the active link. Its commands, each with an event that copies its fields:

- `InviteSubject`: invitation, instrument, revision, identity policy, whether the instrument
  is voluntary, subject, subject kind, optional deadline, issuer, time.
- `InviteLinkHolder`: the same without a subject, and with an optional recipient reference,
  an opaque text of at most 256 characters that the issuer chooses and Mondo never
  interprets.
- `IssueLink`: link number, digest, expiry, issuer, time. Accepted only for a link holder's
  invitation in the state asked or started. The number must be the active number plus one.
- `RevokeLink`, `RevokeInvitation`, and `ExtendDeadline`. An extension must be later than the
  current deadline.
- `DeclineInvitation`, from asked or started.
- `ExpireInvitation`, carrying the deadline it was scheduled for. It is a no-op unless that
  equals the current deadline and the state is asked or started.
- `ExpireInvitationOnClose`, a no-op unless the state is asked or started.
- `RecordStarted`, which moves asked to started, and `RecordSubmitted`, which moves asked or
  started to submitted. Each carries only the invitation and a time. `docs/plans/5-collect-responses-along-condition-paths.md` issues
  them.

Declare the operations that route each command to the stream named by the invitation
identifier. Scaffold, paste the Cabal fragment, and cover every transition in the domain
harness, including each no-op.

**Milestone 2: issuing to an audience.** Add a migration for `mondo.invitation_identity`:
invitation (primary key), instrument, subject and subject kind (null for a link holder),
recipient reference (null unless given), revision, state, deadline, and updated at. Add a
unique index on instrument and subject where the subject is not null, and one on instrument
and recipient reference where that is not null. An inline projection writes this row in the
transaction of every invitation command.

The precondition for both invite commands reads the instrument's row in
`mondo.instrument_state` with `FOR SHARE` and refuses with `instrument_not_open` unless the
state is open. The handler takes the revision, the identity policy, the voluntary flag, and
the default deadline from that row; if the revision in the command no longer equals the row's, the precondition
refuses and the handler reads again. Because closing an instrument updates the same row, no
invitation can be created after a close commits. Put the preconditions of all invitation
commands in one module, `mondo-core/src/Mondo/Invitation/Precondition.hs`; `docs/plans/5-collect-responses-along-condition-paths.md`
extends the ones that end an invitation.

Add `Mondo.Invitation.Api` and `Mondo.Invitation.Handler`. `POST /instruments/{id}/invitations`
takes a list of subjects, each with a kind, and an optional deadline. It refuses a list
longer than the configured limit, 1,000 by default, with `413 audience_too_large`. For each
subject it first looks for an existing row; if none, it mints an identifier and runs
`InviteSubject` through the seam under a key derived from the request's key and the subject.
A unique violation means a concurrent call won; read the row and report that invitation. The
answer lists every subject with its invitation, its state, and whether it was created by
this call. A retry of an interrupted call completes what was left.

**Milestone 3: links.** Add a migration for `mondo.invitation_links`: digest (`bytea`,
primary key), invitation, link number, expires at, and revoked at. An inline projection
writes it from `LinkIssued`, `LinkRevoked`, and from any event that ends the invitation.

Add `Mondo.Invitation.Link` in `mondo-core`: `newLinkToken`, which draws 32 bytes from the
operating system's generator and encodes them as base64url without padding;
`linkDigest`; and `resolveLink`, which looks a digest up and returns the invitation only when
the link is not revoked, its expiry is in the future, and the invitation's state is asked,
started, or submitted. A submitted invitation still resolves so that a link holder can read
back what they submitted, and later withdraw it, until the link expires. Every other outcome
is one value, `LinkRefused`, with no reason attached.

In `mondo-api` add `Mondo.Api.Link`, a route marker like `Authenticated` that reads the token
from the header `Mondo-Link` and resolves it. `LinkRefused`, a missing header, and a
malformed token all produce `404 link_not_found` from one code path with one body.

Routes: `POST /instruments/{id}/link-invitations` creates a link holder's invitation and its
first link and answers with the token; `POST /invitations/{id}/links` issues a replacement
and revokes the active link; `POST /invitations/{id}/links/{number}/revoke`;
`POST /invitations/{id}/revoke`; and `PUT /invitations/{id}/deadline`. The owner needs the
`Ask` permission for each. A link's expiry defaults to the invitation's deadline, or to a
configured lifetime of 30 days when there is none, and may not exceed a configured maximum of
180 days. Add the settings for both lifetimes and for the optional URL template.

For the link holder: `GET /link/invitation` returns the invitation, the instrument's title,
and the deadline, and `POST /link/decline` declines it. For a subject:
`POST /my/invitations/{id}/decline`.

The receipt for a link issue stores the invitation and the link number and never the token
or the digest. Add a test that searches the server's log output and the recorded spans of a
full link exchange for the token and finds nothing.

**Milestone 4: deadlines.** Add `Mondo.Workers.Timers` in `mondo-workers`: a registry from a
timer kind to a handler, and the worker that runs `runTimerWorker` over it. Register it in
`Mondo.Workers.Registry`. Add the kind `invitation-deadline`, whose payload is the invitation
and the deadline and whose handler issues `ExpireInvitation`.

Schedule the timer in the transaction of the command that sets a deadline: both invite
commands and `ExtendDeadline`. An extension schedules a new timer and leaves the old one to
fire as a no-op.

Add `Mondo.Invitation.Worker`, a subscription over `InstrumentClosed`. For that instrument it
reads from `mondo.invitation_identity` every invitation in the state asked or started and
issues `ExpireInvitationOnClose` to each. It is safe to run again, because the command is a
no-op for an invitation that has already ended.

**Milestone 5: query, facts, and proof.** Add the table `mondo.invitations` as a subscription
read model declared in `domain/mondo/read-side.keiro`: invitation, instrument, subject,
state, deadline, issued at, and the times of each later state. `GET /my/invitations` returns
the caller's invitations with the instrument's title, newest first, paginated as
`mori://shinzui/haskell-jitsurei/docs/api-relay-pagination` describes.

Add `invitation.issued`, `invitation.revoked`, and `invitation.expired` to the contract and
to the producer. Each carries the instrument, the invitation, the revision, and the
deadline. It names the subject only when the invitation's identity policy is attributed, and
`invitation.expired` names no subject on a voluntary instrument, where not answering is
reported for no individual. A fact never carries a token, a digest, or a recipient
reference.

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
{"invitationId":"invitation_01...","state":"asked","link":{"number":1,"token":"q3Zk...","expiresAt":"2027-01-15T00:00:00Z"}}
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
  the deadline before it passes leaves the invitation asked when the first timer fires.
- A workers test closes an instrument with one asked, one started, and one submitted
  invitation. The first two expire and the third is unchanged.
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

Prerequisite: `docs/plans/3-model-instruments-questions-and-immutable-revisions.md` is Complete. No new library is needed beyond `crypton`, which
is already a dependency.

What later plans depend on:

- The `Invitation` aggregate, and in particular `RecordStarted`, `RecordSubmitted`, and the
  events `InvitationRevoked`, `InvitationDeclined`, `InvitationExpired`, and the event of
  `ExpireInvitationOnClose`, which the worker of `docs/plans/5-collect-responses-along-condition-paths.md` reacts to.
- `mondo.invitation_identity`, written in each invitation command's transaction. `docs/plans/5-collect-responses-along-condition-paths.md` reads its state, revision, deadline, and respondent inside its own transactions. `docs/plans/7-remove-responses-by-retention-withdrawal-and-erasure.md` reads it to find a person's invitations and deletes from it.
- `mondo.invitation_links` and `mondo.invitations`. `docs/plans/7-remove-responses-by-retention-withdrawal-and-erasure.md` deletes from both.
- `Mondo.Api.Link`, the route marker that turns a `Mondo-Link` header into an invitation, and
  `Mondo.Invitation.Link.resolveLink`.
- `Mondo.Invitation.Precondition`, which `docs/plans/5-collect-responses-along-condition-paths.md` extends.
- `Mondo.Workers.Timers`, the timer registry. `docs/plans/7-remove-responses-by-retention-withdrawal-and-erasure.md` adds kinds to it.
- The route prefixes `/my/` for a subject's own resources and `/link/` for a link holder's.
