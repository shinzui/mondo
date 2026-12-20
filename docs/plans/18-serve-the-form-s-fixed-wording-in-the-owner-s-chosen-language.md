---
id: 18
slug: serve-the-form-s-fixed-wording-in-the-owner-s-chosen-language
title: "Serve the form's fixed wording in the owner's chosen language"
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
      note: "Owner confirmed the decisions; fluent review of Japanese moved to a gate before first use"
    - model: "gpt-6.3-astra"
      harness: "codex-cli"
      at: 2026-12-20T00:22:59Z
      mode: "update"
      note: "Keep locale in the initial codec, check distinct translated errors and HTML refusals, and cover integration when translation lands last."
    - model: "gpt-6.2-sol"
      harness: "codex-cli"
      at: 2026-12-20T03:42:04Z
      mode: "implement"
      note: "Implement English and Japanese form wording, uniform refusals and the combined browser acceptance"
  reviews:
    - model: "gpt-6.3-astra"
      harness: "codex-cli"
      at: 2026-12-20T00:17:07Z
      verdict: "changes-requested"
      note: "Preserve legacy public-access fingerprints, reconcile ADR-19 with the pinned codec version, and check Japanese fixed pages and missing translations independently."
---

# Serve the form's fixed wording in the owner's chosen language

This ExecPlan is a living document. The sections Progress, Surprises & Discoveries,
Decision Log, and Outcomes & Retrospective must be kept up to date as work proceeds.
If durable project context changes, update or create ADRs in docs/adr/ in the same change.
Record friction met while implementing in the friction-log bundle as it occurs (see FRICTION.md).


## Purpose / Big Picture

Mondo serves a public instrument to visitors as an HTML page, the served form, at
`GET /f/{instrumentId}/form` on the process `mondo-public`. The owner writes the questions,
the options and the consent text. Everything else on the page is fixed wording that no
owner wrote: the Send button, "(required)", Yes and No, the statements about attribution
and retention, the sentence beside a wrong answer, the confirmation and the pages shown
when something goes wrong. That wording is English.

An owner who writes an instrument in Japanese therefore serves a page whose questions are
Japanese and whose button says "Send". The page also tells browsers and screen readers
that it is English, so a screen reader pronounces Japanese text with English rules.

After this change an owner chooses the language of the fixed wording for an instrument,
with one field of its public access settings. The served form, the sentences beside
answers, the notices, the confirmation and the page's declared language follow that
choice. English and Japanese ship. Adding a language requires a supported tag and a complete
wording record. The compiler checks that every sentence has a field.

To see it working, send `{"enabled": true, "locale": "ja"}` to
`PUT /instruments/{instrumentId}/public-access` for a published instrument and open its
served form. The page begins `<html lang="ja">`, the button reads 送信, and a required
question left empty comes back with この質問には回答が必要です。 beside it. An instrument whose
settings name no language is served in English, exactly as before.


## Progress

- [x] Milestone 1 (2026-12-20). The form and public endpoint suites verified
      English and Japanese wording, including `MONDO_PUBLIC_LOCALE=ja` on
      fixed pages and language declarations on rendered forms. A deliberately
      incorrect fallback failed with `FAIL: problem answer_required` and was
      restored.
- [x] Milestone 2 (2026-12-20). The public test suite verified byte-identical
      missing and rate-limit pages within each process locale, with a
      Japanese and an English form. Direct codec tests verified omission and
      rejection of unknown stored tags. The Keiro verdict was `replay-neutral`.
      HTTP run `run.R6YQGV` passed all 33 public-access and 42 form requests,
      including the locale retry, a language change without republication,
      and the Japanese form, error and confirmation.
- [x] Milestone 3 (2026-12-20). `just check` passed with Chrome enabled.
      `.artifacts/http-conformance/run.R6YQGV/browser-check.json` records the
      Japanese 422, correction and confirmation, then the Japanese
      three-section form with scripts enabled and disabled. The combined
      scenario stored one response per run, dropped the skipped answer, and
      set no cookies. The README and roadmap record the fluent review gate.


