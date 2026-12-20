---
okf_version: "0.2"
---

# Files

- [profile.dhall](profile.dhall)

# Architecture Decision Record

- [Freeze reviewed revisions and question domains](10-freeze-reviewed-revisions-and-question-domains.md) - Publication binds a reviewed draft sequence to an immutable numbered revision and preserves each question's first published domain.
- [Deliver committed facts through a signed webhook](11-deliver-committed-facts-through-a-signed-webhook.md) - Public v1 facts have stable delivery identities and publish through a webhook using the Keiro outbox.
- [Pin invitations to a fixed audience and revision](12-pin-invitations-to-a-fixed-audience-and-revision.md) - Each Invitation stream owns one respondent's eligibility and keeps the revision recorded at issuance.
- [Deliver invitation links once](13-deliver-invitation-links-once.md) - Mondo issues a 256-bit credential once and uses its digest to authenticate link holders.
- [Validate answers against the pinned revision](14-validate-answers-against-the-pinned-revision.md) - Pure answer validation and path computation check each save against immutable question domains.
- [Reserve one response per invitation](15-reserve-one-response-per-invitation.md) - A durable reservation binds the snapshot-free response stream to the invitation throughout replay.
- [Disclose results from submitted response projections](16-disclose-results-from-submitted-response-projections.md) - Owner reads use live response authority, a rebuildable submitted path, and a shared disclosure policy.
- [Suppress and hard delete responses from a worklist](17-suppress-and-hard-delete-responses-from-a-worklist.md) - A durable worklist coordinates immediate suppression, verified hard deletion and bounded withdrawal delivery.
- [Prevent visitor replays after removal](18-prevent-visitor-replays-after-removal.md) - A spent visitor key blocks retries through the receipt window without retaining the removed response or its identifier.
- [Store public access on the instrument](19-store-public-access-on-the-instrument.md) - Public access is one versioned settings value on the Instrument aggregate, changed only by a person who owns it.
- [Pin the runtime cohort to published releases](2-pin-the-runtime-cohort-to-published-releases.md) - Mondo resolves its runtime and the Keiro DSL on GHC 9.12.4 against one verified Hackage snapshot.
- [Accept a visitor response as one command without an invitation](20-accept-a-visitor-response-as-one-command-without-an-invitation.md) - A visitor submission is one SubmitVisitorResponse command that creates a submitted response stream, flagged as a visitor's on its authority row.
- [Drop answers to skipped questions in one step](21-drop-answers-to-skipped-questions-in-one-step.md) - A whole-form submission keeps only answers to questions its path asks, and reports every other problem together.
- [Serve visitors from a separate process under a restricted role](22-serve-visitors-from-a-separate-process-under-a-restricted-role.md) - The public endpoint is its own executable, built from an internal library that cannot reach the authenticated server, and runs as a database role that cannot read any answer.
- [Check public submissions for automation without a third party](23-check-public-submissions-for-automation-without-a-third-party.md) - A public form read issues a signed, single-use token. A behavioral check that fails is answered exactly like an acceptance and stores nothing; a token problem is refused so a page can read the form again.
- [Cap a public instrument's daily intake and announce the full cap](24-cap-a-public-instruments-daily-intake-and-announce-the-full-cap.md) - Acceptances from visitors are counted per instrument and UTC day in PostgreSQL inside the guarded append. A full cap refuses new submissions until midnight, and the acceptance that fills it saves an instrument.intake_limit_reached fact.
- [Render the public form as HTML and let only allowed origins frame it](25-render-the-public-form-as-html-and-let-only-allowed-origins-frame-it.md) - The public process serves each public instrument as an HTML page with fixed wording localized per instrument, with a content security policy that lets only the owner's allowed origins frame it, and accepts form-encoded posts of that page or, with plain posts on, of the owner's own static form.
- [Let the owner discard visitor responses as a removal cause](26-let-the-owner-discard-visitor-responses-as-a-removal-cause.md) - The owner, an agent acting for the owner, or the operator discards one visitor response or every visitor response in a submission window with a previewed count, through the removal worklist under its own cause, with no fact and no change to the day's intake count.
- [Move the cohort to pg-migrate 1.3 over the Keiro and Kiroku caps](27-move-the-cohort-to-pg-migrate-1-3-over-the-keiro-and-kiroku-caps.md) - Mondo pins pg-migrate 1.3.0.0 at a later Hackage snapshot and lets the released Keiro and Kiroku migration packages, which cap pg-migrate at 1.2, build against it through allow-newer.
- [Confine the public role per row and accept the residual boundary risks](28-confine-the-public-role-per-row-and-accept-the-residual-boundary-risks.md) - Row-level policies confine the public role's response and rate-usage writes, and the public process remembers dropped submissions to answer replays consistently.
- [Mirror the response path in the served form's script](29-mirror-the-response-path-in-the-served-form-s-script.md) - The browser shows questions asked by the response path, and the server decides which answers are stored.
- [Keep Mondo packages free of Kikan bindings](3-keep-mondo-packages-free-of-kikan-bindings.md) - Mondo owns its service ports and checks the six packages for Kikan service dependencies.
- [Group a revision's questions into sections and page through them in the browser](30-group-a-revision-s-questions-into-sections-and-page-through-them-in-the-browser.md) - Optional marks on questions freeze section boundaries and headings with the revision, and the browser pages through them using one whole-form submission.
- [Select form wording by instrument and fixed pages by process](31-select-form-wording-by-instrument-and-fixed-pages-by-process.md) - An instrument's public access locale selects its fixed form wording, and uniform refusal pages use the process locale.
- [Exchange limiter usage between public replicas](32-exchange-limiter-usage-between-public-replicas.md) - Public replicas can share recent rate usage through PostgreSQL while each request remains subject to an in-memory admission check.
- [Identify instruments and commands in separate domains](4-identify-instruments-and-commands-in-separate-domains.md) - Each instrument owns one Keiro stream and a UUIDv7 TypeID distinct from its commands.
- [Pin the Effectful 2.7 runtime cohort](5-pin-the-effectful-2-7-runtime-cohort.md) - Keiro 0.28.0.0 builds with Effectful 2.7 within the verified Hackage snapshot.
- [Separate instrument authority and query projections](6-separate-instrument-authority-and-query-projections.md) - Instrument command authority and the query view have distinct projection owners and rebuild groups.
- [Configure standalone caller identity with API tokens](7-configure-standalone-caller-identity-with-api-tokens.md) - An administrator provisions a bearer token for a person or agent in one organization.
- [Authorize instrument operations by ownership](8-authorize-instrument-operations-by-ownership.md) - Mondo authorizes instrument operations against the owner supplied by the command authority.
- [Store accepted command receipts with the append](9-store-accepted-command-receipts-with-the-append.md) - A receipt claimed inside the event transaction recovers the accepted result after a lost response.
- [Keep structured questioning in one Mondo bounded context](mondo-bounded-context.md) - Instrument, Invitation and Response own separate invariants inside one service and one database.
