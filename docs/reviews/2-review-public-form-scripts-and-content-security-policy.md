---
type: Review
title: Independent review of the public form scripts and content security policy
description: The public form renderer keeps authored data escaped, derives its inline script hashes from the emitted scripts, and preserves whole-form validation.
generated:
  by: codex-cli/gpt-6.2-sol
  at: "2026-12-20T03:37:59Z"
reviewId: REV-2
subject: mori://shinzui/mondo
subjectKind: component
component: Mondo.Public.Html
reviewedSha: "e30d2bb6535992c4189d7caa74cda8d5462db328"
coverage: full
reviewedAt: "2026-12-20T03:37:59Z"
reviewerKind: model
reviewer: "process:codex-cli"
provider: openai
model: gpt-6.2-sol
effort: unspecified
outcome: approved
dimensions:
  - correctness
  - security
  - test-coverage
context: "An independent Codex worker read Mondo.Public.Html, the scripts it embeds, the form policy caller, the response condition and form conversion paths, and their corresponding tests. Scoped to the served form and its browser controls."
---

# Independent review of the public form scripts and content security policy

The public form renderer and both inline scripts are approved at
`e30d2bb` for the scope in this record.

## Review observations

- The renderer escapes authored and submitted values as HTML text or attribute
  values. Condition data travels as JSON inside an escaped attribute. The script
  parses that attribute as data and assigns generated interface text through
  `textContent`.
- The renderer uses the same two embedded script strings to emit the script
  elements and calculate their CSP hashes. The policy limits other resource
  loads through its default directive and preserves the separate form action
  and framing directives. Fixed refusal pages retain their script-free policy.
- The path script disables the controls it hides and restores controls it
  disabled when the earlier answers change. Paging changes the visibility of
  entire sections without dropping the earlier sections' answers. The server
  still computes and validates the full response. The existing proof-of-work
  script retains control of Send's disabled state.
- The pinned condition fixtures passed independently under Bun. All 450 paths
  and page sets agreed and the chained controls restored together. The
  repository's public tests passed, including the comparison of the two emitted
  script bodies with the two declared hashes. The full Chrome run is tracked
  separately in the paging plan.

The separate pre-exposure review of the public endpoint remains tracked in
the [roadmap](../roadmap.md#gates-open-on-finished-work).