## Surprises & Discoveries

The daily cap has a separate HTML response path in the handler. The cap,
rate limiter, malformed and oversized bodies, refused origin, missing forms,
and an unavailable store all select the process locale. Returned forms,
static answer problems, token-required, stale, conflict and confirmation
pages select the locale of the found form. A stale static post after an
append race uses the fresh form's locale.


## Decision Log

- Decision (shared with the MasterPlan, confirmed by the owner on 2026-12-19): The owner chooses the language, per
  instrument, as the field `locale` of the public access settings. The visitor's browser
  is not consulted.
  Rationale: The fixed wording should match the language of the questions, which only the
  owner knows. Public access already holds how an instrument is presented to visitors and
  can change while the instrument is open, so a wrong choice is corrected without
  publishing a revision.
  Date: 2026-12-19

- Decision (confirmed by the owner on 2026-12-19): English (`en`) and Japanese (`ja`) ship.
  Rationale: One more language proves the mechanism. Japanese exercises a second script,
  a language without plural forms and a different sentence order around a number.
  Date: 2026-12-19

- Decision (owner, 2026-12-19): The plan does not wait for a fluent reader of Japanese.
  The Japanese sentences are written as well as they can be without one, and a fluent
  reader reviews them before any instrument is served in Japanese to visitors.
  Rationale: The owner chose not to block the mechanism on finding a reviewer. Nothing
  is served to a visitor yet: `mondo-public` is deployed nowhere before its boundary
  review. The review is a gate in the MasterPlan's Progress, and the README says the
  Japanese is unreviewed until that gate closes.
  Date: 2026-12-19

- Decision: A language is a closed type in the code, and the wording is a record with one
  compiled-in value per language. There is no translation file and no fallback sentence.
  Rationale: A missing sentence is then a compile error, not an English sentence in a
  Japanese page. The page loads nothing, so there is nowhere to fetch a catalog from, and
  no owner writes this text.
  Date: 2026-12-19

- Decision (confirmed by the owner on 2026-12-19): A page that is chosen without a found form uses the process's language, set
  by `public.locale`, and never an instrument's.
  Rationale: An unknown, a private and a closed instrument must get one identical answer
  ([ADR-22](../adr/22-serve-visitors-from-a-separate-process-under-a-restricted-role.md)).
  If a private instrument's language reached its refusal, the refusal's language would
  say that the instrument exists.
  Date: 2026-12-19

- Decision (confirmed by the owner on 2026-12-19): A stored language tag that the running binary does not
  know is a decoding failure, not English.
  Rationale: Serving English in place of the owner's choice would hide a deployment
  mistake from everyone. Test the failure directly in the stored settings decoder.
  Date: 2026-12-19

- Decision: Problem documents on the JSON routes stay as they are. Their `code` is the
  contract, and a page that renders the form itself writes its own sentences.
  Rationale: Translating `title` and `detail` would change what API clients parse and log.
  Date: 2026-12-19

Revision 2026-12-19. The owner confirmed the language as a field of public access,
English and Japanese, refusals in the process's language, and a decoding failure for an
unknown tag. Milestone 3 no longer requires a fluent reader's approval; that review moved
to a MasterPlan gate before first use, and the milestone gained the checks below instead.

Revision 2026-12-19. The service is unused, so this plan covers the initial codec and
current request retries without upgrade sequencing. The review also called for separate
checks of missing problem translations and actual HTML refusals. This plan owns the
combined browser check if translation lands last.


## Outcomes & Retrospective

English remains the default instrument locale and Japanese uses one complete
wording record. The process locale controls the HTML refusals that must be
identical for any instrument. Both generated API documents expose the
instrument locale where applicable. [ADR-31](../adr/31-select-form-wording-by-instrument-and-fixed-pages-by-process.md)
records the boundary.

