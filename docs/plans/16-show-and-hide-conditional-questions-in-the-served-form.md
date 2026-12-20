---
id: 16
slug: show-and-hide-conditional-questions-in-the-served-form
title: "Show and hide conditional questions in the served form"
kind: exec-plan
created_at: 2026-12-19T23:49:17Z
intention: "intention_01ma8bb4kkekza3vsc045ddket"
master_plan: "docs/masterplans/3-improve-the-public-form-live-conditions-pages-and-translated-wording.md"
provenance:
  created_by:
    model: "claude-fable-5-2"
    harness: "claude-code"
    at: 2026-12-19T23:49:17Z
  reviews:
    - model: "gpt-6.3-astra"
      harness: "codex-cli"
      at: 2026-12-20T00:17:07Z
      verdict: "changes-requested"
      note: "Match the form decoder's numeric limits and exponent syntax, test restored dependent answers, and update existing single-script assertions."
  revisions:
    - model: "gpt-6.3-astra"
      harness: "codex-cli"
      at: 2026-12-20T00:22:59Z
      mode: "update"
      note: "Match decoder limits and exponent syntax, test chained restoration and both scripts, and preserve the proof-of-work exception."
    - model: "gpt-6.2-sol"
      harness: "codex-cli"
      at: 2026-12-20T03:21:26Z
      mode: "implement"
      note: "Implement live form conditions and verify parity and browser submission"
---

# Show and hide conditional questions in the served form

This ExecPlan is a living document. The sections Progress, Surprises & Discoveries,
Decision Log, and Outcomes & Retrospective must be kept up to date as work proceeds.
If durable project context changes, update or create ADRs in docs/adr/ in the same change.
Record friction met while implementing in the friction-log bundle as it occurs (see FRICTION.md).


## Purpose / Big Picture

Mondo serves a public instrument to visitors as an HTML page, the served form, at
`GET /f/{instrumentId}/form` on the process `mondo-public`. An instrument's question can
carry a condition: it is asked only when earlier answers make the condition true. A
satisfaction survey asks "What went wrong?" only of someone who scored 6 or lower.

Today the served form shows every question, conditional or not, because the page cannot
react to an answer. A visitor who scored 9 still sees "What went wrong?", may answer it,
and the server quietly drops that answer. A conditional question is never marked required
on the page, although the server requires it when it applies.

After this change the served form hides a question as soon as an earlier answer skips it
and shows it again if the answer changes. A required question that is shown is marked
required. The page decides with a small script of its own, which applies the same rule as
the server, and the two are proved to agree on a shared set of generated cases. With
scripts off all questions remain visible. Visitors can send the form unless the owner
requires proof of work, in which case Send stays disabled and the page explains why.

To see it working, open the served form of an instrument whose second question depends on
the first. Choose the answer that skips the second question and it disappears; choose the
other and it returns with "(required)" beside its prompt. Send the form with the question
hidden, and the owner's read of the response shows that question as skipped.


## Progress

- [x] Milestone 1 (2026-12-20). The script and the server agree on all 450
      cases, including scale and decimal limits. Changing one fixture flag in an
      isolated copy produces a failure naming case 1.
- [x] Milestone 2 (2026-12-20). The rendered page has two exact script hashes.
      The model confirms that hiding a question disables its controls and
      switching back restores both dependent answers in one update. The public
      suite verified markup, escaping, the script-free proof-of-work notice and
      the dropped answer on a script-free post.
- [x] Milestone 3 (2026-12-20). `just check` passed with Chrome enabled. The
      report at `.artifacts/http-conformance/run.52HRFH/browser-check.json`
      records the chained restoration, one stored response with both follow-ups
      skipped, no external requests, and no cookies.


## Surprises & Discoveries

The decimal decoder reads the exponent as a signed machine integer. The
browser fixture includes the boundary and the wraparound on 64-bit builds.
The comparator uses the decoded exponent and significant digits directly.


## Decision Log

- Decision: The browser mirrors the server's rule and the server stays the authority.
  Rationale: The server already drops an answer to a skipped question and reports every
  other problem
  ([ADR-21](../adr/21-drop-answers-to-skipped-questions-in-one-step.md)). Keeping that
  rule unchanged protects stored answers. A browser that hides an asked question
  could still prevent a visitor from completing the form, so test the rendered page too.
  Date: 2026-12-19

