---
type: Architecture Decision Record
title: Serve visitors from a separate process under a restricted role
description: The public endpoint is its own executable, built from an internal library that cannot reach the authenticated server, and runs as a database role that cannot read any answer.
docId: ADR-22
status: Accepted
date: 2026-12-17
generated:
  by: claude-code/claude-opus-5-5
  at: 2026-12-17T01:24:26Z
timestamp: 2026-12-17T01:24:26Z
originatingPlan: docs/plans/9-stand-up-the-isolated-public-endpoint-with-a-json-form-read-and-submission.md
---

# Serve visitors from a separate process under a restricted role

## Context

A visitor submits answers with no credential
([ADR-20](20-accept-a-visitor-response-as-one-command-without-an-invitation.md)).
The authenticated server holds tokens, receipts for people and link holders,
and every owner read. A flaw in code that serves anonymous callers must not
reach those, and a compromised public process must not be able to read what
respondents answered.

## Decision

Visitors are served by a second executable, `mondo-public`, which never
shares a listener, a route or a credential with `mondo-server`. Its code is
the internal library `mondo-server:public-endpoint`. The parts both HTTP
processes need (the probe-aware listener, the request log, problem formatting
and the body limit) live in `mondo-server:http-edge`. The ports boundary check
fails if the public library or executable depends on the main server library,
the workers or the client.

The process runs as its own database role, created from
`mondo-migrations/public-grants.sql`, which grants only what startup and one
submission need. Where a needed statement would reach other rows, row-level
security confines the role. A permissive policy keeps every other role as it
was, and restrictive policies apply to the public role alone:

- it sees no row of `kiroku.events`, which is all a new response stream needs;
- it sees and writes only visitor rows in `mondo.command_receipts`,
  `mondo.response_state` and `mondo.timer_targets`;
- it may lock rows in `mondo.instrument_state` and
  `keiro.keiro_projection_rebuild_groups` but not change them.

It has no privilege at all on answer, identity, invitation or removal tables.
It never writes the projection catalog. It starts through a verifying
bootstrap that refuses to serve unless the migrations are applied, the
registered catalog matches the compiled one exactly, and the response views
need no replay. It asks the last through a security-definer function that
returns one boolean.

The endpoint has one refusal for a form it will not serve. An unknown or
malformed identifier, a draft, a closed instrument and an instrument with
public access off all get the same `404 form_not_found`, byte for byte, on
every method. The body limit and the entry count are checked before any
lookup.

A request with no `Origin` may read and submit. A present `Origin` must be
one the owner allows, or a submission is refused with `403
origin_not_allowed`. An allowed origin is named in
`Access-Control-Allow-Origin` on that response alone, never as `*` and never
with credentials. Every response is `no-store` and carries no cookie, and the
process reads neither `Cookie` nor `Authorization`. It ignores incoming trace
context. It is published on a hostname of its own.

## Consequences

`public-grants.sql` must be reapplied after every upgrade, as
`runtime-grants.sql` is. Enabling row-level security on the confined tables is
invisible to the owner and to roles without a restrictive policy, but a new
Keiro or Kiroku statement on the public path may need a new grant. The
`mondo-server-public-role` suite finds it first.

The public process can start only after `mondo-server` has registered the
catalog or `mondo-server adopt-projections` has run against the same
database. A deployment that upgrades must therefore start the server before
the public process.

The rate limits, the daily cap and the automation check apply at this
boundary, between the body limit and the routes. The HTML form and plain
form posts are later representations of the same two operations.

## Evidence

`mondo-server-public-role` measures the grants. Under the role, the form
read, a submission and its replay succeed. `SELECT` on sixteen answer,
identity, invitation, removal and snapshot tables is `permission denied`. The
role sees no event while the owner sees both seeded answers in event
payloads. Startup is refused for each of the four unmet conditions and
changes no registration. `mondo-server-public` and the `public` Hurl suite
check the refusal order, the uniform `404` and the headers.