The rendered wording checks covered the form controls, every known problem
and its fallback, both notices, each fixed page and confirmation, and the
one-day and thirty-day retention sentences. Startup accepted `en` and `ja`
and rejected `fr` with the supported tags. The fluent reviewer should look
closely at the attribution sentence and the distinction between the two
messages for an unreadable value and an invalid format. Those sentences
carry privacy and validation details that should remain clear in Japanese.

The browser test with scripts off included a skipped answer in the posted
form. The owner could see the skipped path but had no stored answer for
that question. The browser tests and exact hash comparison verified the
same script and policy reviewed in REV-2. No friction entries were logged.


## Context and Orientation

Mondo is a Haskell service built with cabal inside `nix develop` from the repository root.
This plan is the third child of
[the public form MasterPlan](../masterplans/3-improve-the-public-form-live-conditions-pages-and-translated-wording.md).
It has no prerequisite and can be implemented before or after its siblings,
`docs/plans/16-show-and-hide-conditional-questions-in-the-served-form.md` and
`docs/plans/17-group-questions-into-sections-and-page-through-them-in-the-served-form.md`.
They share files with it; "Working beside the sibling plans" below says what to do in
either order.

A locale, in this plan, is a language tag such as `en` or `ja` that selects one set of
fixed sentences. It selects nothing else: no number format, no date format, no time zone.

**The wording.** `mondo-server/public/Mondo/Public/Wording.hs` exports about forty
top-level English values: `submitLabel`, `requiredMarker`, `yesLabel`, `noLabel`,
`confirmationTitle`, `confirmation`, the title and sentence of each fixed page, the
notices `expiredNotice` and `changedNotice`, and two functions. `retention` takes a number
of days and writes "Your answers are kept for 30 days after you send them, then deleted."
`problemSentence` takes a problem code such as `answer_required` and writes the sentence
shown beside the question, with a general sentence for a code it does not know. The
attribution statement is `attributionStatement` in
`mondo-api/src/Mondo/Public/Api.hs`; `Wording.attribution` re-exports it, and the JSON
form document carries it in its `attribution` field.

**The pages.** `mondo-server/public/Mondo/Public/Html.hs` renders with `blaze-html`.
`document` wraps every page and writes `lang "en"`. `formPage` renders the served form,
`messagePage` a title and sentences, `problemsPage` a list of prompts with their problem
sentences. `mondo-server/public/Mondo/Public/Pages.hs` builds the fixed pages as constant
byte strings. `fixedPage` maps a status to one of them: 403, 404 and 405, 413, 429, any
5xx, and otherwise the page for a request that could not be read. The same module holds
`confirmationPage`, `tokenRequiredPage`, `conflictPage`, `stalePage` and
`unknownFieldPage`. Its middleware `formPages` turns any problem document on a form path
into the fixed page of its status; this is how a rate-limit refusal, which is decided
before any handler runs, becomes a page.

**Which pages know a form.** `mondo-server/public/Mondo/Public/Handler.hs` serves the form
and receives its post. Both go through `withForm`, which looks the instrument up and
answers `FormNotFound` for an unknown, a private and a closed instrument alike; the
handler then answers `fixedPage 404`. Only after `withForm` succeeds does the handler hold
the instrument's public access settings, in `current.access`. The pages it builds from
that point are the served form, the form sent back with problems or with a notice, the
problems page, and the confirmation, token-required, conflict, stale and unknown-field
pages. Even then it answers some conditions with `fixedPage`: a refused origin, a request
that cannot be read, a full daily cap, an unavailable store.

That gives the rule this plan implements. A page built by `fixedPage` uses the process's
language. A page built from a found form uses the instrument's language. The first group
is exactly the pages that must not vary with an instrument.

