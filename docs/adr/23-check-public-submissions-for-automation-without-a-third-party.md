---
type: Architecture Decision Record
title: Check public submissions for automation without a third party
description: A public form read issues a signed, single-use token. A behavioral check that fails is answered exactly like an acceptance and stores nothing; a token problem is refused so a page can read the form again.
docId: ADR-23
status: Accepted
date: 2026-12-17
generated:
  by: codex-cli/gpt-6.2-sol
  at: 2026-12-20T04:14:57Z
originatingPlan: docs/plans/10-bound-public-intake-with-limits-and-a-built-in-automation-check.md
---

# Check public submissions for automation without a third party

## Context

A public instrument accepts answers from anyone who has its link
([ADR-20](20-accept-a-visitor-response-as-one-command-without-an-invitation.md),
[ADR-22](22-serve-visitors-from-a-separate-process-under-a-restricted-role.md)).
Without a check, a script can fill an owner's results and the webhook with
made-up responses. Challenge services stop scripts, but they cost a visitor a
cookie, sometimes an account, and their address and behavior handed to
another company. Mondo promises respondents the opposite.

## Decision

The check is built in. No third-party challenge service is called. The
owner approved this on 2026-12-16.

Each form read issues a token: an HMAC-SHA256 signature over the instrument,
the revision, the time of issue in milliseconds and a random 16-byte nonce.
The page sends it back with the answers. The nonce is the submission's
request key, so one token admits one response; a second submission of the
token with the same answers is a replay, and with other answers
`409 request_key_conflict`. With a token, `Idempotency-Key` is ignored.

There are three behavioral checks:

- a decoy field, `website`, that a person never sees. A value that is not
  an empty string counts as filled;
- a minimum time between the read and the submission, two seconds by
  default, with five seconds of tolerance for a replica's clock that runs
  ahead;
- a proof of work, sixteen leading zero bits of SHA-256 over the token and a
  counter, which is required only when the owner asks for it.

A submission that fails any of these is answered `200 {"status":"received"}`,
exactly like an accepted one, and stores nothing: no response, no receipt and
no fact. A different refusal would tell the sender which check to defeat.

A token problem is refused, because a real visitor can meet one:

| Problem | Answer |
|---|---|
| Missing, plain posts off | `400 form_token_required` |
| Signature wrong, another instrument, older than the maximum age | `409 form_expired` |
| For a revision that is no longer current | `409 form_changed` |

A page answers each by reading the form again. The maximum age, two hours by
default, must be shorter than the receipt window, or the process will not
start: a token must not outlive the receipt that turns its retry into a
replay. Keys rotate by configuring the old key as a previous key until the
maximum age has passed. A token from a removed key is refused, not dropped,
so a rotation done wrong fails loudly instead of swallowing every real
submission.

Checks run in a fixed order, and the first one that applies decides the
answer: the body limit, the rate limit, a form that is not served, the
origin, the token, the behavioral checks, and then the answers. A filled
decoy therefore wins over invalid answers, and a foreign origin wins over a
filled decoy.

## Amendment

On 2026-12-17 the first boundary review
([REV-1](../reviews/1-boundary-review-of-the-public-endpoint-before-first-exposure.md))
showed that a drop could be told from an acceptance. Invalid answers
answered `200` when the decoy was filled and `422` otherwise, and a retry of
a dropped token with other answers did not answer `409`. The answers are now
checked before the behavioral verdict takes effect: a drop with invalid
answers is `422 answer_invalid`, as an acceptance would be. The process
remembers each dropped token with its answers' fingerprint, so a retry
answers as an acceptance's retry would
([ADR-28](28-confine-the-public-role-per-row-and-accept-the-residual-boundary-risks.md)).
A foreign origin still wins over everything after the rate limit.

## Consequences

A visitor's browser keeps nothing, and a token carries no client address.
The optional rate exchange stores hourly client and network pseudonyms with
counts and no form identifier. The proof of work costs a visitor's
device a fraction of a second at sixteen bits. It is off unless the owner
turns it on.

The check stops casual scripts, not a determined sender who reads the form,
waits and leaves the decoy empty. Against such a sender, the rate limits and
the daily cap ([ADR-24](24-cap-a-public-instruments-daily-intake-and-announce-the-full-cap.md))
bound the damage, and the owner can discard what got through.

Because a drop looks like an acceptance, an owner cannot see one in their
results. The owner's hourly intake report shows dropped and refused
submissions by kind.

The form token key is a secret of the public process alone. Losing it lets
anyone mint tokens, bypassing the decoy and time checks. Where sharing is
enabled, the key also lets a holder match stored usage digests to candidate
addresses. [ADR-32](32-exchange-limiter-usage-between-public-replicas.md)

## Evidence

`mondo-server-public` checks each row of the plan's table, the exact
minimum and maximum edges, rotation with a previous key, proof of work and
the order of checks. The `public` and `intake` Hurl suites check them over
HTTP. In `tests/api/intake-drill.py`, a thousand tokenless submissions and a
thousand sent at once with the decoy filled store nothing.
