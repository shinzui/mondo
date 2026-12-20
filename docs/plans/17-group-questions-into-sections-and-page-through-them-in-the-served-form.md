---
id: 17
slug: group-questions-into-sections-and-page-through-them-in-the-served-form
title: "Group questions into sections and page through them in the served form"
kind: exec-plan
created_at: 2026-12-19T23:49:17Z
intention: "intention_01ma8bb4kkekza3vsc045ddket"
master_plan: "docs/masterplans/3-improve-the-public-form-live-conditions-pages-and-translated-wording.md"
provenance:
  created_by:
    model: "claude-fable-5-2"
    harness: "claude-code"
    at: 2026-12-19T23:49:17Z
  revisions:
    - model: "claude-fable-5-2"
      harness: "claude-code"
      at: 2026-12-20T00:13:15Z
      mode: "discuss"
      note: "Owner confirmed sections in the definition and browser paging"
---

# Group questions into sections and page through them in the served form

This ExecPlan is a living document. The sections Progress, Surprises & Discoveries,
Decision Log, and Outcomes & Retrospective must be kept up to date as work proceeds.
If durable project context changes, update or create ADRs in docs/adr/ in the same change.
Record friction met while implementing in the friction-log bundle as it occurs (see FRICTION.md).


## Purpose / Big Picture

Mondo serves a public instrument to visitors as an HTML page, the served form, at
`GET /f/{instrumentId}/form` on the process `mondo-public`. Today that page is one column
of every question. A fifteen-question instrument is a long scroll with one Send button at
the bottom, and nothing tells the visitor how the questions are grouped or how far along
they are.

After this change an owner groups an instrument's questions into sections, each with an
optional heading. The served form shows one section at a time, as a page, with Next and
Back buttons and a line such as "Page 2 of 3". A section whose questions are all skipped
by earlier answers is passed over. Next does not leave a page while a required question on
it has no answer. The Send button appears on the last page, and the visitor still sends
the whole form once. With scripts off, the form is one page with every section under its
heading, and it still works.

To see it working, save a draft whose fourth question carries
`"section": {"title": "About your team"}`, publish it, mark the instrument public and open
its served form. The page shows the first three questions and a Next button. Next shows
"About your team" with the remaining questions, "Page 2 of 2", a Back button and Send.


## Progress

- [ ] Milestone 1: a revision's definition holds sections. A draft with sections is saved,
      published and read back with them; a blank or overlong heading is refused with the
      question named; a revision published before this change reads back byte for byte;
      and `just keiro-diff` reports no stored event affected.
- [ ] Milestone 2: the served form renders sections. Without a script the page shows every
      section under its heading and is accepted as before, and an instrument with no
      section renders as it did.
- [ ] Milestone 3: the served form pages through sections. The script's page rule agrees
      with the generated cases, a real browser pages forward and back, passes over an
      empty section and sends once, and the README, the specification and a decision
      record state what was built. `just check` passes.


## Surprises & Discoveries

(None yet.)


## Decision Log

- Decision (shared with the MasterPlan, confirmed by the owner on 2026-12-19): A section is part of a revision's
  definition, written as an optional `section` on the question that starts it.
  Rationale: A section groups questions, and questions belong to a revision, so the
  grouping is frozen with them and cannot dangle. Marking the first question of a section
  keeps the question list as the only statement of order. The alternative, a number of
  questions per page in the public access settings, was set aside: it changes no stored
  definition, and it cuts pages at arbitrary places without headings.
  Date: 2026-12-19

- Decision: A section changes no path, no validation and no result. It is order and a
  heading.
  Rationale: Conditions already decide what is asked. A second mechanism that could skip
  a group would give two answers to one question.
  Date: 2026-12-19

- Decision: Paging happens in the browser, and the server receives one post.
  Rationale: One accepted submission is one command that creates one response
  ([ADR-20](../adr/20-accept-a-visitor-response-as-one-command-without-an-invitation.md)).
  A visitor has no identity under which a half-finished form could be kept.
  Date: 2026-12-19

- Decision: Next checks only that each visible required question on the page has an
  answer. Every other check stays with the server.
  Rationale: Without it a visitor learns of a missed question only after the last page.
  Checking bounds and formats in the script would be a second copy of the server's
  validation with no corpus to keep it honest.
  Date: 2026-12-19