**Public access.** `mondo-core/src/Mondo/Instrument/PublicAccess.hs` defines
`PublicAccess`: `enabled`, `allowedOrigins`, `plainPost`, `proofOfWork`, `dailyCap` and
`successUrl`. It is stored as one JSON document in the instrument's events and in the
read model's `public_access` column. The `FromJSON` instance gives every absent field a
fixed default, so a document written by an earlier version still decodes.
`PublicAccessInput` is the owner's request with every field optional,
`validatePublicAccess` resolves defaults and reports every problem as a code such as
`origin_invalid`, and `publicAccessFixtures` lists the fixture values that the Keiro DSL's
checks use. The Keiro DSL is the language in which this service's aggregates, commands
and events are specified; `domain/mondo/shared.keiro` declares `PublicAccess` as
`mapped opaque`, meaning the event stores it as a single JSON value through this Haskell
codec. `just keiro-check`, `just keiro-diff` and `just keiro-conformance` run the DSL's
checks, and `keiro-diff` writes `.artifacts/replay-impact.json`, which lists any stored
event whose replay a change affects.

**The owner's API.** `PublicAccessRequest` and `PublicAccessResponse` in
`mondo-api/src/Mondo/Instrument/AuthoringApi.hs` are the bodies of
`PUT` and `GET /instruments/{instrumentId}/public-access`. `accessInput` and
`accessResponse` in `mondo-server/src/Mondo/Instrument/AuthoringHandler.hs` convert them.
`docs/openapi.json` and `docs/openapi-public.json` are generated by `just openapi` and
checked by `just openapi-check`.

**Settings.** `mondo-server/public/Mondo/Public/Config.hs` declares the public process's
settings, each with a key such as `public.port`, an environment name such as
`MONDO_PUBLIC_HTTP_PORT` and a default, and builds `PublicSettings`.

**The tests.** `mondo-server/test/PublicTest.hs` (cabal suite `mondo-server-public`)
checks pages and headers. `verifyUniformMissing` exercises the JSON endpoints.
`verifyFormPage` compares missing and rate-limited HTML responses on paths ending in
`/form`. `mondo-server/test/FormTest.hs` (`mondo-server-form`) checks rendering against
the form decoder. The Hurl suites
`tests/api/public-access.hurl` and `tests/api/form.hurl` run in
`scripts/http-conformance`, as does `tests/api/browser-check.ts` when `MONDO_BROWSER`
names a Chrome binary.

These decision records apply.

- [ADR-25](../adr/25-render-the-public-form-as-html-and-let-only-allowed-origins-frame-it.md)
  renders the page from fixed English text and says that translations would need a locale
  per instrument, which no plan had. This plan provides it and amends the record.
- [ADR-19](../adr/19-store-public-access-on-the-instrument.md) stores public access as one
  versioned settings value, in which an absent field takes a fixed default and never the
  running process's configuration. The new field follows that rule: absent means English,
  whatever `public.locale` is.
- [ADR-22](../adr/22-serve-visitors-from-a-separate-process-under-a-restricted-role.md) and
  [ADR-28](../adr/28-confine-the-public-role-per-row-and-accept-the-residual-boundary-risks.md)
  keep refusals uniform. They decide which pages may follow an instrument's language.

No cross-repository decision record applies.


## Plan of Work

### Milestone 1: one wording per language, and the process's own

Add `mondo-core/src/Mondo/Instrument/Locale.hs` with the closed type `Locale`, its two
values, and the conversion to and from a tag. Expose it from `mondo-core`. It lives in the
core package because Milestone 2 stores it in `PublicAccess`.

Rewrite `Wording.hs`. Give each sentence a strict field in `Wording`, including one
field for each known problem and one for the general fallback. Keep `retention` a
function of the day count. In `mondo-server/mondo-server.cabal` the existing
`-Werror=missing-fields` catches incomplete records. Make incomplete pattern matches
an error locally in `Wording.hs` and cover every `Locale` explicitly in `wordingFor`.
Keep English wording unchanged. Define `attributionStatement` as a function of locale
in `mondo-api/src/Mondo/Public/Api.hs` and use it for both the JSON document and the
wording record. This preserves the direction of the package dependencies.

