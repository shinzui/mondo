---
type: Architecture Decision Record
title: Group a revision's questions into sections and page through them in the browser
description: Optional marks on questions freeze section boundaries and headings with the revision, and the browser pages through them using one whole-form submission.
docId: ADR-30
status: Accepted
date: 2026-12-20
generated:
  by: codex-cli/gpt-6.2-sol
  at: 2026-12-20T03:33:48Z
originatingPlan: docs/plans/17-group-questions-into-sections-and-page-through-them-in-the-served-form.md
---

# Group a revision's questions into sections and page through them in the browser

A question with a `section` object begins a section. The mark can carry a
heading and becomes immutable at publication with the rest of the definition.
The questions before the first mark make one untitled section. Existing
definitions without marks keep their encoding and show one untitled section.

The public HTML form renders all sections in question order. Its own script
uses the asked questions from [ADR-29](29-mirror-the-response-path-in-the-served-form-s-script.md)
to show one reachable section at a time. Next checks for a value in each
currently asked required question. The server applies the full validation
rules when the visitor sends the complete form. Paging never disables the
questions on other reachable pages, so those answers travel in the same
request. A form returned with field errors opens the first reachable page
that contains an error.

Consent and retention appear before the first question. With scripts off,
all sections and their headings appear on one page. Forms that require proof
of work retain the explanation and disabled Send button.

Full definition readers, including the public JSON form endpoint, receive the
marks. Section boundaries have no effect on response paths, answer
validation, results, or the invited response endpoint.
