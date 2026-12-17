---
id: 11
slug: serve-the-embeddable-html-form-and-accept-plain-form-posts
title: "Serve the embeddable HTML form and accept plain form posts"
kind: exec-plan
created_at: 2026-12-16T20:01:39Z
intention: "intention_01ma06vyhjeg8b0wqk3erey3n1"
master_plan: "docs/masterplans/2-serve-landing-pages-public-instruments-behind-an-abuse-resistant-endpoint.md"
provenance:
  created_by:
    model: "claude-fable-5-2"
    harness: "claude-code"
    at: 2026-12-16T20:01:39Z
  revisions:
    - model: "gpt-6.3-astra"
      harness: "codex-cli"
      at: 2026-12-17T00:05:25Z
      mode: "update"
      note: "Require displayed revisions, preserve native form origins and separate automation from validation."
    - model: "claude-opus-5-5"
      harness: "claude-code"
      at: 2026-12-17T02:32:27Z
      mode: "implement"
      note: "Implement M1: form-body decoder, wording and controls with a round-trip property"
    - model: "claude-opus-5-5"
      harness: "claude-code"
      at: 2026-12-17T03:25:24Z
      mode: "implement"
      note: "M3-M5 implemented; browser checks recorded"
  reviews:
    - model: "gpt-6.3-astra"
      harness: "codex-cli"
      at: 2026-12-17T00:05:25Z
      verdict: "approved"
      note: "The two HTML paths share admission and have browser, field error and stale consent checks."
---

# Serve the embeddable HTML form and accept plain form posts

This ExecPlan is a living document. The sections Progress, Surprises & Discoveries,
Decision Log, and Outcomes & Retrospective must be kept up to date as work proceeds.
If durable project context changes, update or create ADRs in docs/adr/ in the same change.
Record friction met while implementing in the friction-log bundle as it occurs (see FRICTION.md).


## Purpose / Big Picture

After this plan a founder can put a Mondo form on a landing page without writing a script.
There are two ways. Mondo serves the form as an HTML document that the page embeds in a
frame, with the consent text first, the questions, and the abuse checks built in. Or the
page keeps its own static HTML form and posts it straight to Mondo.

Both ways validate each answer against its question. A visitor who leaves a required
question empty, or types text where a number belongs, gets the form back with a message
beside each failing question and everything else still filled in. An accepted submission
shows a confirmation, or sends the visitor to the page the owner chose.

A reader can see it work by opening the served form in a browser, or by running the `form`
suite, which fetches the HTML, posts it the way a browser would, and checks the pages that
come back.


## Progress

- [x] M1: A form-encoded body decodes to the same answers as the JSON body, for every
      answer domain, and what the renderer emits for a control is what the decoder reads.
      (2026-12-17: `mondo-server-form` renders 2,000 generated questions of every
      domain with a valid answer entered, reads the pairs a model browser submits, and
      decodes each back to the same answer. Prompts, labels, option keys and values
      contain markup characters, quotes and non-ASCII. A model browser drops the newline
      after `<textarea>`, and removing the renderer's guard newline makes the property
      fail after 32 cases. 500 generated name and value lists survive form encoding.
      Envelope, conversion and escaping cases pass. `blaze-html` 0.9.2.0 resolves under
      the pinned index state.)
- [x] M2: `GET /f/{instrumentId}/form` returns an HTML document with the consent text, the
      questions, the token and the decoy field, escaped, under a content security policy
      that lets only the allowed origins frame it.
      (2026-12-17: `mondo-server-public` asks for the page with `Accept:
      application/json` and gets `200 text/html;charset=utf-8`. The consent text,
      attribution and retention come before the first control, and the instrument's
      title appears nowhere. There are two radios for the yes-or-no question, one
      control each for the others, one `mondo_token`, `mondo_revision` 1, the
      off-screen `website` field and one script. The policy is `default-src 'none';
      base-uri 'none'; style-src 'sha256-…'; script-src 'sha256-…'; form-action 'self';
      frame-ancestors https://www.example.com`, with `Referrer-Policy: same-origin`
      and no `X-Frame-Options`. With no allowed origin it ends `frame-ancestors
      'none'`, with `X-Frame-Options: DENY`. With proof of work on, the button is
      disabled and the form names `data-work-bits`. A definition whose prompt, option
      label and consent hold `<script>`, a quote, `</textarea>` and `<img>` yields one
      `script` element, no `img` and one `</textarea>`. Unknown, malformed, draft,
      closed and withdrawn forms get byte-identical `404` pages. The 61st read from a
      drained client gets the same `429` page with `Retry-After` for an existing and
      an unknown form. The JS SHA-256 matches Bun's for every padding boundary and
      solves 16 bits in 56 ms under Bun.)