- Decision: The consent text, the attribution and the retention statement are shown on
  the first page only.
  Rationale: The specification asks that a respondent read them before the first
  question. Repeating them above every page pushes the questions down.
  Date: 2026-12-19

Revision 2026-12-19. The owner confirmed sections in the definition, paging in the
browser with one post, and a Next button that checks only for required answers. The
Japanese sentences this plan may add no longer wait on a fluent review before the plan
completes; the review happens before first use.


## Outcomes & Retrospective

(To be filled during and after implementation.)


## Context and Orientation

Mondo is a Haskell service built with cabal inside `nix develop` from the repository root.
This plan is the second child of
[the public form MasterPlan](../masterplans/3-improve-the-public-form-live-conditions-pages-and-translated-wording.md).

**The prerequisite.** The whole of
`docs/plans/16-show-and-hide-conditional-questions-in-the-served-form.md` must be complete.
This plan uses what it leaves behind:

- `mondo-server/public/assets/form.js`, the served form's script, with pure functions on
  `globalThis.mondoForm`, among them `path`, which says which questions are asked.
- The event `mondo:path`, dispatched on the form element at load and whenever the set of
  asked questions changes, with the asked identifiers in `detail.asked`.
- The markup contract: each question is an element of class `question` with a
  `data-question` attribute, and a question that is not asked has the `hidden` attribute.
- A content security policy that lists the hash of each embedded script, computed from
  the embedded text.
- The corpus `tests/api/condition-cases.json`, written by the cabal suite
  `mondo-server-form` when `MONDO_WRITE_CASES` is set (`just condition-cases`), and
  checked by `tests/api/conditions-check.ts` (`just conditions-check`).

If any of these is missing, stop and finish that plan first.

**The definition.** `mondo-core/src/Mondo/Instrument/Definition.hs` defines `Definition`,
a list of questions and a consent text, and `Question`, with an identifier, a prompt, an
answer domain, a `required` flag and an optional `rule`. The JSON instances are in the
same file; a question's rule is written only when present. `validateDefinition` returns
either a `ValidDefinition` or every `DefinitionProblem`, each naming a question and a code
such as `prompt_required`.

**How the definition is stored.** `domain/mondo/shared.keiro` declares `Definition` as
`mapped opaque`. The Keiro DSL is the language in which this service's aggregates,
commands and events are specified, and from which their Haskell code is generated; a
mapped opaque type is one the DSL stores in an event as a single JSON value through the
Haskell codec, without knowing its fields. A field added to `Question` therefore changes
no generated code, but it must not change what an existing stored document means or how it
is written. `mondo-core/src/Mondo/Instrument/DefinitionFixtures.hs` holds the fixture
values the DSL's checks use, and `mondo-core/test/golden/definition/representative.json`
is a golden file of a representative definition. `just keiro-check`, `just keiro-diff` and
`just keiro-conformance` run those checks; `keiro-diff` writes
`.artifacts/replay-impact.json`, which lists any stored event whose replay a change
affects.

**Authoring.** An owner saves a draft with `PUT /instruments/{instrumentId}/draft`. The
request type is `DraftRequest` in `mondo-api/src/Mondo/Instrument/AuthoringApi.hs`, whose
`DraftQuestion` has `id`, `prompt`, `domain`, `required` and `rule`. `parseQuestion` in
`mondo-server/src/Mondo/Instrument/AuthoringHandler.hs` turns one into a `Question`, and
`draftFingerprint` in the same file lists the canonical text of a request, which decides
whether a retry under the same `Idempotency-Key` is the same request. A field that
`draftFingerprint` leaves out would let two different drafts pass as one.
`docs/openapi.json` is generated from these types by `just openapi` and checked by
`just openapi-check`.

**The page.** `mondo-server/public/Mondo/Public/Html.hs` renders the served form.
`FormPage` holds a flat list of `QuestionView`, and `formPage` writes the consent block,
then the form with one `div` per question, the hidden fields, the decoy field and the
submit button. `pageStyle` is the page's only style sheet; the content security policy
allows it by its hash, which is computed from the text. `servedForm` in
`mondo-server/public/Mondo/Public/Handler.hs` builds the `FormPage` from the current
revision. `mondo-server/public/Mondo/Public/Wording.hs` holds every sentence the page
shows that no owner wrote.