Use a single `problemSentence` function for every language. Select the appropriate
field by code and reserve the general fallback for unknown codes. Export the known
codes as `problemCodes`. In the test, independently list the six currently supported
codes and their expected fields. Check that the list matches, so a missing entry in
the implementation cannot silently remove a test case.

Write the Japanese record. Use plain, polite forms, the wording a visitor meets on a
well-made Japanese web form. Japanese has no plural, so `retention` writes one sentence
for any number of days. Milestone 3 checks these sentences, and a fluent reader reviews
them before first use.

Thread the wording through the renderers. `document` takes the locale and writes its tag
as `lang`. `formPage`, `messagePage`, `problemsPage` and `renderQuestion` take the
`Wording` or read it from the view they are given. In `Pages.hs`, every page becomes a
function of the locale, and `formPages` takes the process's locale. Pass it at the
middleware call in `mondo-server/public/Mondo/Public/App.hs`. For this milestone the
handler passes the process's locale everywhere.

Add the setting `public.locale` to `Config.hs`, with the environment name
`MONDO_PUBLIC_LOCALE`, the default `en`, and a validator that refuses a tag Mondo does not
have, naming the supported tags. Add it to `PublicSettings` and to the settings table in
`README.md`.

At the end, run `mondo-server-public` with English as the default. Set the new field
in the test's `PublicSettings` fixture. With the Japanese setting, request an unknown
HTML form and check `lang="ja"` and the Japanese not-available sentence.

In `mondo-server-form`, check every record for empty text, including the retention
sentence for one and thirty days. For each locale, verify the mapping for
`answer_required`, `answer_wrong_kind`, `answer_out_of_bounds`, `answer_unknown_option`,
`answer_bad_format` and `unknown_field`. Each result must equal the expected field and
differ from the general fallback. Japanese results must also differ from English.
Verify that an unknown code gets the locale's general sentence. Redirect one known
code to the fallback temporarily and confirm that the test names that code, then
restore it. If paging is present, verify each progress template has exactly one
`{page}` and one `{pages}` placeholder.

### Milestone 2: the owner's choice

Add `locale` to `PublicAccess`. An absent field means English, independent of the
process setting. Omit the field when encoding English. Round-trip English and Japanese,
test an absent tag and reject an unknown stored tag. Add optional text to
`PublicAccessInput`. In `validatePublicAccess`, resolve omission to English and report
`locale_unsupported` for an unsupported tag. Add a Japanese case to `publicAccessFixtures`.

This is the first, undeployed version of the settings. Keep the initial codec at version
one in `domain/mondo/shared.keiro`, as required by `scripts/check-keiro-coverage.jq`.
ADR-19 covers this pre-release addition. When implementing it, add the language to the
list of settings in that record and update the wording that describes it as planned.
Run the Keiro checks. Expect `replay-neutral` from the DSL diff and verify the JSON
behavior directly in the tests above.

Add optional text `locale` to `PublicAccessRequest` and text `locale` to
`PublicAccessResponse`. Convert it in `accessInput` and `accessResponse`.
`setPublicAccess` already fingerprints the whole request through `jsonText request`.
Keep that behavior. Verify a repeated request returns its accepted settings and a
different locale under the same key returns `409 request_key_conflict`. Add `locale`
to `PublicFormDocument` in `mondo-api/src/Mondo/Public/Api.hs`, fill `attribution` from
that same language and regenerate both OpenAPI documents.

In `Handler.hs`, every page built from a found form takes `current.access.locale`: the
served form, the form sent back with problems or a notice, the problems page, and the
confirmation, token-required, conflict, stale and unknown-field pages. Every call to
`fixedPage` takes the process's locale. Read the handler from top to bottom and classify
each page it can answer with; record the list in this plan's Surprises & Discoveries if it
differs from the one in Context and Orientation.

