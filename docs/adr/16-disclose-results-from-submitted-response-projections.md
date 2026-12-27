---
type: Architecture Decision Record
title: Disclose results from submitted response projections
description: Owner reads use live response authority, a rebuildable submitted path, and a shared disclosure policy.
docId: ADR-16
status: Accepted
date: 2026-12-16
generated:
  by: codex-cli/gpt-6.2-sol
  at: 2026-12-27T04:30:00Z
timestamp: 2026-12-27T04:30:00Z
originatingPlan: docs/plans/6-serve-results-and-progress-under-the-identity-policy.md
---

# Disclose results from submitted response projections

Build the answer and path-step tables with the response subscription. Aggregate
results from rows whose projection and live authority both say submitted and
that are either still reserved by an invitation or marked as a visitor's on
their live authority row. A visitor response has no reservation, so the flag
is the only proof; removal deletes that row, which drops the response from
every read. Use the revision attached to each step, so
older revisions contribute nothing to a question introduced later. A preserved
reservation does not keep removed data in results once live authority ends.

Check ownership and the attributed policy in the same database snapshot as the
read. The minimum group size applies to aggregate and program reads. Withhold
a breakdown containing small nonzero cells and omit any total that would reveal
them. Authorized owners can read one attributed submission directly. Voluntary
progress identifies submitters and gives everyone else a single count when it
can be disclosed.

Read progress from invitation and response authority so it reflects accepted
commands while workers are paused. Invitation totals count only invitations;
visitor submissions are a separate total disclosed under the same minimum
group rule. Return the response subscription cursor on
the projected reads. Scope pagination to the instrument, read, and revision
selection. A program must supply the selected revision on subsequent pages.

For the direct read and paged program read, look up the recipient reference
through the live reservation and pinned invitation in the same snapshot.
Disclose it on attributed link-holder submissions with a retained reference,
including submissions stored before this field was introduced. The signed-in
subject stays null. Aggregate results, answer history, progress, webhook facts
and respondent reads omit the reference. Apply the same visibility checks to the
reference and the rest of the submission.