**The other readers of a definition** need no change. The JSON form read and the invited
respondent's routes write questions with the `ToJSON` instance, so they gain the new
field as data. The path, validation, results and progress never read it.

These decision records apply.

- [ADR-10](../adr/10-freeze-reviewed-revisions-and-question-domains.md) freezes a reviewed
  draft into an immutable revision. Sections are frozen with it.
- [ADR-25](../adr/25-render-the-public-form-as-html-and-let-only-allowed-origins-frame-it.md)
  renders the page on the server, loads nothing and allows inline style and script by
  hash. Paging adds markup, style and script under that rule.
- [ADR-21](../adr/21-drop-answers-to-skipped-questions-in-one-step.md) validates a whole
  submission in one step. It is unchanged; the server never learns which page a visitor
  was on.
- [ADR-23](../adr/23-check-public-submissions-for-automation-without-a-third-party.md)
  gives the page its token, decoy field and proof of work. The decoy stays in the form on
  every page, and the proof of work still holds the submit button until it is solved.

No cross-repository decision record applies.

A term used below: a page is a section as the script shows it, one at a time. A page is
reachable when at least one of its questions is asked.


## Plan of Work

### Milestone 1: sections in the definition

In `Definition.hs`, add a `Section` type with an optional title, and an optional `section`
field to `Question`. A question with the field starts a new section; a question without
it continues the current one; questions before the first mark form an untitled first
section. In JSON the field is an object, `{"title": "About your team"}` or `{}`, written
only when present, so that a definition without sections encodes exactly as before.
`validateDefinition` reports `section_title_required` for a title that is blank after
trimming and `section_title_too_long` for one over 200 characters, each naming the
question. Add a function that splits a definition's questions into its sections, for the
renderer and the tests.

Add a definition with sections to `DefinitionFixtures.hs`. Leave the existing fixtures and
the golden file untouched: they are the evidence that old documents keep their bytes. Add
cases to the cabal suite `mondo-core-definition` (`mondo-core/test-definition/Main.hs`)
for the two problems, for a round trip through JSON with and without sections, and for a
stored document that lacks the field.

In `AuthoringApi.hs`, add `section` to `DraftQuestion` as an optional JSON object, as
`rule` is. In `AuthoringHandler.hs`, read it in `parseQuestion` and add it to
`draftFingerprint`. Regenerate `docs/openapi.json`.

Run the DSL checks. `just keiro-diff` must report no affected event. If it reports one,
stop: the encoding of an existing value changed, and the cause must be found before going
on.

At the end, the Hurl suite `tests/api/authoring.hurl` gains a draft with a titled section,
an untitled one and a blank title; the first two are saved, published and read back, and
the third is refused with `section_title_required` and the question's identifier.

### Milestone 2: the page renders sections

In `Html.hs`, `FormPage` holds a list of section views in place of the flat question list,
each with its optional title and its questions. `formPage` wraps each section in a
`section` element of class `page`, with an `h2` for the title when there is one. A
definition without marks is one untitled section, and its markup inside the form differs
from today's only by that one wrapper. Above the submit button, `formPage` writes the
paging controls, all with the `hidden` attribute so that a page without the script never
shows them: a progress line, a Back button and a Next button, the buttons of type
`button`. The form element carries the sentences the script needs as `data-` attributes:
the progress template, with the placeholders `{page}` and `{pages}`, and the sentence for
a required question with no answer. Each required question's `div` gains `data-required`.

Add the sentences to `Wording.hs`: the two button labels and the progress template. If
`docs/plans/18-serve-the-form-s-fixed-wording-in-the-owner-s-chosen-language.md` is
already complete, `Wording` is a record with one value per language; add the fields to the
record and fill them for every language. Write the Japanese with the care that plan
describes under its Milestone 3; the sentences then fall under the review that the
MasterPlan requires before any instrument is served in Japanese. If it is not, add
English constants as the module has today. Either way no sentence is written in the script.

Add the few style rules the headings, the progress line and the buttons need to
`pageStyle`.