- [x] M3: A post of the served form is accepted, or comes back with a message per failing
      question and the entered values kept. Proof of work is computed by the form's script
      when the instrument requires it.
      (2026-12-17: `mondo-server-public` posts the served form with the endpoint's own
      `Origin` and gets the confirmation: one response, whose event holds the kept
      answers and not the value for the skipped question. The same post again is
      confirmed and creates nothing. A required answer left empty and `ten` in a number
      field give `422`: both messages, `aria-describedby` on the control, `ten` and an
      escaped `"><script>` kept, one script element and the original token. After
      correcting, the same token is accepted. A token posted too soon (an application
      with a 60-second minimum), and the decoy filled, get the same confirmation and
      create nothing. A forged token gets `409` with a new token, the entered `7` and
      the expiry notice, and the resubmission is accepted. No `Origin`, `null` and
      another origin get the `403` page. `next`, `redirect` and `successUrl` fields get
      `422` and are not echoed. With a success URL, an accepted post to
      `…/form?next=https://evil.example` gets `303` to exactly the owner's URL. After a
      second revision, the old page's post gets `409` with the new consent, revision 2
      and none of the old values, and its resubmission is accepted. A full cap of one
      gets the `429` page with a positive `Retry-After`. A repeated reserved field and
      201 fields get `400` pages for an existing and an unknown form, a JSON body gets
      the `415` page, and POST to an unavailable form gets the GET's `404` page. The
      7th post from a drained client gets the same `429` page for any form. The browser
      timing of proof of work is recorded under M5.)
- [x] M4: A static page on an allowed origin posts its own form when the owner turned plain
      posts on, and gets a confirmation, a redirect or an error page.
      (2026-12-17: with plain posts on, a tokenless post from the allowed origin is
      confirmed and creates one response. The identical post again creates nothing,
      and other answers create a second. A valid `mondo_key` is the key, and `short`
      gets `400`. No `Origin`, `null`, another origin and the endpoint's own create
      nothing. Invalid answers get `422`, naming "Did you visit before?" and "Your
      email" with their sentences and not the entered value. A `redirect` field gets
      `422` without its name. A missing `mondo_revision` gets `400`. After a new
      revision, the stale copy gets `409` "This form is out of date". There are still
      three responses and three receipts. With plain posts off, the post gets the
      `400` "only from its own page" page.)
