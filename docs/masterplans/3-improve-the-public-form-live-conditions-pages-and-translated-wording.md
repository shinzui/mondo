---
id: 3
slug: improve-the-public-form-live-conditions-pages-and-translated-wording
title: "Improve the public form: live conditions, pages and translated wording"
kind: master-plan
created_at: 2026-12-19T23:49:13Z
intention: "intention_01ma8bb4kkekza3vsc045ddket"
provenance:
  created_by:
    model: "claude-fable-5-2"
    harness: "claude-code"
    at: 2026-12-19T23:49:13Z
  revisions:
    - model: "claude-fable-5-2"
      harness: "claude-code"
      at: 2026-12-20T00:13:15Z
      mode: "discuss"
      note: "Owner confirmed the provisional decisions; added the Japanese review gate before first use"
---

# Improve the public form: live conditions, pages and translated wording

This MasterPlan is a living document. The sections Progress, Surprises & Discoveries,
Decision Log, and Outcomes & Retrospective must be kept up to date as work proceeds.
If durable project context changes, update or create ADRs in docs/adr/ in the same change.


## Vision & Scope

Mondo (問答) asks typed questions of many respondents and keeps what they answer. An
instrument is its definition of the questions to ask. An owner can mark an instrument
public, and the process `mondo-public` then serves it to visitors who have no account, as
JSON and as an HTML page at `GET /f/{instrumentId}/form`. This initiative improves that
HTML page, called the served form here.

Today the served form is one page that shows every question, in fixed English. A question
that depends on an earlier answer is always shown, because the page cannot hide it; the
server drops its answer afterwards when the earlier answer skips it. A long instrument is
one long page. The buttons, notices and error sentences are English whatever language the
owner wrote the questions in.

When this initiative is complete:

- A question that an earlier answer skips disappears from the served form as soon as the
  visitor gives that answer, and comes back if they change it. A required question that
  appears is marked required. The browser decides this with the same rule the server
  applies, and the server stays the authority on what is stored.
- An owner groups an instrument's questions into sections, each with an optional heading.
  The served form shows one section at a time, with Next and Back buttons and a line that
  says which page the visitor is on. A section whose questions are all skipped is passed
  over. The visitor still sends the whole form once.
- An owner chooses the language of the form's fixed wording for an instrument. The page's
  buttons, notices, error sentences and its statements about attribution and retention are
  shown in that language, and the page declares it to browsers and screen readers. English
  and Japanese ship first.
- A visitor whose browser runs no script still gets a form that works: every question and
  every section on one page, as today, in the chosen language.

Everything the public boundary promises today still holds. The page loads nothing from
anywhere, sets no cookie and escapes every value. An unknown, a private and a closed
instrument get one identical answer, and a caller over a limit gets one identical refusal
whether or not the instrument exists. One accepted submission is one response.

The contract is [`docs/initial-spec.md`](../initial-spec.md), section 10. These three
improvements are listed there and in
[the landing-page MasterPlan](2-serve-landing-pages-public-instruments-behind-an-abuse-resistant-endpoint.md)
as later work, and in [`docs/roadmap.md`](../roadmap.md).

The following are excluded. Each is separate work or a deliberate limit.

- Translating what the owner wrote: prompts, option labels, section headings and consent
  text. The specification lists translation of instruments as later work. An owner writes
  an instrument in one language and chooses the matching language for the fixed wording.
- Choosing the language from the visitor's browser. A page with questions in one language
  and buttons in another helps nobody.
- Saving a visitor's answers between pages, or resuming later. A visitor cannot be
  recognized again, and the specification keeps partial saves to invited respondents.
- A submission per page. Paging happens in the browser, and the server still receives one
  post.
- Restyling the page, a visual builder and file uploads.
- Resizing an owner's frame as the page changes height, and entries in the browser's
  history for each page. The page talks to nothing outside itself.
- The JSON route's behavior. A page that renders the form with its own script already
  receives every rule, and will receive sections and the language as data.


## Decomposition Strategy

The initiative has three work streams, one per behavior a visitor or an owner can see. Each
is a child ExecPlan that can be accepted on its own.