- Decision: Agreement is proved by a corpus of cases generated from the Haskell rule and
  replayed through the script, not by rewriting the rule once in a language both sides
  run.
  Rationale: The server's rule is Haskell and the browser runs JavaScript. A corpus makes
  the Haskell code the single source of truth and turns any drift into a failing check.
  Date: 2026-12-19

- Decision: Numbers reach the script as decimal text and are compared exactly.
  Rationale: The server compares arbitrary-precision decimals. A JavaScript number is a
  binary double, and `0.1 + 0.2` style differences would make the two rules disagree at
  the edge of a bound.
  Date: 2026-12-19

- Decision: A hidden question's controls are disabled, so the browser does not send them.
  Rationale: A value typed before the question was hidden should not travel. The server
  would drop it anyway, and the visitor gets it back if the question returns.
  Date: 2026-12-19

Revision 2026-12-19. The review found that the decoder limits numeric inputs and that
existing checks assume one script. Cover both, exercise restored answers through chained
conditions and preserve the proof-of-work exception when scripts are off.


## Outcomes & Retrospective

The served form now follows the server's path as input changes, and the
conditional controls keep their values when skipped. The same form can be
submitted without scripts when proof of work is off. The parity fixtures,
browser run and exact CSP checks establish the contract inherited by the
paging plan. [ADR-29](../adr/29-mirror-the-response-path-in-the-served-form-s-script.md)
records that contract. No friction entries were logged.


## Context and Orientation

Mondo is a Haskell service built with cabal inside `nix develop` from the repository root.
The public process `mondo-public` is built from the internal library
`mondo-server:public-endpoint`, whose sources are under `mondo-server/public/`. This plan is
the first child of
[the public form MasterPlan](../masterplans/3-improve-the-public-form-live-conditions-pages-and-translated-wording.md).
It has no prerequisite. The second child,
`docs/plans/17-group-questions-into-sections-and-page-through-them-in-the-served-form.md`,
builds on the script this plan creates.

**The definition and its conditions.** `mondo-core/src/Mondo/Instrument/Definition.hs`
defines a `Question` with an identifier, a prompt, an answer domain, a `required` flag and
an optional `rule`. A rule is `Conditional condition`. A `Condition` is `All`, `Any` or
`Not` over other conditions, or a test of one earlier question: `Equals` a value,
`Includes` an option key of a multiple-choice answer, `AtLeast` or `AtMost` a bound, or
`Answered`. `validateDefinition` accepts a condition only over an earlier question whose
domain is closed: yes or no, single choice, multiple choice, scale, number or date. Free
text and formatted text are never tested. `evaluateCondition` decides a condition over the
answers known so far, and the `ToJSON Condition` instance in the same file shows the JSON
form, with `kind` one of `all`, `any`, `not`, `equals`, `includes`, `atLeast`, `atMost`
and `answered`.

**The path.** `computePath` in `mondo-core/src/Mondo/Response/Path.hs` walks the questions
in order. A question without a rule is asked. A question with a rule is asked when its
condition holds over the answers to earlier asked questions. An answer to a question that
is not asked is ignored when later conditions are decided. The result is a `Path`, a list
of steps that say for each question whether it was asked.

**How a form post becomes answers.** `mondo-server/public/Mondo/Public/FormBody.hs` reads a
form-encoded body. `decodeFormBody` converts the values sent for each question by its
domain: `yes` and `no` for a yes or no question, an option key, a set of option keys, a
whole number for a scale, a decimal with an optional exponent for a number, an ISO date.
An empty value after trimming and an unreadable value both contribute no answer to
the path. The post handler in `mondo-server/public/Mondo/Public/Handler.hs`, in its local function
`validated`, then calls `computePath` over the values that converted, and
`normalizeSubmission` drops answers to skipped questions.

**The page.** `mondo-server/public/Mondo/Public/Html.hs` renders the served form with
`blaze-html`. `renderQuestion` writes one `div` of class `question` per question, holding
radio buttons, checkboxes or one input whose field name is the question identifier.
`formPage` writes the consent block, the form, its hidden fields and one inline script,
`workScript`, embedded at compile time from `mondo-server/public/assets/work.js`. That
script solves a proof of work when the owner asks for one. `contentSecurityPolicy` builds
the page's content security policy, the response header that tells a browser what the page
may load and run: nothing by default, and the inline style and script only because the
policy names the SHA-256 hash of their exact text. `servedForm` in `Handler.hs` builds the
page's data and sets `markRequired` to false for every conditional question.