- [x] M5: The `form` suite passes in `scripts/http-conformance`, the browser checks are
      recorded, and the embedding guide, the ADR and the specification are updated.
      (2026-12-17: `run.TDmd3V` passed `form` (37 requests), `work-check.ts` ("16 bits
      solved in 66 ms; a failing counter was discarded") and `browser-check.ts` in
      Chrome for Testing 159.0.8154.6. The README has the embedding guide, ADR-25
      records HTML rendering and the embedding policy, and section 10 of
      `docs/initial-spec.md` settles the HTML form. `nix develop -c just check`
      exited 0.)


## Surprises & Discoveries

The [Fetch standard](https://fetch.spec.whatwg.org/#append-a-request-origin-header)
can give a native POST a null origin under `no-referrer`. Serve the HTML form with
`Referrer-Policy: same-origin` so its own POST can pass the origin check without
sharing its URL across origins. Keep the JSON default and reject null origins.

`scripts/http-conformance` unsets every `MONDO_` variable, and `hinagata`'s `db with` starts
the leased runner with a filtered environment. An opt-in for the runner never arrives, and
nothing reports that it was skipped. The browser binary is captured before the unset and
passed through the scratch directory
([FRIC-10](../friction-log/10-the-conformance-runner-drops-its-caller-s-environment-in-two-places.md)).

A browser talking to the public process through the loopback proxy sends no
`X-Forwarded-For`, so every tab is one client, and the seventh post in a minute is refused
with the rate page. The browser check names a client per tab with
`Network.setExtraHTTPHeaders`, as a proxy would.

In a page the browser holds open, "ten" also occurs in the page's own text ("content"), so a
check that an entered value is not echoed must use a value that the page cannot contain.


## Decision Log

- Decision: The browser checks are a script, `tests/api/browser-check.ts`, that drives
  Chromium over the DevTools protocol, run by `tests/api/run-instruments` only when
  `MONDO_BROWSER` is given to `scripts/http-conformance`. `bun` is added to the dev shell.
  Rationale: A script repeats the checks for every later change, where a manual session
  would be done once. The protocol needs no package beyond `bun`'s WebSocket, and keeping
  it opt-in leaves `just check` independent of a local browser.
  Date: 2026-12-17

- Decision: The served form's post must name an origin: the endpoint's own
  (`public.base-url`) or one the owner allows. A post without `Origin`, or with `null`,
  is refused with the `403` page. The malformed-body checks (encoding, field count,
  repeated reserved field) run before the lookup; a missing revision is checked after
  the form and the origin, as the JSON route checks its envelope.
  Rationale: Every browser in use sends `Origin` on a form post, and the served form's
  `Referrer-Policy: same-origin` keeps it from being `null`. A post without one is not
  from a browser on a page Mondo or the owner serves.
  Date: 2026-12-17

- Decision: Answers to an expired, forged or changed form get `409` with the current
  form, not `200`. Invalid answers to the served form get `422` with the form, the
  original token and the entered values. The confirmation's policy frames like the form
  and holds no form.
  Rationale: The plan's acceptance names these statuses, and a status other than 200
  keeps the counters and a page's own script able to tell a refusal from a received
  submission.
  Date: 2026-12-17

- Decision: The fixed pages that name no form (unavailable, too many, too large,
  unreadable, not allowed) carry `default-src 'none'; base-uri 'none'; style-src <hash>;
  form-action 'none'; frame-ancestors *`, the default `Referrer-Policy: no-referrer`
  and no script. A form page carries the plan's policy and `same-origin`. A refusal
  decided before the handler is rewritten into its fixed page by `Mondo.Public.Pages`,
  which also sets `Accept: text/html` on every `/form` request so servant never
  answers `406`.
  Rationale: The limiter and the body limit answer before any form is known, so their
  pages cannot name the allowed origins. A page with nothing to click carries no
  clickjacking risk, and a visitor inside the owner's frame then sees why the form did
  not load instead of a browser error.
  Date: 2026-12-17

- Decision: The form's script holds its own synchronous SHA-256 and is embedded in
  every form page, but it acts only when the form names `data-work-bits`. With proof
  of work on, the submit button is rendered disabled and only the script enables it.
  Rationale: One promise per `crypto.subtle` digest makes a 65,536-attempt search
  many times slower. One constant script keeps the policy to one hash. A disabled
  button stops a visitor without scripts from sending a form that would be dropped
  silently, and the `noscript` notice says why.
  Date: 2026-12-17

- Decision: A number range, and a scale with more than eleven points, is a text input
  with `inputmode`, not `type="number"`. A scale of up to eleven points is a row of radio
  buttons labelled at both ends. A textarea always begins with one newline. Free text is
  kept as entered, except that CR LF becomes LF; every other value is trimmed.
  Rationale: A browser silently sends an empty string for a number input it cannot
  parse, which would turn "text in a number field" into a misleading "required" message
  and lose the entered value. An HTML parser drops the first newline of a textarea, so
  without the guard a leading line break would not round trip. Browsers send a line
  break as CR LF.
  Date: 2026-12-17

- Decision: The HTML form has its own two routes, `GET` and `POST /f/{instrumentId}/form`.
  The JSON routes at `/f/{instrumentId}` are unchanged.
  Rationale: A form post from a browser must be answered with a page whatever its `Accept`
  header says, and only the HTML responses need a framing policy. Separate routes make both
  facts visible in the route type and the OpenAPI document.
  Date: 2026-12-16

- Decision: The served form shows every question on one page and uses no script to show or
  hide a question.
  Rationale: The core already drops an answer to a question that the path skips, so the
  result is correct without one. A conditional question is never marked required in the
  browser, and the server decides.
  Date: 2026-12-16

- Decision (provisional): A plain post with no key gets a key derived from the instrument,
  the revision, the normalized answers and the UTC hour.
  Rationale: A static page with no script cannot make a random key, and a double click or a
  reload must not create two responses. The cost is that two visitors who send identical
  answers in the same hour are recorded once. That is negligible for a form that asks for a
  name or an address and wrong for a form with only closed questions, so the guide tells
  owners of such forms to use the served form.
  Date: 2026-12-16

- Decision: Mondo echoes entered values only in the response to the request that carried
  them, escaped, and never shows a stored answer on the public endpoint.
  Rationale: A visitor must not have to type everything again after one mistake. Nothing a
  visitor stored can be read back by anyone through this endpoint.
  Date: 2026-12-16

- Decision: The form's style and script are inline and allowed by their hashes in the
  content security policy. No asset route is added.
  Rationale: Every route of the public process is a place for the limiter, the log table
  and the review to cover. Two constants do not justify one.
  Date: 2026-12-16

- Decision: The form's fixed wording is English and lives in one module.
  Rationale: Translation is excluded from this initiative. One module keeps it possible.
  Date: 2026-12-16


## Outcomes & Retrospective

Completed 2026-12-17. The public process serves each public form at
`GET /f/{instrumentId}/form` as a page with no outside resources, and accepts
`POST /f/{instrumentId}/form` from that page or, with plain posts on, from the
owner's own static form. Every acceptance criterion in Validation and Acceptance holds in
`mondo-server-form`, `mondo-server-public`, the `form` Hurl suite, `work-check.ts` and
`browser-check.ts`.

Browser checks, in Chrome for Testing 159.0.8154.6, headless, driven over the DevTools
protocol by `tests/api/browser-check.ts` (`run.TDmd3V/browser-check.json`):

- `embed.html` from the allowed origin shows the form. A wrong email gets the `422` page in
  the frame with the value kept and nothing counted. The corrected form is received and
  counted, with no policy message in the console.
- The same page from another origin leaves the frame empty. The console says: "Framing
  'http://127.0.0.1:59294/' violates the following Content Security Policy directive:
  "frame-ancestors http://localhost:60909". The request has been blocked."
- With proof of work at the default 16 bits, the submit button was usable 59 ms after
  navigation began, far under two seconds, so the default stays. The solved post was
  counted. Under `bun`, `work-check.ts` solved in 56 to 196 ms across runs.
- `static.html` from the allowed origin lands on the confirmation. From another origin it
  lands on "Not allowed". With the decoy filled it lands on the confirmation, and neither
  was counted. With a success URL it lands on `https://www.example.com/thanks`, answered
  inside the browser. Two posts were counted.
- `Storage.getCookies` returns no cookie for any host.

Screen-reader output was not checked. Keyboard navigation was not checked by hand. The
markup check is structural: each control has a label, and problems are linked with
`aria-describedby` and `aria-invalid`.

The browser check runs only when `MONDO_BROWSER` names a Chromium or Chrome binary, so
`just check` stays free of a browser dependency. Friction:
[FRIC-10](../friction-log/10-the-conformance-runner-drops-its-caller-s-environment-in-two-places.md).

Revision 2026-12-16. Made the displayed consent revision mandatory, separated
automation from field validation and reconciled native form submission with the
public header policy.


## Context and Orientation

The repository root is the working directory for every command. This plan is the fourth
child of
[`docs/masterplans/2-serve-landing-pages-public-instruments-behind-an-abuse-resistant-endpoint.md`](../masterplans/2-serve-landing-pages-public-instruments-behind-an-abuse-resistant-endpoint.md)
and starts only when
[`docs/plans/10-bound-public-intake-with-limits-and-a-built-in-automation-check.md`](10-bound-public-intake-with-limits-and-a-built-in-automation-check.md)
is Complete. No form-encoded write path may exist before the checks that plan builds.

Mondo is a Haskell service on the Keiro runtime. Its packages are `mondo-core` (domain),
`mondo-api` (route types, which must not depend on `warp` or `servant-server`),
`mondo-server` (HTTP), `mondo-workers`, `mondo-migrations` and `mondo-client`.

What exists when this plan starts, and what this plan uses of it:

- The executable `mondo-public`, built from the internal library
  `mondo-server:public-endpoint` (source directory `mondo-server/public`, modules under
  `Mondo.Public`). It serves `GET`, `POST` and `OPTIONS /f/{instrumentId}` in JSON.
- Its middleware, in order: request log, response headers (`Cache-Control: no-store`,
  `X-Content-Type-Options: nosniff`, `Referrer-Policy: no-referrer`, `Vary: Origin`, and no
  `Set-Cookie`), rejection formatting, body limit, rate limiter, then the routes. The
  limiter answers `429` before any instrument is looked up.
- `Mondo.Response.Visitor` in `mondo-core`. `readPublicForm` returns a `PublicForm`: the
  instrument, the current revision, the validated definition, the retention days and the
  owner's `PublicAccess` settings. `submitVisitorResponse` validates the answers in one
  step, drops an answer to a question that the path skips, and creates one submitted
  response, once per key, within the instrument's daily cap.
- `Mondo.Instrument.Definition`: a `Definition` has a consent text and questions. A
  `Question` has an identifier, a prompt, a required flag, an optional condition, and an
  `AnswerDomain`: yes or no, single choice, multiple choice, scale, number range, date
  range, free text, or formatted text (email address, URL or telephone number).
- `Mondo.Response.Answer`: an `Answer` is a boolean, an option key, a set of option keys, a
  scale level, a number, a date or text. An `AnswerProblem` holds a question identifier and
  a code such as `answer_required`, `answer_wrong_kind`, `answer_out_of_bounds`,
  `answer_unknown_option` or `answer_bad_format`, and never the answer.
- `Mondo.Public.FormToken.issueToken` and `Mondo.Public.Automation.checkSubmission`. The
  second is a pure function from the settings, the time, the form and a `Presented` value
  (encoding, revision, token, decoy value, work, `Origin`, optional key) to a verdict.
  It can pass with a key, defer key derivation for plain HTML, drop or refuse. A drop is answered exactly like an acceptance. Proof of work
  is a decimal counter such that the SHA-256 digest of the token, a colon and the counter
  begins with a set number of zero bits.
- `PublicAccess` fields this plan reads: `allowedOrigins`, `plainPost`, `proofOfWork` and
  `successUrl`. The success URL was validated when the owner set it: absolute, `https`, and
  under one of the allowed origins.
- `Mondo.Public.Counters`, which counts each request by outcome, and the Hurl suites
  `public` and `intake`, run by `scripts/http-conformance`.

The service contract is [`docs/initial-spec.md`](../initial-spec.md). Section 10 governs
this plan: Mondo serves the form for embedding from the origins the owner allows, and
accepts a plain HTML form post from a static page; both are validated, with an error for
each field. Sections 6 and 7 say the respondent sees the consent text, the identity policy
and the retention period before the first question. Terms:

- **Form-encoded** means the content type `application/x-www-form-urlencoded`, which a
  browser sends for an HTML form: a list of names and values.
- A **content security policy** is a response header that tells the browser what the
  document may load and run, and which pages may put it in a frame (`frame-ancestors`).
- A **plain post** is a submission from the owner's own HTML form, with no token.
- **Escaping** means writing text into HTML so that the browser shows it as text and never
  reads it as markup.

Decisions that bind this plan:

- [Validate answers against the pinned revision](../adr/14-validate-answers-against-the-pinned-revision.md),
  with the one-step rule for skipped questions added by
  [`docs/plans/8-accept-one-visitor-submission-as-one-response-on-a-public-instrument.md`](8-accept-one-visitor-submission-as-one-response-on-a-public-instrument.md).
- [Freeze reviewed revisions and question domains](../adr/10-freeze-reviewed-revisions-and-question-domains.md).
  An owner can publish again while open. A static copy must state its displayed revision.
- [Proposed visitor retry rule](../adr/18-prevent-visitor-replays-after-removal.md).
  All key sources use the same core receipt handling.
- The public boundary ADR and the automation check ADR written by the two previous plans.

No ADR and no standard indexed by Mori covers pages rendered on the server, and no sibling
project uses an HTML library. This plan is the first use in this family of services and
records its choice in an ADR. The browser rules that do exist are in
`mori://shinzui/keiro-runtime-patterns/docs/inspection-hosting-and-browser-access`. Route
conventions are in `mori://shinzui/haskell-jitsurei/docs/api-servant-routes`. Resolve each
with `mori path <uri>`.

User-level rules that apply: use `mori` to locate dependency sources, never search `/` or
`/nix/store`, write cross-repository references as `mori://` URIs, use Conventional Commits,
commit on the current branch, and stop a process only by the PID you saved when you started
it.


## Plan of Work

**Milestone 1: decoding a form body, proved against the renderer.** Add
`Mondo.Public.FormBody` to the `public-endpoint` library. `decodeFormBody` is pure. It takes
a validated definition and the list of names and values. Split envelope parsing from
field conversion. Return per-question results so a bad number cannot hide a missing
required answer. Retain raw values in memory only for the served form's error page.

The reserved names are `mondo_token`, `mondo_revision`, `mondo_work`, `mondo_key` and the
decoy field `website`. Every other name must be the identifier of a question of the
revision. Question identifiers begin with `question_`, so the two sets cannot collide. A
name that is neither is the problem `unknown_field`. Count every pair, including repeats and reserved
names, against `public.fields` after the byte and rate checks and before lookup.
Reject repeated reserved fields and malformed encoding with 400. Keep the revision
mandatory for both paths.

A value that is empty after trimming is no answer. Otherwise each domain reads its value as
follows. Yes or no: `yes` or `no`. Single choice: an option key. Multiple choice: the name
repeated once per chosen option key. Scale: an integer. Number range: a decimal number.
Date range: a date as `YYYY-MM-DD`. Free text and formatted text: the text itself. A value
that cannot be read for its domain, and a repeated name for a domain that takes one value,
is the problem `answer_wrong_kind` for that question. Bounds, options and formats are left
to the core.

Add `Mondo.Public.Wording` with the fixed English text: the attribution statement, the
retention sentence, the labels of the yes and no choices, the submit button, the
confirmation, and one sentence for each problem code.

Choose the HTML library now. Prefer `blaze-html`. Confirm that it resolves under the index
state pinned in `cabal.project` with `nix develop -c cabal build --dry-run` after adding
it; if it does not, use `lucid2`. Add it to `public-endpoint` only. Add `Mondo.Public.Html`
with one function per control that renders a question, given an optional entered value and
an optional problem.

The early check: a property test that, for a generated question of each domain and a valid
answer, renders the control with that answer entered, reads back the name and value pairs a
browser would submit from the rendered markup, decodes them with `decodeFormBody`, and
gets the answer it started with.

**Milestone 2: the served form.** In `Mondo.Public.Api` add a content type `HTML` whose
media type is `text/html; charset=utf-8` and which renders a value that already holds the
bytes of a page. `mondo-api` gains no HTML library. Add
`GET /f/{instrumentId}/form`.

The handler calls `readPublicForm`, answers every refusal with one fixed "not available"
page and status `404`, issues a token, and renders the document: `lang="en"`, a generic
title that is not the instrument's title, the consent text, the attribution statement and
the retention period before the first question, then one labelled control per question in
authored order, then the hidden fields `mondo_token` and `mondo_revision`, the decoy field,
and the submit button. The form's `action` is the relative path of the same route and its
method is `post`.

The decoy field is a text input named `website`, with a label, kept off screen by a style
rule, with `tabindex="-1"`, `autocomplete="off"` and `aria-hidden="true"`. It is not an
input of type `hidden`.

Mark unconditional required questions visibly. Avoid requiring every checkbox in
a multiple-choice group. Use `novalidate` so the server can report all problems
together. Conditional requirements depend on the computed path.

Override the default referrer policy with `same-origin` on pages containing the form.
HTML responses carry `Content-Security-Policy` with `default-src 'none'`, `base-uri 'none'`,
`style-src` and `script-src` naming the SHA-256 hashes of the one inline style and the one
inline script, `form-action 'self'` followed by the origin of the success URL when one is
set, and `frame-ancestors` followed by the allowed origins, or `'none'` when there are
none. Send `X-Frame-Options: DENY` only in that last case. Compute the two hashes once at
startup from the constants.

Make the error path of the process answer with a fixed HTML page of the same status, in
place of a problem document, when the request path ends in `/form`. This covers the
limiter's `429`, the body limit's `413` and the `404`. The pages are constants, and the
`429` and `404` pages do not depend on the instrument.

Escaping: write every value that comes from a definition or a request through the
library's escaping text functions. Never pass such a value to a function that inserts raw
markup. Add a test with a definition whose prompt, option labels and consent text contain
`<script>`, a double quote and `</textarea>`, and assert that the response contains no
element the definition did not ask for.

**Milestone 3: posting the served form.** Add `POST /f/{instrumentId}/form`, which takes
`application/x-www-form-urlencoded` as the raw list of names and values. Add
`public.base-url` (`MONDO_PUBLIC_BASE_URL`, required, an absolute URL) to
`Mondo.Public.Config`. A browser posting the served form sends the public endpoint's own
origin in `Origin`, inside a frame as well as outside one, so that origin counts as allowed
for this route.

After the shared byte, rate and field limits, the handler runs these steps.

1. Read the form. Map an unavailable form to the fixed 404 page and a dependency
   failure to 503. Require a single valid origin. A token-bearing post may use
   the endpoint's own origin. A plain post needs an explicitly allowed page origin
   and `plainPost` enabled. Use 400 for a missing plain-post token when plain
   posts are disabled on an otherwise allowed origin. Never infer the endpoint origin from request headers.
2. Extract the reserved fields and call `checkSubmission` before interpreting
   answers. A drop gets exactly the success response in step 5. Missing required
   credentials or a missing revision gets 400. Send disallowed origins to the fixed
   403 page.
3. Check that the revision matches the form and, for a served post, the token.
   On an expired token or changed revision, return 409. Re-read current authority
   before rendering a fresh served form with a new token, the current consent and
   a resubmission notice. Retain entered values only for an unchanged revision.
4. Convert fields and combine conversion failures with `normalizeSubmission` problems
   for asked questions. Suppress duplicate required errors for invalid values.
   Ignore skipped values, including malformed ones. On failure return 422 with
   the original token, escaped entered values and problems linked to their controls
   with `aria-describedby`. Use the plain error page below for static submissions.
   On success pass the checked access snapshot and key to `submitVisitorResponse`.
   Handle a changed or unavailable form as above, a conflict with a fixed 409 page,
   and a full cap with 429 and the JSON route's retry delay.
5. On acceptance or drop, return 303 to the validated `successUrl` if configured
   and still allowed. Otherwise return the same 200 confirmation page. A request
   cannot choose the target. Record exactly one outcome through `Mondo.Public.Counters`
   and add the form template to the public request log.

Add the inline script. When the form carries a proof-of-work requirement, it starts the
search when the page loads, writes the counter into `mondo_work`, and holds the submit
button until it is done. Without the requirement it does nothing. A `noscript` element says
that the form needs scripts when proof of work is required. Keep the search function in a
file of its own under `mondo-server/public/assets/` so that a test can load it, and embed
that file's text into the page at compile time. Measure the time to solve at the default
difficulty and record it in Outcomes; if it exceeds two seconds in a current desktop
browser, lower the default in the settings and say so in the Decision Log.

**Milestone 4: plain posts from a static page.** The same `POST` route accepts a body with
no `mondo_token`. `checkSubmission` already passes it only when the instrument has plain
posts on and the `Origin` header names an allowed origin; this plan supplies the key. Use a valid
`mondo_key` as an explicit key and reject an invalid one. For `DeriveAfterValidation`
pass the derived-key tag to the core. Extend its deferred key handling to frame
the canonical normalized answers, instrument, acknowledged revision and UTC
hour before computing the keyed digest.
Never store or log an unkeyed digest of an answer.

A plain post is never answered with Mondo's form, because the visitor did not come from it.
On acceptance or a drop it is answered as in step 5. On invalid answers it gets an error
page with status `422` that lists each failing question by its prompt with the sentence for
its problem, shows no entered value, and asks the visitor to go back. Require `mondo_revision` even on a static page. Return 409
on a stale revision and instruct the visitor to reload the page. Never silently
acknowledge a newer consent text. The guide must show how to update the displayed
consent, attribution, retention and hidden revision together. Configure the hosting
page to send its origin on cross-origin POST, for example with `strict-origin`.

**Milestone 5: conformance and the record.** Add `tests/api/form.hurl`, declared as the
suite `form`. Hurl can assert on HTML with XPath, so the suite reads the token from the
served form and posts it. Add `tests/api/pages/embed.html`, a page that frames the served
form, and `tests/api/pages/static.html`, a page with its own form, for the browser checks.
Add a script `tests/api/work-check.ts`, run with `bun`, that loads the search function,
solves a token fetched from the running process and posts it after the minimum
fill time. Check an actual acceptance in the owner's results. A 200 alone cannot
distinguish it from a drop. Run this check in `tests/api/run-instruments` and
supply `MONDO_PUBLIC_BASE_URL` for every public process the runner starts.

Add a section to `README.md` on putting a form on a page: the frame snippet, the static
form snippet with the field names, what plain posts give up, and the answer domains with
the control each needs. Write the ADR for HTML rendering and the embedding policy. Update
section 10 of `docs/initial-spec.md`, and regenerate `docs/openapi-public.json`.


## Concrete Steps

```bash
nix develop -c cabal build --dry-run mondo-server:public-endpoint
nix develop -c cabal test mondo-server:mondo-server-public
nix develop -c just openapi
nix develop -c ./scripts/http-conformance
nix develop -c just check
```

Fetching the form by hand:

```bash
curl -si "http://127.0.0.1:8081/f/$INSTRUMENT/form" | sed -n '1,12p'
```

```text
HTTP/1.1 200 OK
Content-Type: text/html; charset=utf-8
Cache-Control: no-store
X-Content-Type-Options: nosniff
Referrer-Policy: same-origin
Content-Security-Policy: default-src 'none'; base-uri 'none'; style-src 'sha256-…'; script-src 'sha256-…'; form-action 'self'; frame-ancestors https://www.example.com
```

Embedding it in the owner's page:

```html
<iframe src="https://forms.example.com/f/instrument_01…/form" title="Sign up" width="100%" height="640"></iframe>
```

A static form that posts to Mondo, for an instrument with plain posts on:

```html
<form method="post" action="https://forms.example.com/f/instrument_01…/form">
  <p>We use these details to contact you about the waitlist.</p>
  <p>The form owner reads this attributed submission. Retention is 30 days.</p>
  <input type="hidden" name="mondo_revision" value="3">
  <label>Name <input name="question_01…" required></label>
  <label>Work email <input name="question_01…" type="email" required></label>
  <label class="off-screen">Website <input name="website" tabindex="-1" autocomplete="off"></label>
  <button>Send</button>
</form>
```

Replace the sample revision, text, identifiers and retention with those of a
published fixture. Use a development instance for the browser checks, allowing
`http://localhost:8090` on that instrument. Start the static server from the repository root.

```bash
python3 -m http.server 8090 --bind 127.0.0.1 --directory tests/api/pages & echo $! > .artifacts/pages.pid
```

Open `http://localhost:8090/embed.html` and `http://localhost:8090/static.html`, perform the
checks listed under Validation and Acceptance, then stop the server with
`kill "$(cat .artifacts/pages.pid)"`.

Commit after each milestone with a Conventional Commit message and these trailers:

```text
MasterPlan: docs/masterplans/2-serve-landing-pages-public-instruments-behind-an-abuse-resistant-endpoint.md
ExecPlan: docs/plans/11-serve-the-embeddable-html-form-and-accept-plain-form-posts.md
Intention: intention_01ma06vyhjeg8b0wqk3erey3n1
```


## Validation and Acceptance

The plan is accepted when `nix develop -c just check` exits zero, which includes the
conformance run, and these hold.

The served form, in the `form` suite:

- `GET /f/{instrumentId}/form` returns `text/html`. The consent text, the attribution
  statement and the retention period come before the first control. The instrument's title
  appears nowhere. There is one control per question, a `mondo_token`, a `mondo_revision`
  and a `website` field.
- The policy header lists exactly the allowed origins in `frame-ancestors`. For an
  instrument with none it says `'none'` and `X-Frame-Options: DENY` is present.
- A definition with `<script>alert(1)</script>` in a prompt produces a page with no
  `script` element other than the form's own.
- Posting the form after the minimum fill time, with valid values, returns the confirmation
  page, and the owner's results count one more response.
- The same post again returns the confirmation page and creates nothing.
- Posting with a required question empty and text in a number field returns `422` with the
  form: both messages are present beside their questions, the other entered values are in
  their controls, and a value containing `"><script>` comes back escaped.
- A value for a question that the path skips is accepted and not stored.
- Posting sooner than the minimum fill time, or with `website` filled, returns the same
  confirmation page and creates nothing.
- Posting with a token older than the maximum returns the form with a new token, the
  entered values and the reload sentence for the same revision. After a revision
  change the form shows fresh consent and no prior values. Explicit resubmission
  after the minimum fill time is accepted.
- With a success URL set, an accepted post returns `303` to exactly that URL. A query
  parameter cannot change the target. Unexpected body fields such as `next`,
  `redirect` and `successUrl` get 422 and no redirect.
- An unknown instrument, a draft, a closed one and one with public access off return the
  same `404` page for `GET` and `POST`.
- A client over its rate gets the `429` page, the same for an instrument that exists and
  one that does not.
- `tests/api/work-check.ts` solves the proof of work with the form's own function and is
  accepted. A counter verified to fail is dropped. Assert the owner count is unchanged.

Plain posts:

- With plain posts on, a form-encoded post with `Origin` set to an allowed origin and no
  token is accepted. The identical post again in the same hour creates nothing. A post
  with other answers creates a second response.
- With plain posts off, the same post gets the `400` page and creates nothing.
- With plain posts on and `Origin` absent, `null` or another origin, nothing is created.
- Invalid answers return the error page with status `422`, naming each failing question by
  its prompt and showing no submitted value.
- Omit the displayed revision and expect 400. Publish a new revision, post the
  stale copy and expect 409. Neither creates a receipt, response or fact.
- An unknown field returns `422` with a generic unknown-field message.
  Never reflect an arbitrary field name.

Browser checks, recorded in Outcomes with the browser and its version:

- `embed.html` served from an allowed origin shows the form in its frame. The same page
  from an origin that is not allowed shows an empty frame, and the browser's console names
  the `frame-ancestors` rule.
- The form submits from inside the frame with the public origin and no policy violation.
  Verify an actual result, including a successful retry after correcting a 422.
- With proof of work required, the submit button becomes usable within two seconds
  at the default difficulty. Ensure the minimum fill time has elapsed before submitting.
- `static.html` posts and lands on the confirmation page or the success URL. Verify that a
  blocked or dropped request never counted as an acceptance.
- The browser's storage inspector shows no cookie for the public endpoint's host.

The early interaction check is Milestone 1's round trip between the renderer and the
decoder.


## Idempotence and Recovery

This plan adds no table and no migration. Every step can be repeated. The routes it adds
can be removed without touching stored data, since a response created through them is the
same as one created through the JSON route. If the chosen HTML library does not resolve
under the pinned index state, switch to the alternative before writing any page, and record
it. Stop the static page server by its saved PID.


## Interfaces and Dependencies

Prerequisite:
[`docs/plans/10-bound-public-intake-with-limits-and-a-built-in-automation-check.md`](10-bound-public-intake-with-limits-and-a-built-in-automation-check.md)
is Complete. New library: `blaze-html`, or `lucid2` if the first does not resolve, in
`mondo-server:public-endpoint` only. `http-api-data`, which decodes form bodies, already
comes with `servant`; name it as a direct dependency where it is imported.

What exists after this plan:

- The routes `GET` and `POST /f/{instrumentId}/form` in `Mondo.Public.Api`, with the
  content type `HTML`, described in `docs/openapi-public.json`.
- `Mondo.Public.FormBody.decodeFormBody`, `Mondo.Public.Html` and `Mondo.Public.Wording`.
- The setting `public.base-url`.
- The reserved field names `mondo_token`, `mondo_revision`, `mondo_work`, `mondo_key` and
  `website`, which are part of the public contract from here on.
- The suite `form`, the two test pages, and the embedding guide in `README.md`.

No later plan of this initiative depends on this one. The initiative's acceptance of
scenario 3 of `docs/initial-spec.md` section 15 does.