Extend `verifyFormPage` in `PublicTest.hs`. Repeat the HTML checks for English and Japanese process
settings. On `/f/{instrumentId}/form`, compare GET and valid form-encoded POST
refusals for unknown, malformed, draft, private and closed instruments. Include private
instruments of both languages and a Japanese instrument configured before closing.
Require identical 404 bodies and headers within each process setting, the expected
`lang` and the correct translated sentence. Keep `verifyUniformMissing` for JSON.

Use the existing limited application with separate clients to compare HTML 429
responses for an open Japanese instrument and an unknown identifier. Check matching
pages in the process language and a valid `Retry-After` on each. Exercise the other
fixed pages for a full cap, malformed body, size limit, refused origin and unavailable
store with process and instrument languages different. Check the process wording in
each, including the separate `capPage` path in `Handler.hs`.

With English process settings, verify a Japanese form, a 422 required-answer error
and a confirmation in Japanese. With Japanese process settings, verify an instrument
without a locale still renders in English. For both instrument languages, a form with
proof of work enabled must render the translated `noscript` explanation and disabled
Send button. Without proof of work, submit the form without scripts and verify acceptance.

Extend `tests/api/public-access.hurl`: set `ja` and read it back; send `fr` and get the
problem with `locale_unsupported`; read settings that never named a language and get `en`.
Include the same-key retry and locale conflict above.
Extend `tests/api/form.hurl` with a Japanese form.

### Milestone 3: a careful draft, a real browser and the documents

No fluent reader of Japanese reviews the sentences in this plan; the owner decided that
on 2026-12-19, and the review happens before first use. Make the draft as good as it can
be without one, and leave the reviewer little to do:

- Use one register throughout, the polite です・ます form, and no honorific forms beyond
  what a public web form normally uses.
- Keep a glossary in a comment at the top of the Japanese record: the one word chosen
  for send, required, form, answer, question and page. Use each the same way in every
  sentence.
- Translate each sentence back into English without looking at the English record, and
  compare. Rewrite any sentence whose meaning moved.
- Read every sentence in the rendered pages, not only in the source: the form, the form
  sent back with each problem code, each notice, the confirmation and every fixed page.
  Check the retention sentence with 1 day and with 30.
- Use full-width Japanese punctuation, and no space between a number and its counter.

Write the sentences the checks left doubtful into this plan's Outcomes & Retrospective,
so that the reviewer starts with them.

The review itself is a gate in the MasterPlan's Progress. When this plan completes, add
the same gate to `docs/roadmap.md` under "Gates open on finished work": no instrument is
served in Japanese to visitors until a fluent reader has read every sentence in the
rendered pages and the corrections are applied.

Add a scenario to `tests/api/browser-check.ts`: an instrument set to Japanese is opened,
the document's language is `ja`, and `form button[type="submit"]` carries the Japanese
label. A post without a required answer shows the Japanese sentence. Wait out the
minimum fill time and submit a complete answer. Check the Japanese confirmation and
one new submission in the owner's progress. Check cookies after all scenarios.

If paging is already implemented, this milestone owns the combined browser check.
Use a Japanese three-section form with proof of work off. A first-page choice skips
the only question in the middle section. Verify it is hidden. Press Next and check
Japanese navigation, progress on page two of two and Send. Submit, then repeat with
scripts disabled and a fresh token. Check that
all questions are visible, navigation is hidden and an entered answer to the skipped
question is dropped. Wait out the minimum fill time before each post. Verify one new response per
run through the owner's API and no cookies. Record the `browser-check.json` evidence
in the MasterPlan's Progress. If paging comes later, its milestone owns this check.

Update the documents. In `README.md`, add `locale` to the public access fields with the
supported tags and the statement that the Japanese wording has not yet been reviewed by
a fluent reader. Include `public.locale` in the settings table. Update section 10 of
`docs/initial-spec.md` to explain that the owner chooses the language of the fixed
wording. Owner-written text stays as supplied. Fixed refusal pages use the process
language. Remove the completed wording item from `docs/roadmap.md` and retain the
separate item about translation of instruments.

