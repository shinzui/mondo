---
type: Architecture Decision Record
title: Select form wording by instrument and fixed pages by process
description: An instrument's public access locale selects its fixed form wording, and uniform refusal pages use the process locale.
docId: ADR-31
status: Accepted
date: 2026-12-20
generated:
  by: codex-cli/gpt-6.2-sol
  at: 2026-12-20T03:45:40Z
originatingPlan: docs/plans/18-serve-the-form-s-fixed-wording-in-the-owner-s-chosen-language.md
---

# Select form wording by instrument and fixed pages by process

The owner stores an optional locale tag in the instrument's public access
settings. The initial supported tags are `en` and `ja`. English is the fixed
default for an omitted tag in the first public access codec. An unsupported
tag is a decoding error. A change to the locale can take effect without
publishing a revision.

The served form declares its language in HTML and sends its fixed wording to
the browser with the page. Each language supplies one complete compiled
record, including field errors and navigation. The instrument's locale also
selects the attribution statement in the public JSON form document. Problem
documents keep their existing text and codes. The owner's prompts, options,
headings, and consent text are used as supplied.

Pages for missing forms, request and rate limits, refused origins,
unreadable requests, a full daily cap, and store outages use the process
locale. Their HTML and headers reveal no instrument locale or existence.
The independent setting, `public.locale` (environment `MONDO_PUBLIC_LOCALE`),
defaults to English. Pages for the found form and its answers use the
instrument locale, including returned forms and confirmation.

Japanese wording requires review in rendered pages by a fluent reader
before a Japanese form serves visitors.