`servedForm` in `Handler.hs` groups the question views with the function from
Milestone 1.

At the end, `mondo-server-form` checks that a definition with three sections renders
three `section` elements in order with their headings and questions, that the round trip
through the model browser still holds for questions inside sections, and that a heading
with markup characters is escaped. `mondo-server-public` passes; its form checks post
forms with and without sections as a browser without the script would.

### Milestone 3: paging

Extend `form.js`. Add a pure function `pages` that takes the sections as lists of question
identifiers and the asked identifiers and answers the indexes of the reachable pages.
Extend the corpus: the generator in `mondo-server/test/FormTest.hs` adds sections to the
definitions it generates and records, for each case, the sections and the reachable
indexes, computed in Haskell from the path. Regenerate with `just condition-cases` and
extend `tests/api/conditions-check.ts` to compare `mondoForm.pages`.

The document half of the script does the following when the form has more than one
`section` of class `page`. It shows the first reachable page and hides the others with the
`hidden` attribute. It reveals the progress line and fills it from the template. It
reveals Back except on the first reachable page and Next except on the last, and it hides
the submit button except on the last. It hides the consent block, the element of class
`consent`, except on the first page. On every `mondo:path` event it recomputes the
reachable pages and the progress line.

Next first checks the current page: for each question on it that is visible and carries
`data-required` and has no value, it puts the required sentence beside the question in an
element of class `problem`, set with `textContent`, marks the control invalid for
assistive technology as the server's markup does, and moves focus to the first such
question. With none, it shows the next reachable page and moves focus to its heading or
its first control. Back shows the previous reachable page and checks nothing.

A browser submits a form when Enter is pressed in a text field. The script listens for
the form's `submit` event and, on any page but the last reachable one, prevents it and
acts as Next. On the last page it lets the submission go.

When the server sends the form back, the page that loads may hold problems the server
found. At load, if any element of class `problem` exists, the script opens the first page
that holds one; otherwise the first reachable page.

A form with one section gets none of this, and the controls stay hidden.

Add a scenario to `tests/api/browser-check.ts`: an instrument with three sections, where
the second holds only a question that a first-page answer skips. The check answers the
first page so that the second is skipped, presses Next and lands on the third with "Page
2 of 2"; goes Back, changes the answer, presses Next and lands on the second with "Page 2
of 3"; presses Next with a required question empty and stays, with the sentence shown;
presses Enter in a text field on a middle page and is not submitted; and sends from the
last page. The owner's API then shows one submitted response.

Update the documents. In `README.md`, describe `section` where drafts are described and
paging under "Public forms", with the statement that a page without scripts shows every
section. In `docs/initial-spec.md`, section 3 defines a question; add that a revision may
group consecutive questions into sections with an optional heading, and that a section
changes no path and no result. Section 10 gains one sentence on paging. Remove the item
from `docs/roadmap.md`.

Record the decision. Following `agents/skills/exec-plan/ADR.md`, allocate the next handle
with `okf id next docs/adr --profile docs/adr/profile.dhall ADR` and write a record titled
"Group a revision's questions into sections and page through them in the browser". Amend
ADR-25 where it says the page has no styling hook or structure beyond one control per
question.

At the end, `just check` passes.


## Concrete Steps

Work from the repository root inside the development shell.

```bash
nix develop
```

After changing the definition in Milestone 1, run the core suite and the DSL checks.

```bash
cabal test mondo-core-definition --test-show-details=direct
just keiro-check
just keiro-diff
just keiro-conformance
```

`just keiro-diff` writes `.artifacts/replay-impact.json`. It must list no affected event:

```bash
jq '.' .artifacts/replay-impact.json
```

Regenerate and check the API document after changing the draft type.

```bash
just openapi
just openapi-check
```

In Milestones 2 and 3, run the page's suites and the script check.

```bash
cabal test mondo-server-form mondo-server-public --test-show-details=direct
just condition-cases
just conditions-check
```

Run the conformance suites, with a browser for the paging scenario, and then the gate.

```bash
MONDO_BROWSER="/Applications/Google Chrome.app/Contents/MacOS/Google Chrome" ./scripts/http-conformance
just check
```