Record the decision. Following `agents/skills/exec-plan/ADR.md`, allocate the next handle
with `okf id next docs/adr --profile docs/adr/profile.dhall ADR` and write a record titled
"Choose the form's fixed wording per instrument and keep refusals in the process's
language". Amend ADR-25, whose context and consequences say there is no locale, and check
that ADR-19 describes the initial settings codec from Milestone 2.

At the end, `just check` passes.

### Working beside the sibling plans

The first sibling reveals the existing required marker. The second adds Next, Back
and a progress line and reuses the required-answer sentence. If paging has landed,
move its English constants into the record and supply their Japanese equivalents.
Preserve the progress placeholders in the order each language needs. If translation
lands first, the paging plan adds these fields to both records and checks the templates.

No sentence a visitor reads may be written in `mondo-server/public/assets/form.js` or
`mondo-server/public/assets/work.js`. `work.js` today leaves the status text to the
markup; check that this is still so, and move any sentence found in a script into the
record, passed through a `data-` attribute.


## Concrete Steps

Work from the repository root inside the development shell.

```bash
nix develop
```

After Milestone 1, run the page suites.

```bash
cabal test mondo-server-form mondo-server-public --test-show-details=direct
```

To see the process's language by hand, start the development services as `README.md`
describes under "Run locally": `process-compose up` in one shell, and in another the
environment that section and "Public forms" list, which includes `DATABASE_URL`,
`MONDO_PUBLIC_FORM_TOKEN_KEY` and `MONDO_PUBLIC_BASE_URL`. Then start the public process
in Japanese.

```bash
MONDO_PUBLIC_LOCALE=ja cabal run mondo-public
```

In a second shell, ask for a form that does not exist. The identifier is well-formed and
unknown; `tests/api/form.hurl` uses the same one.

```bash
curl -s http://127.0.0.1:8081/f/instrument_01h455vb4pex5vsknk084sn0zz/form | grep -o '<html lang="[a-z]*">'
```

```text
<html lang="ja">
```

A tag Mondo does not have stops the process at start. The error names the setting
`public.locale` and the supported tags; copy its exact text into this section once the
validator is written.

```bash
MONDO_PUBLIC_LOCALE=fr cabal run mondo-public
```

After changing `PublicAccess` in Milestone 2, run the DSL checks and regenerate the API
documents.

```bash
just keiro-check
just keiro-diff
just keiro-conformance
jq '.' .artifacts/replay-impact.json
just openapi
just openapi-check
```

Set a language as the owner. `$TOKEN` is an owner's bearer token and `$INSTRUMENT` the
identifier of a published instrument; `tests/api/public-access.hurl` shows the requests
that create one. The response is the settings as stored.

```bash
curl -s -X PUT "http://localhost:8080/instruments/$INSTRUMENT/public-access" \
  -H "Authorization: Bearer $TOKEN" -H "Idempotency-Key: set-japanese" \
  -H "Content-Type: application/json" -d '{"enabled": true, "locale": "ja"}'
```

```json
{
  "enabled": true,
  "allowedOrigins": [],
  "plainPost": false,
  "proofOfWork": false,
  "dailyCap": 1000,
  "successUrl": null,
  "locale": "ja"
}
```

Run the conformance suites with a browser, then the gate.

```bash
MONDO_BROWSER="/Applications/Google Chrome.app/Contents/MacOS/Google Chrome" ./scripts/http-conformance
just check
```


## Validation and Acceptance

The plan is accepted when each of these holds.

The owner chooses. `PUT /instruments/{instrumentId}/public-access` with `"locale": "ja"`
is accepted and read back; with `"locale": "fr"` it is refused with a problem that lists
`locale_unsupported`; settings that never named a language read back `en`.

The page follows the choice. A Japanese instrument's served form declares `lang="ja"` and
shows the Japanese button, required marker, attribution and retention statements. A post
without a required answer returns `422` with the Japanese sentence beside the question. An
accepted post shows the Japanese confirmation. The JSON form document has
`"locale": "ja"` and the Japanese attribution. An instrument without the field is served
exactly as before this plan.