The first makes conditions live in the browser. It introduces the served form's own script
and the proof that the script and the server agree. The second adds sections to the
definition and pages to the served form. The third replaces the fixed English wording with
a wording chosen per instrument.

The work was not split by layer. A plan for "the script", another for "the renderer" and a
third for "the settings" would each be unverifiable alone, because every behavior crosses
all three. It was also not merged into one plan. The three behaviors need different
decisions from the owner, touch different stored values, and the third has nothing to do
with scripts.

Live conditions come before pages. Paging has to know which questions are visible in order
to pass over an empty page and to check a page before leaving it, and both features live in
the one script the page may run. Building pages first would mean writing that script twice.

Translation is independent of the other two in behavior. It shares one module with them,
the fixed wording, so the order in which they land decides only who adapts to whom. The
rule in Integration Points makes either order safe.

These decision records constrain the initiative.

- [ADR-25](../adr/25-render-the-public-form-as-html-and-let-only-allowed-origins-frame-it.md)
  renders the form on the server from fixed English text with `blaze-html`, escapes every
  value, loads nothing, and allows the page's inline style and script by hash in its
  content security policy. It states that there is no locale and that translations would
  need one per instrument. Every child amends it or records its own decision beside it.
- [ADR-21](../adr/21-drop-answers-to-skipped-questions-in-one-step.md) checks a whole
  submission in one step and drops an answer to a question its path skips. That rule is why
  the form works without a script, and it does not change.
- [ADR-14](../adr/14-validate-answers-against-the-pinned-revision.md) and
  [ADR-10](../adr/10-freeze-reviewed-revisions-and-question-domains.md) fix how a revision's
  definition is validated and frozen. Sections become part of that definition.
- [ADR-19](../adr/19-store-public-access-on-the-instrument.md) stores public access as one
  versioned settings value on the instrument, in which a field absent from a stored
  document takes a fixed default and never the running process's configuration. The
  language becomes a field of it.
- [ADR-22](../adr/22-serve-visitors-from-a-separate-process-under-a-restricted-role.md) and
  [ADR-28](../adr/28-confine-the-public-role-per-row-and-accept-the-residual-boundary-risks.md)
  keep refusals uniform. A page that names no form must not depend on any instrument,
  which decides where the chosen language may and may not apply.
- [ADR-23](../adr/23-check-public-submissions-for-automation-without-a-third-party.md)
  gives the page its token, its decoy field and its proof of work. None of them changes.

No cross-repository decision record applies. Mori indexes no standard for server-rendered
pages or browser scripts in this family of services; the landing-page MasterPlan recorded
the same finding.


## Exec-Plan Registry

| # | Title | Path | Hard Deps | Soft Deps | Status |
|---|-------|------|-----------|-----------|--------|
| 1 | Show and hide conditional questions in the served form | docs/plans/16-show-and-hide-conditional-questions-in-the-served-form.md | None | None | Not Started |
| 2 | Group questions into sections and page through them in the served form | docs/plans/17-group-questions-into-sections-and-page-through-them-in-the-served-form.md | EP-1 | None | Not Started |
| 3 | Serve the form's fixed wording in the owner's chosen language | docs/plans/18-serve-the-form-s-fixed-wording-in-the-owner-s-chosen-language.md | None | EP-1, EP-2 | Not Started |

Status values: Not Started, In Progress, Complete, Cancelled.
Hard Deps and Soft Deps reference other rows by their # prefix (e.g., EP-1, EP-3).
A whole-child hard dependency requires that child to be Complete. If only a milestone's
accepted output is needed, name it explicitly (e.g., EP-1 M1) and explain it below.

The row number and the file number differ. EP-1 of this MasterPlan is the file
`docs/plans/16-…`, EP-2 is `docs/plans/17-…` and EP-3 is `docs/plans/18-…`.


## Dependency Graph

EP-2 needs all of EP-1. It extends the script EP-1 creates,
`mondo-server/public/assets/form.js`, and uses two things that script provides: the set of
questions currently visible, and the event that says the set changed. It also relies on the
content security policy listing more than one script hash, which EP-1 introduces.

EP-3 needs neither. It can be implemented first, last or between the other two. The soft
dependencies say only that it shares the wording module and the page renderer with them,
and that whichever lands later adapts, as Integration Points describes.

