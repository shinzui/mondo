---
id: 13
slug: let-an-agent-acting-for-the-owner-discard-visitor-responses
title: "Let an agent acting for the owner discard visitor responses"
kind: exec-plan
created_at: 2026-12-17T15:25:37Z
intention: "intention_01ma06vyhjeg8b0wqk3erey3n1"
master_plan: "docs/masterplans/2-serve-landing-pages-public-instruments-behind-an-abuse-resistant-endpoint.md"
provenance:
  created_by:
    model: "claude-opus-5-5"
    harness: "claude-code"
    at: 2026-12-17T15:25:37Z
  revisions:
    - model: "claude-opus-5-5"
      harness: "claude-code"
      at: 2026-12-17T15:35:36Z
      mode: "implement"
      note: "M1 and M2 complete: agent discards, owner-agent audit role, retired discard_requires_person"
---

# Let an agent acting for the owner discard visitor responses

This ExecPlan is a living document. The sections Progress, Surprises & Discoveries,
Decision Log, and Outcomes & Retrospective must be kept up to date as work proceeds.
If durable project context changes, update or create ADRs in docs/adr/ in the same change.
Record friction met while implementing in the friction-log bundle as it occurs (see FRICTION.md).


## Purpose / Big Picture

A public form collects spam that gets past every automated check. Today only the instrument's
owner, using a person's token, or the operator can discard it. An agent that acts for the
owner gets `403 discard_requires_person`. On 2026-12-17 the owner replaced that provisional
rule: an agent that acts for the owner may discard, with the same rights as the owner. That
covers a single response and a window of submission times up to the configured limit, so a
triage agent can clean up a flood without a person in the loop.

After this change, an agent token whose `actsFor` names the instrument's owner gets the
following on the four routes under `/instruments/{instrumentId}/visitor-responses`:

- the preview: `200`;
- a window discard: `202`, or `200` with a count of zero;
- a single discard: `202`;
- the status read: `200`.

Every other rule of a discard is unchanged. The removal audit records the role `owner-agent`.
An agent that acts for another owner, or for no one, still gets `404 instrument_not_found`.
The problem code `discard_requires_person` is retired.


## Progress

- [x] M1: An agent acting for the owner can discard. Acceptance:
  - `cabal test mondo-server-discard --enable-tests` passes with the agent previewing and
    discarding the three-response window;
  - the audit row of that window says `discard/owner-agent`;
  - the person and agent of another owner get `404 instrument_not_found` on all four routes.
- [x] M2: The documents agree. Acceptance:
  - ADR-26, the README guide, `docs/initial-spec.md` section 16 item 2 and the OpenAPI
    document no longer require a person;
  - `nix develop -c just check` exits 0.

2026-12-17: Both milestones are accepted.

- `mondo-server-discard` passes. The agent reads the owner's discard, previews three, is
  refused a stale count with `409`, and discards the window with `202`. The audit reads
  `discard/owner-agent`, and the other person and that person's agent get `404` on all
  four routes.
- `just check` exits 0 with every suite passing, conformance in `run.7qAueW`.
- The OpenAPI documents did not change, because they list no problem codes.


## Surprises & Discoveries

- The worker-level proof in `mondo-workers/test-removal/Main.hs` also asserted the old
  rule. Its first refusal was an agent acting for the owner, and once allowed, that agent
  discarded the whole 1,000-response flood, so every later assertion failed. The refusal
  now uses an agent acting for another owner, which keeps the check that an agent is
  bounded by the owner it acts for.
- `just new-migration` produced `0021-allow-an-owner-s-agent-to-discard.sql` and its
  manifest line with no manual repair. That is the first migration since FRIC-7 was
  resolved by pg-migrate 1.3.0.0 under ADR-27.


## Decision Log

- Decision: An agent whose owner (its `actsFor`) is the instrument's owner may discard a
  single response or a window, up to the same `limits.discard-responses` as the owner.
  Rationale: The owner replaced the provisional person-only rule on 2026-12-17, so that a
  triage agent can clear a flood. The previewed count still guards a window, and only
  visitor responses can be removed.
  Date: 2026-12-17

- Decision: The audit records the requesting role `owner-agent`, not the agent's identity.
  Rationale: [ADR-17](../adr/17-suppress-and-hard-delete-responses-from-a-worklist.md)
  keeps audits free of identities: cause, requesting role, timestamps and count. The
  instrument on the audit row implies the owner. The command receipt names the agent for
  its retry window. The owner chose this on 2026-12-17.
  Date: 2026-12-17

