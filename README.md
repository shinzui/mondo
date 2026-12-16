# Mondo (問答)

A service for asking typed questions of many respondents and keeping what they answer. One
service holds a readiness check put to a team, a retrospective, the form behind a landing page,
and a customer survey whose later questions depend on earlier answers.

Canonical identity: `mori://shinzui/mondo`.

Mondo is an independent project. Its core depends on no other service, and it joins the Kikan
platform (`mori://shinzui/kikan`) through a binding.

## What it does

- An **instrument** is the set of typed questions an author publishes to collect answers.
  We use the term in the sense of a data collection instrument. A landing page asking for
  an email address and a team survey both qualify. The word “questionnaire” fits the survey
  better than the signup form. The same instrument can be presented on a page, through the
  API or in a conversation.
- A **revision** is one published state of an instrument. Revisions never change, and every
  response stays tied to the revision it answered.
- An **invitation** asks one respondent to answer, usually by a deadline. A respondent is a
  signed-in person, an agent, a known person outside the organization who holds a link, or a
  visitor with no identity.
- A **response** is one respondent's answers, saved in part and submitted once.
- **Participation** starts when a respondent opens a response. Reading the invitation
  or its consent text alone leaves it unstarted. Progress combines who was invited with
  who started and who submitted.
- A **path** is the list of questions a respondent was actually asked. A condition on an
  earlier closed answer can skip a question. A decision program built on
  `mori://shinzui/shikumi` can choose the next question from a free-text answer. It selects
  among the questions the author wrote and cannot write one.
- An **identity policy** says whether answers are attributed, confidential, or anonymous. The
  respondent reads it before the first question, and it cannot change after the first answer.

The interface comes before the builder. Agents author instruments and answer them, so Mondo is
an API first. A web form is one way to answer, and a conversation with an agent is another.

## Alone and in Kikan

Mondo accepts a submission from a landing page with no other service running. Composed into
Kikan, the same instruments reach the organization's people and agents.

| Touchpoint | Mondo alone | With the Kikan binding |
|---|---|---|
| Who authors and who answers | API tokens, invitation links, public instruments | `mori://shinzui/shomei` identities and `mori://shinzui/meibo` principals |
| Who is asked | A list the caller supplies | Teams resolved from `mori://shinzui/meibo` |
| Who may read results | The instrument's owner | Relations in `mori://shinzui/kikan-en` |
| Delivering an invitation | The caller sends the link | A `mori://shinzui/kizashi` signal, with reminders |
| Facts published | A webhook or a topic | Activity in `mori://shinzui/kawa`, triggers in `mori://shinzui/shikigami` |
| Where results go next | The caller's own systems | `mori://shinzui/rei`, `mori://shinzui/keiei`, `mori://shinzui/jinmyaku` |

## What it leaves to others

Mondo owns instruments, invitations, and responses and nothing else. It delivers no
notifications, keeps no directory of people, decides no authorization beyond ownership of an
instrument, and holds no record of a customer beyond a reference. It is not a page builder.
A response says what someone answered. It does not say the answer is true, and it is not a
decision, an approval, or a measurement.

The [domain model](docs/initial-spec.md#3-domain-model) explains the three aggregates.
The [design decision](docs/adr/mondo-bounded-context.md) explains how progress is
derived and how removal can resume after an interruption.

## The name

問答 (mondō) is the Japanese word for an exchange of questions and answers. 問 means to ask and
答 means to answer. In Zen a mondō is a dialogue of question and answer between a teacher and a
student.

The two characters are the two things the service owns. 問 is the instrument, the questions
that were asked. 答 is the response, the answers that were given. The project writes the name
as Mondo, without the macron.

## Status

The six-package Haskell workspace can create attributed instruments, publish
question revisions, and open and close instruments. Owners can issue invitations
to a fixed audience or create one-time links for link holders. Subjects can list
and decline their invitations. The workers maintain query views, expire
outstanding invitations and deliver signed webhook facts. The
[initial specification](docs/initial-spec.md) describes the broader service contract.

## Run locally

Enter `nix develop` and run `process-compose up` to start the development
PostgreSQL and apply the migrations. In another shell from the same development
environment, set `DATABASE_URL="$PG_CONNECTION_STRING"` and
`MONDO_RECEIPT_FINGERPRINT_KEY` to a separate persistent random secret of at
least 32 characters. Set `MONDO_API_TOKEN_FILE` to a mounted JSON array such as
`[{"sha256":"<hex SHA-256 of the bearer token>","subject":"person-1","kind":"person"}]`.
When rotating the fingerprint key, use `MONDO_RECEIPT_PREVIOUS_FINGERPRINT_KEYS`
to retain the previous keys, one per line, through the retry window.

Run `cabal run mondo-worker` and `cabal run mondo-server` in separate shells
with the shared configuration. The server binds port 8080 by default. Send an
operator-provisioned bearer token, `Idempotency-Key`, and a JSON body such as
`{"title":"Workshop feedback","identityPolicy":"attributed"}` to
`POST /instruments`. Read the draft at `GET /instruments/{instrumentId}`.
The request and response contracts are in [OpenAPI](docs/openapi.json).

Issue a batch with `POST /instruments/{instrumentId}/invitations` and retry
the same audience and deadline with the same idempotency key to finish an
interrupted request. Link holders supply their credential in the `Mondo-Link`
header. Store the token from the first successful issue response for delivery
to its intended recipient. The default link lifetime without an invitation
deadline is 30 days and the maximum is 180 days. Configure these with
`MONDO_LINK_DEFAULT_DAYS` and `MONDO_LINK_MAXIMUM_DAYS`.

In a deployment, run the migrator as the database owner. Apply
`psql --set=runtime_role=<role> --file=mondo-migrations/runtime-grants.sql`
as the owner for the server and worker login role. Point the two runtime
executables at that role so published revisions remain insert-only.
When upgrading from the Instrument-draft bootstrap, stop the server and worker,
apply the new migrations, and run `mondo-server adopt-projections` with the
migration role before restarting them. Adoption reconciles the two existing
Instrument groups with the compatible table additions.

To deliver facts, configure `MONDO_WEBHOOK_URL` and mount a separate signing key
at `webhook-signing-key` in the worker's `--secrets-dir`. The worker sends
`Mondo-Event-Id` and `Mondo-Signature` with each request. The signature is
`sha256=` followed by the hex HMAC-SHA256 of the exact request body.
Receivers can deduplicate retries by event ID. Example bodies are in
[the contract fixtures](tests/contracts).

Run `nix develop -c just check` for the workspace checks, including the HTTP
acceptance suites on an isolated PostgreSQL cluster. Run `nix develop -c just
http-conformance` to rerun those suites alone.

The need, the services that do not cover it, and the decision to build Mondo as an independent
project are recorded in `mori://shinzui/kikan/okf/research/concepts/RES-8`. Kikan describes
Mondo composed into the platform in five use cases,
`mori://shinzui/kikan/okf/use-cases/concepts/UC-51` to
`mori://shinzui/kikan/okf/use-cases/concepts/UC-55`.