EP-1 and EP-3 can proceed in parallel if two contributors are available. They both edit
`mondo-server/public/Mondo/Public/Html.hs`, so the second to merge resolves a textual
conflict there. With one contributor, the registry order is the execution order.

No milestone interleaving is needed.


## Integration Points

**The served form's script.** EP-1 creates `mondo-server/public/assets/form.js`, embedded
in the page beside the proof-of-work script `mondo-server/public/assets/work.js`, and owns
its structure. It exposes pure functions on `globalThis.mondoForm` so that a test can load
the file without a browser, as `tests/api/work-check.ts` loads `work.js`. EP-2 adds paging
to the same file and consumes `mondoForm.path`, which answers which questions are asked,
and the `mondo:path` event, which the form element receives whenever that answer changes.
EP-2 must not copy the condition logic.

**The content security policy.** `contentSecurityPolicy` in
`mondo-server/public/Mondo/Public/Html.hs` allows scripts by the SHA-256 hash of their
text. EP-1 changes it to list the hash of each embedded script. No child adds a script
source other than a hash, an event handler attribute, or a request to any origin.

**The page renderer.** `QuestionView`, `renderQuestion`, `FormPage` and `formPage` in
`Html.hs`, and `servedForm` in `mondo-server/public/Mondo/Public/Handler.hs`, are edited by
all three children. EP-1 adds attributes to each question. EP-2 wraps questions in
sections and adds the paging controls. EP-3 passes the wording in. Each child keeps the
others' markup.

**The fixed wording.** `mondo-server/public/Mondo/Public/Wording.hs` holds every sentence
the page shows that no owner wrote. EP-3 turns it from top-level English constants into a
record with one value per language. One rule holds whichever child lands first: no sentence
a visitor reads is written in a script or in a renderer. A script receives its sentences
through `data-` attributes that the renderer fills from the wording. If EP-3 lands after
EP-2, it moves the sentences EP-2 added into the record. If it lands before, EP-2 adds its
sentences as fields of the record, and the compiler refuses a language that lacks one.

**Stored values and replay.** Two values that are stored in events change shape. EP-2 adds
an optional `section` to a question in `mondo-core/src/Mondo/Instrument/Definition.hs`.
EP-3 adds `locale` to `mondo-core/src/Mondo/Instrument/PublicAccess.hs`. Both types are
declared `mapped opaque` in `domain/mondo/shared.keiro`, which means the event stores them
as one JSON value through the Haskell codec. Each child follows the same rule: a stored
document without the new field decodes to the old meaning, a value with the old meaning
encodes without the new field, the type's fixtures gain a case with the field, and
`just keiro-check`, `just keiro-diff` and `just keiro-conformance` show that no stored
event changes. A language tag that an older binary does not know cannot be decoded by it,
so EP-3 records that adding a language is a forward-only release.

**The API documents.** `docs/openapi.json` and `docs/openapi-public.json` are generated by
`just openapi` and checked by `just openapi-check`. EP-2 adds `section` to a draft
question. EP-3 adds `locale` to the public access request and response and to the public
form document. Each child regenerates both files.

**Shared tests.** `mondo-server/test/FormTest.hs` (cabal suite `mondo-server-form`),
`mondo-server/test/PublicTest.hs` (`mondo-server-public`), the Hurl suite
`tests/api/form.hurl` and the browser check `tests/api/browser-check.ts` are extended by
every child. EP-1 adds a corpus of generated cases, `tests/api/condition-cases.json`, and
the script check that reads it. EP-2 regenerates the corpus when it adds sections to the
generated definitions.

**Uniform refusals.** A page that is built without finding a form, or that is the same
fixed page for every form, must be byte-identical whatever any instrument's settings are:
the pages for an unknown form, a rate limit, a full daily cap, a body that is too large or
unreadable, a refused origin and an unavailable store. EP-3 owns the rule that these pages
use the process's language and never an instrument's, and the test that proves it. EP-1
and EP-2 add nothing to these pages.

**The form without a script.** Every child keeps the served form usable with scripts off:
all questions and sections visible, the server's validation and its dropping of skipped
answers unchanged. Each child's acceptance includes a check of the page as a model browser
without scripts sees it.