A refusal reveals nothing. The pages for an unknown identifier, a private English
instrument, a private Japanese instrument and a closed Japanese instrument are
byte-identical, headers included. A rate-limit refusal on a Japanese form's path equals
one on an unknown path. With `MONDO_PUBLIC_LOCALE=ja` all of them are Japanese, and still
identical.

The settings round-trip in both languages. A missing field means English regardless
of process locale. An unknown stored tag fails decoding. Identical retries replay and
changing only the locale conflicts. The Keiro checks and direct codec tests pass.

Every language is complete. Each known problem code selects its own nonempty sentence.
Returning the generic fallback or the English sentence for a Japanese problem fails
the test. An unknown code returns the localized fallback. Removing a field from the
Japanese record fails compilation.

The HTML checks in Milestone 2 pass, including the proof-of-work exception with
scripts off. If paging is present, the combined browser check also passes.

The Japanese is a checked draft and says so. Every sentence passed the checks of
Milestone 3, the doubtful ones are listed in Outcomes & Retrospective, the README says the
Japanese is unreviewed, and the review gate is in `docs/roadmap.md`.

`just check` passes from a clean tree.


## Idempotence and Recovery

Every step can be repeated. No table changes and no migration is added: the language is a
field inside a JSON document that already exists.

There are no deployed binaries, live receipts or production data. No rollout rehearsal
is needed. If a fixture fails to decode, inspect the stored tag and the codec before
changing the fixture. Investigate unexpected replay impact and rerun the direct
round-trip tests and Keiro checks together.


## Interfaces and Dependencies

No package is added.

In `mondo-core/src/Mondo/Instrument/Locale.hs`:

```haskell
data Locale = English | Japanese
  deriving stock (Bounded, Enum, Eq, Ord, Show)

-- | The tag stored in settings and written as the page's @lang@.
localeTag :: Locale -> Text

parseLocale :: Text -> Maybe Locale

supportedLocales :: [Locale]
```

In `mondo-core/src/Mondo/Instrument/PublicAccess.hs`, `PublicAccess` gains
`locale :: !Locale` and `PublicAccessInput` gains `locale :: !(Maybe Text)`. The stored
document's field is `"locale"`, a tag, absent for English.

In `mondo-server/public/Mondo/Public/Wording.hs`, at the end of Milestone 1:

```haskell
data Wording = Wording
  { pageTitle :: !Text,
    attribution :: !Text,
    retention :: !(Natural -> Text),
    requiredMarker :: !Text,
    yesLabel :: !Text,
    noLabel :: !Text,
    submitLabel :: !Text,
    -- … one field for each sentence the module exported before …
    answerRequired :: !Text,
    answerWrongKind :: !Text,
    answerOutOfBounds :: !Text,
    answerUnknownOption :: !Text,
    answerBadFormat :: !Text,
    unknownField :: !Text,
    generalProblem :: !Text
  }

wordingFor :: Locale -> Wording

problemSentence :: Wording -> Text -> Text

-- | The problem codes that have a sentence of their own in every language.
problemCodes :: [Text]
```

In `mondo-server/public/Mondo/Public/Pages.hs`, each page takes the locale:

```haskell
fixedPage :: Locale -> Int -> Lazy.ByteString
confirmationPage :: Locale -> Lazy.ByteString
formPages :: Locale -> GrantKey -> Middleware
```

In `mondo-server/public/Mondo/Public/Config.hs`, `PublicSettings` gains
`locale :: !Locale`, read from `public.locale` (`MONDO_PUBLIC_LOCALE`), default `en`.

In `mondo-api`, `PublicAccessRequest` gains `locale :: !(Maybe Text)`,
`PublicAccessResponse` and `PublicFormDocument` gain `locale :: !Text`, and
`attributionStatement` becomes `Locale -> Text`.
