---
type: Architecture Decision Record
title: Render the public form as HTML and let only allowed origins frame it
description: The public process serves each public instrument as an HTML page with fixed wording localized per instrument, with a content security policy that lets only the owner's allowed origins frame it, and accepts form-encoded posts of that page or, with plain posts on, of the owner's own static form.
docId: ADR-25
status: Accepted
date: 2026-12-17
generated:
  by: codex-cli/gpt-6.2-sol
  at: 2026-12-20T03:45:40Z
originatingPlan: docs/plans/11-serve-the-embeddable-html-form-and-accept-plain-form-posts.md
---

# Render the public form as HTML and let only allowed origins frame it

## Context

A landing page should take answers with no build step: frame a page Mondo
serves, or post the owner's own HTML form. The JSON route
([ADR-20](20-accept-a-visitor-response-as-one-command-without-an-invitation.md))
needs a page's script. The page must show the consent, attribution and
retention of the revision it accepts. It must never run a script or leak a
value the visitor did not write, and only pages the owner allowed
([ADR-19](19-store-public-access-on-the-instrument.md)) may hold it.

## Decision

`GET /f/{instrumentId}/form` is an HTML page rendered on the server with
`blaze-html`, with fixed wording in the instrument's locale, the owner's
consent text, one control per question, a hidden token and revision,
a decoy field and two inline scripts. One updates the visible questions as
answers change. The other runs the solver when proof of work is enabled.
Every value is escaped, and the instrument's title is never shown. There is
no template language or styling hook. The page loads nothing.

Each page carries `Content-Security-Policy: default-src 'none'; base-uri 'none'`,
with the inline style and each inline script allowed by its exact hash. `form-action` allows
`'self'`, plus the success page's origin when the owner set one, and
`frame-ancestors` lists the allowed origins, or `'none'` when the list is
empty. The form page sends `Referrer-Policy: same-origin`, so the browser
posts it with the endpoint's own `Origin`. Error and limit pages are fixed
pages that name no form. They send `frame-ancestors *` and `X-Frame-Options`
is not set, so a page that frames a form shows the refusal rather than a
browser error.

`POST /f/{instrumentId}/form` reads `application/x-www-form-urlencoded`.
Fields named `mondo_` are the envelope, `website` is the decoy, and every
other field must name a question. A post must carry an `Origin`: the
endpoint's own, set by `public.base-url`, or one the owner allows. A post
without a token is a plain post. It is accepted only when the owner turned
plain posts on and the origin is allowed, and its key is `mondo_key` or a
digest of the normalized answers and the hour. Admission, the automation
check and the daily cap
([ADR-23](23-check-public-submissions-for-automation-without-a-third-party.md),
[ADR-24](24-cap-a-public-instruments-daily-intake-and-announce-the-full-cap.md))
are shared with the JSON route.

Answers come back as pages:

- An acceptance, or a discarded submission, gets `303` to the owner's success
  page when set. Otherwise it gets the confirmation with `200`. The request
  fields and query cannot choose the target.
- Invalid answers to the served form get `422` and the form again, with a
  message beside each failing question and the entered values.
- A token past its age, forged, or for a changed revision gets `409` and the
  current form with a new token.
- A static page gets the failing questions by prompt and never an entered
  value. A field that names no question gets a generic message and is never
  echoed.

## Consequences

A static form is a copy of one revision. Its owner must update the displayed
consent, attribution, retention and hidden revision together; a stale copy is
refused with `409`. Plain posts give up the token's minimum fill time and
single use. The receipt window is their only replay protection, so they are
off by default.

The form script follows the revision's conditions
([ADR-29](29-mirror-the-response-path-in-the-served-form-s-script.md)).
Without scripts, every question is visible and the form explains when
proof of work requires JavaScript. A revision can mark sections, which the
script pages through in one form post. Without scripts the sections appear
together on one page
([ADR-30](30-group-a-revision-s-questions-into-sections-and-page-through-them-in-the-browser.md)).

The page cannot be restyled. The owner chooses the fixed wording's language
through public access. Uniform refusal pages use the process's language
([ADR-31](31-select-form-wording-by-instrument-and-fixed-pages-by-process.md)).

Every browser in use sends `Origin` on a form post. A post without one is
refused as not from a page Mondo or the owner serves, so a script that wants
to post must name an allowed origin.

## Evidence

`mondo-server-form` round-trips 2,000 generated answer sets through the
rendered controls and a model browser. `mondo-server-public` covers every
outcome of both posts, the headers of each page, and that the rate page is
the same for any form. The `form` Hurl suite posts the served page with its
own token. `tests/api/work-check.ts` solves the proof of work with the page's
own script. `tests/api/browser-check.ts` drives Chrome for Testing 159
through embedding, blocked framing, a corrected `422`, proof of work, static
posts and the success page, and finds no cookie.