These cross-plan decisions should become decision records, each written by the child that
makes it: that the browser mirrors the server's path and the server stays the authority,
with the corpus as the proof of agreement (EP-1); that sections belong to a revision's
definition and paging belongs to the browser (EP-2); and that the language is chosen per
instrument, with fixed pages in the process's language (EP-3). ADR-25 is amended by each
child where its statements stop being true.


## Progress

No child plan has started. All three are drafted and none is reviewed.

`mondo-public` has not passed its boundary review and is deployed nowhere; that gate
belongs to the landing-page MasterPlan and stays open. This initiative changes what the
page runs in a visitor's browser, so its script and its content security policy fall under
that review if it is still open when EP-1 completes, and need a review of their own
otherwise.

Three gates span the initiative.

- [ ] One instrument with a condition, three sections and Japanese wording is answered in a
      real browser through `tests/api/browser-check.ts` with `MONDO_BROWSER` set: the
      skipped question is hidden, a section with no visible question is passed over, the
      buttons are Japanese, the submission is accepted once, and no cookie is set. The
      same instrument is answered with scripts off and accepted.
- [ ] A reviewer who did not write the code reads the script and the content security
      policy of the served form and files a review under `docs/reviews/`. Findings are
      fixed or recorded as accepted in a decision record.
- [ ] Before any instrument is served in Japanese to visitors: a fluent reader of
      Japanese reads every sentence of the Japanese wording in the rendered pages, the
      corrections are applied, and this line records who reviewed and when. EP-3
      completes without this review and says in the README that the Japanese is
      unreviewed.


## Surprises & Discoveries

(None yet.)


## Decision Log

- Decision: The initiative covers live conditions, sections with paging, and the language
  of the fixed wording. It excludes the items listed in Vision & Scope.
  Rationale: These are the three improvements to the served form that the landing-page
  MasterPlan deferred and that need no decision outside this repository. The owner asked
  for them as one MasterPlan on 2026-12-19.
  Date: 2026-12-19

- Decision: Three child plans, with pages depending on live conditions and translation
  independent.
  Rationale: Given under Decomposition Strategy.
  Date: 2026-12-19

- Decision (confirmed by the owner on 2026-12-19): The browser shows and hides questions and pages; the server
  receives one post and stays the authority. Nothing is saved between pages.
  Rationale: One submission is one command that creates one response
  ([ADR-20](../adr/20-accept-a-visitor-response-as-one-command-without-an-invitation.md)),
  and a visitor cannot be recognized again. A step per page on the server would need state
  carried between requests for someone with no identity.
  Date: 2026-12-19

- Decision (confirmed by the owner on 2026-12-19): Sections are part of a revision's definition, as an optional
  mark on the question that starts one.
  Rationale: A section groups questions, and questions belong to a revision. A setting
  outside the revision that named question identifiers would dangle when the next revision
  is published. The alternative, a fixed number of questions per page in the public access
  settings, needs no change to the definition and cuts pages at arbitrary places.
  Date: 2026-12-19

- Decision (confirmed by the owner on 2026-12-19): The language is one field of the instrument's public access
  settings, chosen by the owner, and English and Japanese ship first.
  Rationale: The fixed wording should match the language the owner wrote in. Public access
  already holds how a form is presented to visitors and can change while the instrument is
  open. Japanese proves the mechanism on a second script and a language without plurals.
  Date: 2026-12-19

- Decision (confirmed by the owner on 2026-12-19): Fixed pages that name no form use one language
  for the whole process.
  Rationale: Given under Integration Points, Uniform refusals.
  Date: 2026-12-19

- Decision (owner, 2026-12-19): EP-3 does not wait for a fluent reader of Japanese. The
  sentences are written as carefully as they can be without one, and the review is a
  gate before any instrument is served in Japanese.
  Rationale: The owner chose not to block the mechanism on finding a reviewer. No visitor
  sees any page before the boundary review of `mondo-public` passes, so the review has
  time to happen before it matters.
  Date: 2026-12-19

Revision 2026-12-19. The owner confirmed every provisional decision in this plan and its
children. The fluent review of the Japanese wording moved from EP-3's completion to a
third gate in Progress.


## Outcomes & Retrospective

(To be filled during and after implementation.)