- Decision: Retire the problem code `discard_requires_person` rather than keep an unused
  code.
  Rationale: No route can return it any more. A code that clients cannot receive misleads
  the generated OpenAPI document and client authors. No deployment has served it.
  Date: 2026-12-17


## Outcomes & Retrospective

2026-12-17, complete. An agent acting for the instrument's owner can preview, discard one
visitor response or a window up to the configured limit, and read the status, exactly as
the owner can. The audit records the role `owner-agent` and no identity. An agent of
another owner finds no instrument. `discard_requires_person` is retired. The change was a
guard and a role: no route, request or response changed shape.

[ADR-26](../adr/26-let-the-owner-discard-visitor-responses-as-a-removal-cause.md) carries
the amendment. No friction was recorded under this plan.


## Context and Orientation

Mondo is a Haskell service, built with cabal from the repository root inside `nix develop`.
It has six packages:

- `mondo-core`: domain and persistence;
- `mondo-api`: the Servant API types, problem codes and the OpenAPI document;
- `mondo-server`: handlers and the HTTP servers;
- `mondo-workers`: background work;
- `mondo-migrations`: SQL migrations under `mondo-migrations/migrations/application`, with
  the ordered list in `manifest` beside them;
- `mondo-client`.

**Callers.** A caller is a bearer token from the operator's token directory. The type is
`Mondo.Subject.Caller` in `mondo-core/src/Mondo/Subject.hs`. Its fields are:

- `subject`;
- `kind`, `Person` or `Agent`;
- `delegatedOwner`, the person an agent acts for, written `actsFor` in the token directory;
- `operator`.

`callerOwner caller` is `delegatedOwner` when it is set, and otherwise `subject`.
`Mondo.Authorization.authorize` in `mondo-core/src/Mondo/Authorization.hs` permits a caller
whose `callerOwner` is the owner. It always denies the `Publish` permission to an agent.

**Discards.** A discard is a removal of visitor responses on one instrument. Visitor
responses are submitted through the public endpoint, not by invitation.
[ADR-26](../adr/26-let-the-owner-discard-visitor-responses-as-a-removal-cause.md) records
its rules, and [ADR-17](../adr/17-suppress-and-hard-delete-responses-from-a-worklist.md)
records the removal worklist it uses. Two places enforce who may discard:

- `mondo-server/src/Mondo/Removal/Handler.hs`, `visitorDiscardHandlers`. Its local
  `permittedWith` checks the caller in this order:
  1. a missing instrument is `404 instrument_not_found`;
  2. the operator passes;
  3. a `callerOwner` that is not the owner is `404 instrument_not_found`;
  4. a caller that is not a `Person` is `403 discard_requires_person`.
- `mondo-core/src/Mondo/Removal.hs`, `discardAuthority`. Inside the transaction it
  rechecks the caller against the owner it locked. It returns `ByOperator` for the
  operator, `ByOwner` when `authorize caller Publish owner` permits, and otherwise
  nothing, which is `RemovalForbidden`. `causeDetails` turns `Discard ByOwner` into the
  audit's `("discard","owner")` and `Discard ByOperator` into `("discard","operator")`.

**The audit table.** `mondo.removal_audit` restricts the column `authorized_by` with
`removal_audit_authorized_by_check`. It restricts the pair `(cause, authorized_by)` with
`removal_audit_cause_authority`. Both were last set in
`mondo-migrations/migrations/application/0020-allow-discard-as-a-removal-cause.sql`. A
trigger forbids changing a decision once written.

**The problem code.** `DiscardRequiresPerson` is defined in
`mondo-api/src/Mondo/Api/Problem.hs`.

**Tests and documents.** The HTTP test is `mondo-server/test/DiscardTest.hs`, the cabal suite
`mondo-server-discard`. It has four tokens:

- `ownerToken`, the person `person:discard-owner`;
- `agentToken`, the agent `agent:discard-agent` acting for that owner;
- `otherToken`, another person;
- `operatorToken`.

It currently expects the agent to get 403 on all four routes. The README section "Discarding
spam from a public form" and `docs/initial-spec.md` (sections 10, 13 and 16) describe the
person-only rule.

No ADR other than ADR-17 and ADR-26 bears on this change.


