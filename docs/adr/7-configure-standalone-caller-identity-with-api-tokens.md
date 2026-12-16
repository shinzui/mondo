---
type: Architecture Decision Record
title: Configure standalone caller identity with API tokens
description: An administrator provisions a bearer token for a person or agent in one organization.
docId: ADR-7
status: Accepted
date: 2026-12-16
generated:
  by: codex-cli/gpt-6.2-sol
  at: 2026-12-16T13:30:11Z
timestamp: 2026-12-16T13:30:11Z
originatingPlan: docs/plans/2-stand-up-the-runtime-walking-skeleton-with-one-instrument-command-end-to-end.md
---

# Configure standalone caller identity with API tokens

The owner approved one organization per Mondo deployment and administrator-provisioned
bearer tokens. The mounted JSON directory maps each SHA-256 token digest to its
subject and kind. An agent entry can name a person as the delegated owner. The
directory can also grant an independent operator permission.

Provision tokens using random bytes and keep credentials at the boundary. Mondo
compares digests in constant time. Both an absent and unknown token receive the
same 401 response and Bearer challenge. Restart the server with the updated
directory to rotate credentials or change delegation.