A draft with sections looks like this. Send it with the owner's token and an
`Idempotency-Key` header.

```json
{
  "consentText": "We use your answers to plan the next release.",
  "questions": [
    { "prompt": "Do you use the product weekly?", "domain": { "kind": "yesNo" }, "required": true },
    {
      "prompt": "How large is your team?",
      "domain": { "kind": "number", "low": 1, "high": 10000 },
      "required": true,
      "section": { "title": "About your team" }
    },
    { "prompt": "Anything else?", "domain": { "kind": "text", "maxLength": 2000 }, "required": false, "section": {} }
  ]
}
```


## Validation and Acceptance

The plan is accepted when each of these holds.

Sections are authored and frozen. A draft with a titled and an untitled section is saved,
published as a revision and read back with both. A blank title is refused with
`section_title_required` and the question's identifier, and a title of 201 characters with
`section_title_too_long`. A retry of a draft under the same key with a different section
title is a key conflict, not a replay.

Nothing stored before changes. A revision published before this plan reads back byte for
byte, the existing golden file and fixtures are unchanged, and `just keiro-diff` lists no
affected event.

The page pages. In a real browser the scenario of Milestone 3 passes in full: forward and
back, an empty section passed over in both directions, the progress line recomputed, a
required question holding Next, Enter not submitting early, and one response stored.

The page without the script is whole. Every section, heading and question is in the
markup and visible, the paging controls are hidden, and a post of that page is accepted
with the same validation as before.

An instrument without sections is as it was, apart from one wrapping element: no paging
control appears with or without the script.

The script's page rule agrees with the server's path. `just conditions-check` reports
every case equal for both the asked flags and the reachable pages.

`just check` passes from a clean tree.


## Idempotence and Recovery

Every step can be repeated. The definition change is additive: a document without
`section` means what it meant, so a database written by the earlier binary needs no
migration and no backfill.

The change is not freely reversible once used. After an owner publishes a revision with
sections, a binary from before this plan can still decode it, because an unknown field of
a question is ignored by the earlier decoder; verify this in Milestone 1 with a test that
decodes a sectioned document while ignoring the field, and record the result in Surprises
& Discoveries if it does not hold. If it does not hold, say so in the README's upgrade
notes: the release is then forward-only.

`just condition-cases` rewrites the corpus deterministically. If `just keiro-diff` reports
an affected event, do not regenerate golden payloads to make it pass; revert the encoding
change that caused it.


## Interfaces and Dependencies

No package is added.

In `mondo-core/src/Mondo/Instrument/Definition.hs`, at the end of Milestone 1:

```haskell
newtype Section = Section {title :: Maybe Text}

data Question = Question
  { questionId :: !QuestionId,
    prompt :: !Text,
    domain :: !AnswerDomain,
    required :: !Bool,
    rule :: !(Maybe BranchRule),
    -- | Present on the question that starts a section.
    section :: !(Maybe Section)
  }

maximumSectionTitleLength :: Int

-- | The questions in order, grouped by the marks. Never empty for a valid definition.
definitionSections :: Definition -> [(Maybe Text, [Question])]
```

In `mondo-api/src/Mondo/Instrument/AuthoringApi.hs`, `DraftQuestion` gains
`section :: !(Maybe JsonObject)`.

In `mondo-server/public/Mondo/Public/Html.hs`, at the end of Milestone 2:

```haskell
data SectionView = SectionView
  { title :: !(Maybe Text),
    questions :: ![QuestionView]
  }

data FormPage = FormPage
  { action :: !Text,
    consentText :: !Text,
    retentionDays :: !Natural,
    sections :: ![SectionView],
    token :: !Text,
    revision :: !Natural,
    notice :: !(Maybe Text),
    workBits :: !(Maybe Int)
  }
```

In `mondo-server/public/assets/form.js`, at the end of Milestone 3:

```javascript
// The indexes of the sections that hold at least one asked question.
// sections: [["question_…", ...], ...], asked: ["question_…", ...]
mondoForm.pages(sections, asked)
```

The markup contract this plan adds: each section is a `section` element of class `page`
inside the form; the progress line has class `progress`, the buttons classes `back` and
`next`; the form carries `data-progress` and `data-required-problem`; a required
question's element carries `data-required`.
