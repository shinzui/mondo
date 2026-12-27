---
type: Architecture Decision Record
title: Deliver invitation links once
description: Mondo issues a 256-bit credential once and uses its digest to authenticate link holders.
docId: ADR-13
status: Accepted
date: 2026-12-16
generated:
  by: codex-cli/gpt-6.2-sol
  at: 2026-12-27T04:30:51Z
timestamp: 2026-12-27T04:30:51Z
originatingPlan: docs/plans/4-issue-invitations-and-links-to-a-fixed-audience.md
---

# Deliver invitation links once

Mondo generates 32 random bytes for each link and returns their unpadded base64url
encoding only to the winning request. The Invitation event and authority record
keep its SHA-256 digest. The receiver supplies the credential in the Mondo-Link
header. The HTTP response is marked no-store. The request receipt records the
invitation and link generation. One active generation is enforced in PostgreSQL,
and each authorized operation rechecks that generation before acting.

A missing, malformed, unknown, revoked, expired or currently ineligible link
gets the same response. A replay of issue or rotation can recover the invitation
and generation. Link-only receipts use a separate actor scope keyed by invitation.

Voluntary invitations support initial issuance. The owner replacement endpoint
returns the same refusal throughout their lifecycle. Owner mutations use a
uniform acknowledgement where their outcome would disclose non-participation.
Voluntary expiry facts omit the invitation identifier, deadline, subject and
trace context. Voluntary issuance facts omit the deadline to prevent matching
it to the timestamp of a later expiry. Voluntary revocation omits the fact because even a redacted
conditional delivery could identify the result of an owner command.

The invitation form lives on the link service. The sender combines a configured
HTTPS origin, `/link/form#` and the newly disclosed token. The form serves a
fixed, uncached HTML document with hashed inline assets and a policy forbidding
framing and off-origin connections. It strips the fragment from browser history,
holds the credential in memory for the active page, and sends it as `Mondo-Link`
only to the link API. Leaving, restoring or opening another invitation clears
the previous form. Preview leaves the invitation unstarted. Start and Resume
each acknowledge the pinned revision before displaying answers.

The sender owns questionnaire selection and email. Forwarding grants the new
holder the same invitation access. An explicit credential expiry can be earlier
or later than the participation deadline. Outstanding writes must satisfy both.