**The tests.** `mondo-server/test/FormTest.hs` (cabal suite `mondo-server-form`) generates
questions and answers with QuickCheck and checks that the rendered controls and the
decoder agree, using a small model of how a browser submits a form.
`mondo-server/test/PublicTest.hs` (`mondo-server-public`) checks the pages and their
headers in `verifyFormPage`. `tests/api/work-check.ts` loads `work.js` with
`new Function` under `bun`, a JavaScript runtime in the development shell, and calls the
functions the script leaves on `globalThis`. `tests/api/browser-check.ts` drives a real
Chrome through the forms when `MONDO_BROWSER` names its binary; `tests/api/run-instruments`
runs both during `scripts/http-conformance`.

These decision records apply.

- [ADR-25](../adr/25-render-the-public-form-as-html-and-let-only-allowed-origins-frame-it.md)
  decides that the page is rendered on the server, escapes every value, loads nothing, and
  allows its inline style and script by hash. This plan adds a second inline script under
  the same rule and amends the record.
- [ADR-21](../adr/21-drop-answers-to-skipped-questions-in-one-step.md) decides that a
  whole-form submission drops answers to skipped questions. It is unchanged and is what
  makes the page safe without a script.
- [ADR-23](../adr/23-check-public-submissions-for-automation-without-a-third-party.md)
  gives the page its token, its decoy field named `website` and its proof of work. The new
  script must leave all three alone.

No cross-repository decision record applies.


## Plan of Work

### Milestone 1: one rule on both sides

Create `mondo-server/public/assets/form.js` and list it under `extra-source-files` in
`mondo-server/mondo-server.cabal` beside `work.js`. In this milestone the file holds only
pure functions, left on `globalThis.mondoForm`, and nothing that touches a page.

`read` turns the values a browser would send for one question into an answer or into
nothing, exactly as `convert` in `FormBody.hs` does for the six closed domains. `holds`
decides a condition over known answers, exactly as `evaluateCondition` does. `path` takes
the questions in order, each with its identifier, its domain kind and its condition if it
has one, and the fields of a form as name and value pairs, and answers for each question
whether it is asked, exactly as `decodeFormBody` followed by `computePath` does.

Keep numeric bounds and inputs exact. In `FormBody.hs`, `integer` allows an optional
minus and one to eighteen digits. `decimal` accepts at most 64 characters after trimming,
including any sign, decimal point and optional exponent. Match the parser in that file.
An unreadable value contributes no answer to the path. A readable value outside the
domain still contributes to the path until server validation reports the problem.

Use decimal text for all numeric condition values, including scale points and equality
tests. Give them a distinct JSON tag so an option key that looks numeric stays a string.
Use the same `conditionData` function for the corpus and the page. Compare signs,
significant digits and decimal exponents exactly, without converting through a JavaScript
floating-point number or expanding a large exponent into a string of zeroes.

Extend `mondo-server/test/FormTest.hs` to produce the corpus. From a fixed seed it
generates a few hundred definitions of two to six questions over the six closed domains,
with conditions of every kind nested up to three deep, and for each a set of form fields:
valid answers, missing answers, unreadable values, answers to questions that end up
skipped, and decimals chosen to sit on and beside a bound, such as `0.1`, `0.10` and
`0.1000000000000000001`. Include deterministic cases at 18 and 19 scale digits and 64
and 65 decimal characters, signed values, equivalent exponent forms such as `1e-1` and
`0.1`, malformed exponents and a readable out-of-range value. Exercise `Answered` as
well as comparisons so a dropped value is observable. Record each case's questions as
the page describes them, its fields and the asked flags from `decodeFormBody` and
`computePath`. Compare these cases with `tests/api/condition-cases.json` and fail on
any difference. When `MONDO_WRITE_CASES` is set, write the file instead. Add a `just`
recipe `condition-cases` that sets the variable and runs the suite.

Add `tests/api/conditions-check.ts`. It loads `form.js` the way `work-check.ts` loads
`work.js`, calls `mondoForm.path` for every case and compares the asked flags. Add a
`just` recipe `conditions-check` that runs it with `bun`, and add that recipe to `check`.