## Plan of Work

**M1, behavior.**

1. **Core.** In `mondo-core/src/Mondo/Removal.hs`, add `ByOwnerAgent` to
   `DiscardAuthority`. Make `discardAuthority` return:
   - `ByOperator` for the operator;
   - `ByOwner` for a `Person` whose `callerOwner` is the owner;
   - `ByOwnerAgent` for an `Agent` whose `callerOwner` is the owner.

   Then map `Discard ByOwnerAgent` to `("discard","owner-agent")` in `causeDetails`, and
   update the comments that say "as a person".
2. **Migration.** Add one with
   `nix develop -c just new-migration "allow an owner's agent to discard"`. It replaces both
   check constraints so that `owner-agent` is allowed, and `('discard','owner-agent')` is
   allowed as a pair. It changes no rows.
3. **Handler.** In `mondo-server/src/Mondo/Removal/Handler.hs`, remove the `Person` guard
   from `permittedWith` and update its comment.
4. **Problem code.** Remove `DiscardRequiresPerson` from `mondo-api/src/Mondo/Api/Problem.hs`.
5. **Test.** In `mondo-server/test/DiscardTest.hs`:
   - add `otherAgentToken`, an agent acting for `person:discard-other`;
   - make the refusal loop expect `404 instrument_not_found` for `otherToken` and
     `otherAgentToken`;
   - have `agentToken` preview the three-response window and discard it, including the stale
     count `409`;
   - assert that the window's audit row reads `discard/owner-agent`;
   - assert that the agent can read the status of the owner's single discard.

**M2, documents and gate.**

- Amend ADR-26: an agent acting for the owner may discard, recorded as `owner-agent`, and
  `discard_requires_person` is retired. Advance its `timestamp`, run `okf log add`, and
  update its `docs/adr/index.md` line.
- Update the README guide and the specification:
  - sections 10 and 13, which describe who may discard;
  - section 16 item 2, where the discard answer is recorded as replaced on 2026-12-17;
  - section 17, where it names the audit roles.
- Update the plain-text and table descriptions in `docs/artifacts/mondo-architecture.html`
  that say "the owner as a person".
- Regenerate the OpenAPI documents with `nix develop -c just openapi`, then run the full gate.


## Concrete Steps

Run everything from the repository root.

```bash
nix develop -c just new-migration "allow an owner's agent to discard"
nix develop -c cabal build all --enable-tests
nix develop -c cabal test mondo-server-discard --enable-tests
nix develop -c just openapi
nix fmt
nix develop -c just check
```

The migration command prints the new file's name. pg-migrate 1.3 names it
`0021-allow-an-owners-agent-to-discard.sql` or similar, and appends it to the manifest.


## Validation and Acceptance

`cabal test mondo-server-discard --enable-tests` passes when all of the following hold:

- The agent's preview of the three-response window answers `200` with count 3.
- The agent's stale window answers `409 discard_count_changed`.
- The agent's right count answers `202` with count 3, and the owner's counts drop from
  (5, 4) to (2, 1) at once.
- `SELECT cause||'/'||authorized_by FROM mondo.removal_audit` for that removal reads
  `discard/owner-agent`.
- The other person and the other person's agent get `404 instrument_not_found` on the
  preview, the window discard, the single discard and the status read.

The rest of the suite proves that nothing else about discards changed: completion, replay
refusal, the held webhook send, and the schema scan finding none of the discarded
identifiers.

`nix develop -c just check` exits 0. It also runs the HTTP conformance drill, the OpenAPI
drift check, the ports boundary and OKF validation.


## Idempotence and Recovery

The migration only replaces two check constraints, so it is safe on any database at 0020.
To roll it back, restore the 0020 constraints. That fails only if an `owner-agent` audit row
already exists, which is the intended guard. The code steps are ordinary edits, so the tests
can be rerun freely.


## Interfaces and Dependencies

This plan requires EP-5, [discarding](12-discard-visitor-responses-singly-and-in-bulk.md), to
be Complete, which it is. It changes:

- the `Mondo.Removal.DiscardAuthority` type in `mondo-core`, which gains `ByOwnerAgent`;
- the audit vocabulary, which gains `owner-agent`;
- the problem-code set in `Mondo.Api.Problem`, which loses `discard_requires_person`.

No route, request or response shape changes. No other child plan consumes these.