At the end, `just conditions-check` reports that every case agrees. To see that the check
can fail, change one `asked` flag in the JSON file by hand and run it again; it names the
case. Restore the file.

### Milestone 2: the page reads and reacts

In `Html.hs`, `renderQuestion` adds three attributes to the question's `div`:
`data-question` with the identifier, `data-kind` with the domain kind for a closed domain,
and `data-when` with the condition, rendered by the function from Milestone 1. Blaze
escapes attribute values, and an option key in a condition is owner-written text, so the
escaping check in `FormTest.hs` gains a case with quotes and angle brackets in a key.
`QuestionView` gains a flag for a required question that has a condition. Such a question
renders its "(required)" marker with the `hidden` attribute, so that a page without the
script shows no marker, as today.

`formPage` embeds `form.js` in a second inline `script` element. `contentSecurityPolicy`
lists both hashes after `script-src`. Nothing else in the policy changes.

The second half of `form.js` runs only in a document. It finds the form and its questions,
and on every `input` and `change` event it collects the current values of the question
controls, calls `path`, and applies the result. A question that is not asked gets the
`hidden` attribute and its controls are disabled; the script marks the controls it
disabled so that it re-enables only those. A question that is asked loses both, and its
hidden required marker is revealed. Read checked choices and text values from the
question controls even when disabled by this script. Walk them in definition order.
Only asked answers influence later questions. This lets one change restore a saved
choice and its dependents immediately. Collecting only enabled controls would lose
that choice for one pass. Run once at load to honor values returned by the server.
At load and whenever the asked set changes, the script dispatches the event
`mondo:path` on the form element, with the asked identifiers in its detail. The next child
plan listens for it. The script never reads or changes the fields named `mondo_token`,
`mondo_revision`, `mondo_work`, `mondo_key` or `website`.

`servedForm` in `Handler.hs` fills the new flag. The handlers do not otherwise change, and
the server's validation does not change at all.

In `FormTest.hs`, check the conditional attributes and hidden marker. In
`mondo-server/test/PublicTest.hs`, update the one-script assertions for the initial
form, the hostile definition and the returned 422 form. In `verifyFormPage`, compare
the policy's two script hashes with the hashes of the actual inline texts. Keep the
escaping assertions. Update both script counts in `tests/api/form.hurl` to two.
Reuse the existing served-post check in `PublicTest.hs` that inspects the stored event
to prove the skipped answer was dropped.

In `tests/api/conditions-check.ts`, run the document code against a small model of
three questions. A yes on the first reveals the second, and a yes on the second
reveals a required third. Fill all three, change the first to no, then back to yes.
Check that both dependents are hidden, disabled and omitted from the post while
skipped. Both must return with their values and the correct required marker on the
first change back. Verify the asked identifiers in each `mondo:path` event.

### Milestone 3: a real browser, the documents and the decision record

Repeat the three-question scenario in `tests/api/browser-check.ts` with real control
events. Verify that the restored third answer is present, then choose no on the first
question again. Wait out the fixture's minimum fill time before clicking
`form button[type="submit"]`. Through the owner's API verify one response with both
dependents marked unasked and neither answer stored.
Run the cookie check after the scenario. If translation has already landed, read the
marker from the active wording when rendering it.

Update the documents. In `README.md` under "Public forms", say that the served form hides
skipped questions when scripts run. Explain that without scripts every question is
visible and forms requiring proof of work cannot be sent. In
`docs/initial-spec.md`, section 10 describes the HTML form; add one sentence. In
`docs/roadmap.md`, remove this item from the public form list.

Record the decision. Following `agents/skills/exec-plan/ADR.md`, allocate the next handle
with `okf id next docs/adr --profile docs/adr/profile.dhall ADR` and write a record titled
"Mirror the response path in the served form's script": the browser mirrors, the server
decides, the corpus proves agreement, numbers travel as text, and a page without the
script retains the current behavior. Amend ADR-25 to describe both inline scripts.
Every form already embeds `work.js`. It runs the solver only for proof of work.

At the end, `just check` passes, and with `MONDO_BROWSER` set the browser check's result
file reports the new scenario.


## Concrete Steps

Work from the repository root inside the development shell.

```bash
nix develop
```

Generate the corpus and check the script against it.

```bash
just condition-cases
just conditions-check
```

The second command prints one line and exits 0. The number is however many cases the
generator writes:

```text
conditions-check: 400 cases agree
```

Run the Haskell suites that cover the page.

```bash
cabal test mondo-server-form mondo-server-public --test-show-details=direct
```

`mondo-server-form` ends with its existing line and a new one:

```text
Form controls and the form decoder agree.
The condition cases are current.
```

Run the browser check through the conformance runner. Set `MONDO_BROWSER` to a Chrome or
Chromium binary; the path below is the one the first boundary review used on macOS.

```bash
MONDO_BROWSER="/Applications/Google Chrome.app/Contents/MacOS/Google Chrome" ./scripts/http-conformance
```

The runner prints its evidence directory, `.artifacts/http-conformance/run.<id>`, and
`browser-check.json` in it gains an entry for the conditional form.

Run the whole gate.

```bash
just check
```


## Validation and Acceptance

The plan is accepted when each of these holds.

The two rules agree. `just conditions-check` reports every generated case equal, the
corpus holds at least one case for each condition kind, for each closed domain, for an
unreadable value, every numeric boundary and exponent case in Milestone 1, and decimals
on, just above and just below a bound. The command
`cabal test mondo-server-form` fails if the corpus is stale.

The page reacts. In a real browser, choosing the answer that skips a question removes it
from view and disables its control, choosing the other answer brings it back marked
required, and both dependent answers return in the same update. The page sets no
cookie and requests nothing.

The server is still the authority. A form sent with a skipped question hidden is accepted
and stores a path that marks the question as not asked. A form sent by a client that
ignores the script, with an answer to that question, is accepted with the answer dropped.
A form that omits a required question the path does ask is answered `422` with the
sentence beside that question, as today.

The page without the script is unchanged in behavior. `mondo-server-public` passes with
its existing form checks, every question is present in the markup, and no conditional
question shows a required marker unless the script reveals it. With proof of work off,
a no-script submission is accepted. With it on, the rendered form includes the
`noscript` explanation and disabled Send button. The existing browser scenario checks
that solving the proof of work enables Send.

The policy is exact. The form page's `Content-Security-Policy` names two script hashes,
each the SHA-256 of an embedded script, and the fixed pages that hold no form still allow
no script at all.

`just check` passes from a clean tree.


## Idempotence and Recovery

Every step can be repeated. `just condition-cases` rewrites the corpus from a fixed seed
and produces the same bytes each time. If a dependency upgrade changes the generator's
output, the suite fails with the stale-corpus message; regenerate and commit the file with
the upgrade.

The script and the page change together. A change to `form.js` changes its hash, and the
policy is computed from the embedded text, so the two cannot drift. If a build serves a
page whose condition script a browser refuses, all questions remain visible. If the
proof-of-work script cannot run either, forms requiring it remain disabled.

Nothing is stored differently, so there is nothing to migrate and nothing to roll back in
the database.


## Interfaces and Dependencies

No package is added. `bun` runs the script check and is already in the development shell,
where `tests/api/run-instruments` uses it.

`mondo-server/public/assets/form.js` leaves these on `globalThis.mondoForm`. The next child
plan depends on `path` and on the event.

```javascript
// The answer a browser's values mean for a domain kind, or undefined.
mondoForm.read(kind, values)

// Whether a condition holds over the answers known so far.
mondoForm.holds(condition, known)

// For each question in order: { id, asked }.
// questions: [{ id, kind, when }], fields: [[name, value], ...]
mondoForm.path(questions, fields)
```

In a document the script dispatches, on the form element, at load and whenever the asked
set changes:

```javascript
new CustomEvent("mondo:path", { detail: { asked: ["question_…", "question_…"] } })
```

In `mondo-server/public/Mondo/Public/Html.hs`:

```haskell
data QuestionView = QuestionView
  { question :: !Question,
    markRequired :: !Bool,
    -- | Required whenever it is asked, and asked only under a condition.
    requiredWhenAsked :: !Bool,
    entered :: ![Text],
    problem :: !(Maybe Text)
  }

-- | A condition as the page's script reads it, with numbers as decimal text.
conditionData :: Condition -> Value

-- | The script that shows and hides questions.
formScript :: Text
```

The markup contract, which the next child plan and the browser check rely on: each
question is an element with class `question` and the attributes `data-question`,
`data-kind` for a closed domain and `data-when` for a conditional one; a question that is
not asked has the `hidden` attribute.
