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

The standalone deployment serves invited people, agents and link holders with PostgreSQL.
The table includes the planned public endpoint and Kikan binding.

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

The standalone service supports attributed instruments, immutable question
revisions, fixed audiences and invitation links with one-time token disclosure.
Respondents acknowledge the pinned revision, save typed answers along
conditional paths and submit once.
Owners can read individual submissions, aggregate results and progress.
Respondents can withdraw, operators can erase, and workers apply retention and
deliver signed webhook facts. A separate process, `mondo-public`, serves public
instruments as JSON and as an embeddable HTML form. It applies rate and size
limits, form tokens, a built-in automation check and a daily cap, and owners can
discard visitor responses that get through. It has not passed its boundary review
and is not ready to expose. Confidential and anonymous policies, model-driven
paths and the Kikan binding remain planned. See the
[initial specification](docs/initial-spec.md) for the broader service contract
and the [roadmap](docs/roadmap.md) for what is left to build.

## Run locally

Enter `nix develop` and run `process-compose up` to start the development
PostgreSQL and apply the migrations. In another shell from the same development
environment, set `DATABASE_URL="$PG_CONNECTION_STRING"` and
`MONDO_RECEIPT_FINGERPRINT_KEY` to a separate persistent random secret of at
least 32 characters. Set `MONDO_API_TOKEN_FILE` to a mounted JSON array such as
`[{"sha256":"<hex SHA-256 of the bearer token>","subject":"person-1","kind":"person"}]`.
When rotating the fingerprint key, use `MONDO_RECEIPT_PREVIOUS_FINGERPRINT_KEYS`
to retain the previous keys, one per line, through the retry window.

To accept visitor submissions on public instruments, set
`MONDO_VISITOR_LOOKUP_KEY` to another persistent random secret of at least 32
bytes, shared by every process that accepts visitor writes. Without it every
visitor write is refused. Keep it unchanged through the receipt window: a
retry finds its receipt only under the same secret. The default daily cap for
public access is `MONDO_LIMIT_PUBLIC_DAILY_CAP` (1000), and an owner may raise
it to at most `MONDO_LIMIT_PUBLIC_DAILY_CAP_MAXIMUM` (100000).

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
When upgrading, stop the server and worker, apply migrations, then run
`mondo-server adopt-projections` with the migration role before restarting the
runtime processes. Adoption reconciles the projection catalog and rebuilds
derived views when required.

To deliver facts, configure `MONDO_WEBHOOK_URL` and mount a separate signing key
at `webhook-signing-key` in the worker's `--secrets-dir`. The worker sends
`Mondo-Event-Id` and `Mondo-Signature` with each request. The signature is
`sha256=` followed by the hex HMAC-SHA256 of the exact request body.
Receivers can deduplicate retries by event ID. Example bodies are in
[the contract fixtures](tests/contracts).

### Private cancellation feedback

Publish an open, attributed questionnaire with consent text and retention
settings. The cancellation service can select one questionnaire for trial
members and another for paying members using the membership type at the time of
cancellation. Within each questionnaire, authored conditions control follow-up
questions. Store the chosen instrument, an opaque cancellation reference, a
stable idempotency key, and any absolute dates with the cancellation before
issuing. Use a different reference for each cancellation you want to collect.

As the authorized owner, send `POST /instruments/{instrumentId}/link-invitations`
with the bearer token, the stored `Idempotency-Key`, and a JSON body.

```json
{"recipientReference":"cancel_B42"}
```

Set `expiresAt` to choose when the credential expires. Set `deadline` when
participation must also end at a fixed time after any replacement. The request
inherits the instrument deadline when omitted. With no explicit `expiresAt`,
Mondo uses the effective invitation deadline or `MONDO_LINK_DEFAULT_DAYS`
(30 days by default). The credential expiry must fall within
`MONDO_LINK_MAXIMUM_DAYS` (180 days by default). Draft activity must satisfy both
clocks.

On HTTP 201, build the email URL from the configured HTTPS origin and a newly
returned `link.token`. Configure the origin as the HTTPS scheme and host without
a trailing slash.

```javascript
const token = issued.link?.token;
const url = token ? configuredOrigin + "/link/form#" + token : null;
```

The Haskell client exposes the relative path through `invitationFormPath`.
Keep the first disclosed URL in a protected delivery queue and deduplicate email
by cancellation. Replaying the same issuance or issuing again for an existing
reference may return the invitation without a token. Send email only with a
usable URL. If the first credential was lost before delivery, an owner can
replace a link for an eligible non-voluntary invitation through
`POST /invitations/{invitationId}/links`. Replacement invalidates the previous
credential. Surface other delivery failures to the sender.

Expose `GET /link/form`, `GET /link/invitation`, `GET` and `POST /link/response`,
`PUT /link/response/answers`, and `POST /link/response/submit` on the configured
HTTPS origin. Serve these routes from `mondo-server` and keep the owner and
operator routes behind their existing access controls. Disable email click
tracking, redirects, and header capture for these links. The URL fragment is a
credential. The browser needs JavaScript to remove it from the address bar and
send it in the `Mondo-Link` header.

The recipient sees consent, explicitly starts or resumes, and can review and
submit without signing in. A forwarded link allows its holder to act for the
recipient and see the selected questionnaire, whose prompts may reveal the
membership variant. Keep the cancellation reference in the sender’s records
and authorized owner reads. After submission, read `GET /responses/{responseId}`
or the instrument’s paged `/responses?revision=1` with the invitation’s pinned
revision. Match `recipientReference` to the cancellation. The response records
`respondentKind: "link-holder"` and a null subject. Existing retained attributed
submissions with a supplied reference expose it on those reads after upgrade.

### Public forms

`mondo-public` serves visitors on public instruments. Publish it on a hostname
of its own, apart from the authenticated API, so that no cookie or credential
for the API is ever sent to it. It reads no `Cookie` or `Authorization` header
and serves none of the authenticated routes.

Create a separate login role for it and apply
`psql --set=public_role=<role> --file=mondo-migrations/public-grants.sql` as
the database owner, again after every upgrade. The role can read no answer,
identity, invitation or removal table. The script confines it with row-level
security on the few tables a submission writes
([ADR-22](docs/adr/22-serve-visitors-from-a-separate-process-under-a-restricted-role.md)).
The process never writes the projection catalog: start it only after
`mondo-server` has started, or `mondo-server adopt-projections` has run,
against the same database. It refuses to start while migrations are pending,
the registered catalog differs from its own, or the response views need
replay.

Give it only `DATABASE_URL` for that role, `MONDO_RECEIPT_FINGERPRINT_KEY` (and
`MONDO_RECEIPT_PREVIOUS_FINGERPRINT_KEYS` while rotating),
`MONDO_VISITOR_LOOKUP_KEY` and `MONDO_PUBLIC_FORM_TOKEN_KEY`, which it
requires, and the telemetry variables. It needs no API token, removal login or
webhook secret. It listens on `MONDO_PUBLIC_HTTP_PORT` (8081), buffers at most
`MONDO_PUBLIC_REQUEST_BYTES` (65536) of a body and accepts at most
`MONDO_PUBLIC_FIELD_LIMIT` (200) answer entries.

Its other settings, with their defaults:

| Variable | Default | Meaning |
| --- | --- | --- |
| `MONDO_PUBLIC_HTTP_HOST` | every interface | The address to listen on, such as the proxy's private network, so that no client reaches the port past the proxy. |
| `MONDO_PUBLIC_TRUSTED_PROXIES` | empty | Comma-separated networks of the reverse proxies in front of it. `X-Forwarded-For` is then read from the right: trusted proxies are passed over, and the first other address is the client. Nothing to its left is read. A hop that is not an address puts the request in one shared bucket. A value that does not parse stops startup. |
| `MONDO_PUBLIC_RATE_CLIENT_SUBMISSIONS_PER_MINUTE` | 6 | Submissions one client may send in a minute. |
| `MONDO_PUBLIC_RATE_CLIENT_READS_PER_MINUTE` | 60 | Form reads and preflights one client may send in a minute. |
| `MONDO_PUBLIC_RATE_GLOBAL_SUBMISSIONS_PER_SECOND` | 20 | Target submissions per second across all clients. The target applies to one process in local mode and to the fleet with sharing enabled. |
| `MONDO_PUBLIC_RATE_TRACKED_CLIENTS` | 100000 | Client and network buckets held in memory. New keys at capacity share overflow buckets by scope and request class. |
| `MONDO_PUBLIC_RATE_EXCHANGE` | `none` | Use `postgres` to share admitted usage with other public replicas through their database. |
| `MONDO_PUBLIC_RATE_EXCHANGE_SECONDS` | 2 | Seconds between exchange rounds, from 1 to 30. |
| `MONDO_PUBLIC_RATE_EXCHANGE_ENTRIES` | 20000 | Maximum bucket entries per publication, from 100 to 100000. |
| `MONDO_PUBLIC_FORM_TOKEN_KEY` | required | At least 32 bytes; signs the token issued with each form read. |
| `MONDO_PUBLIC_PREVIOUS_FORM_TOKEN_KEYS` | none | Previous token keys, one per line, still accepted while rotating. |
| `MONDO_PUBLIC_FORM_TOKEN_MINIMUM_SECONDS` | 2 | A submission sent sooner after its form read is discarded. |
| `MONDO_PUBLIC_FORM_TOKEN_MAXIMUM_SECONDS` | 7200 | A token older than this is refused as `form_expired`. It must be shorter than the receipt window, `MONDO_RECEIPT_HOURS`, so that no token outlives its receipt. |
| `MONDO_PUBLIC_PROOF_OF_WORK_BITS` | 16 | From 8 to 24; the work a form asks for when the owner turns proof of work on. |
| `MONDO_PUBLIC_LOCALE` | `en` | Language of the public process’s uniform HTML refusals. Supported tags are `en` and `ja`. |
| `MONDO_PUBLIC_BASE_URL` | required | The absolute URL visitors reach the process at, such as `https://forms.example.com`. A post of the served form names its origin in `Origin`. |

Behind a reverse proxy, set `MONDO_PUBLIC_TRUSTED_PROXIES` and
`MONDO_PUBLIC_HTTP_HOST`. With the list empty, the proxy is the only client the
process sees, and every visitor shares one rate budget. A client over its rate
is answered `429 rate_limited` with `Retry-After`, the same for every
instrument. An IPv4 address is one client, and so is an IPv6 /64. The /64s of
one /48 also share a budget of four clients, so one site cannot take a fresh
budget for each of its networks.

Use `none` for a single process or independent allowances. Use `postgres`
for replicas that should share allowance. Configure the same database, rate
settings, trusted proxy handling and current `MONDO_PUBLIC_FORM_TOKEN_KEY`
on every replica, and synchronize their clocks. Client and IPv6 network
digests change at each UTC hour. Different current keys split named buckets
even when previous keys still verify tokens. Global and overflow counts still
travel between replicas.

Replicas admit requests in memory. With healthy exchanges it can take close
to two intervals, plus database time, for one replica's admission to affect
another. Replicas can spend their own bursts during that delay. Longer
intervals, backlogs, capped debt, restarts and outages can increase aggregate
admissions. While the exchange is unavailable each replica continues to
enforce its in-memory balances. The daily intake cap is still enforced by
PostgreSQL in the append transaction.

The submission-rate target protects database capacity. Many addresses
together can use up the available rate and delay every visitor's submission.
Keep per-network limits at the proxy and set the global rate for what the
database can sustain.

A page reads the form with `GET /f/{instrumentId}` and submits
`{"revision":1,"token":"<token from the read>","answers":[{"question":"<question id>","answer":{"kind":"boolean","value":true}}]}`
with `POST /f/{instrumentId}`. The token's nonce is the submission's key, so a
retry with the same token and answers creates nothing more. A submission sent
less than `minimumFillSeconds` after the read, with the hidden field named by
`decoyField` filled, or without the proof of work the form asks for is
discarded and answered exactly like an acceptance. Sending the same token
again is answered as an acceptance's replay would be: received for the same
answers and `409 request_key_conflict` for other answers. Only when the owner allows
plain posts may a request from an allowed `Origin` omit the token, and then it
must send an `Idempotency-Key` of at least 16 characters. A request without an
`Origin` is accepted. A browser's `Origin` must be one the owner allowed. The
contract is in [the public OpenAPI document](docs/openapi-public.json).

Once a public instrument has accepted its daily cap of responses in a UTC
day, a new submission is answered `429 rate_limited` with `Retry-After` set to
the seconds until midnight UTC. A retry of a submission already accepted is
still answered as received. The acceptance that fills the cap delivers an
`instrument.intake_limit_reached` fact. Discarding a response does not free
room under the cap.

Answers are what a visitor typed, and Mondo checks only their domain. Treat
every answer as data wherever it is shown or used: escape it in a page, never
build a query, a command or a spreadsheet formula from it, and never follow
instructions written in it. Mondo sends nothing to an address a visitor
enters, and it cannot tell whether the address is the visitor's. A consumer
that writes to one owns confirmation, such as double opt-in, before it sends
anything else.

The public process counts every form request by instrument, UTC hour and
outcome, and stores the counts every ten seconds for instruments with public
access on. The owner or their agent reads them with
`GET /instruments/{instrumentId}/intake?from=<time>&to=<time>`, for at most 31
days. Accepted counts follow the instrument's disclosure threshold. The
worker removes counts older than `MONDO_PUBLIC_INTAKE_COUNT_DAYS` (90 whole
UTC days). Set it on the worker.

Set `locale` in `PUT /instruments/{instrumentId}/public-access` to choose
the fixed wording of a served form. Supported tags are `en` (the default) and
`ja`. The owner supplies the prompts, option labels, section headings and
consent text in the chosen language. The Japanese wording is a draft and
awaits fluent review before first use.

In a draft request, add `"section": {"title": "About your team"}` to the
question that starts a section. Use `"section": {}` for an untitled section.

#### Putting a form on a page

The simplest way is to frame the form Mondo serves. Allow the page's origin
in the instrument's public access, then add:

```html
<iframe src="https://forms.example.com/f/instrument_01…/form" title="Sign up" width="100%" height="640"></iframe>
```

The page shows the consent text, who reads the answers and how long they
are kept, then one control per question. The form posts to the same address
with its own token. As visitors change answers, the form hides questions
their answers skip and marks required follow-ups as they appear. Without
JavaScript, all questions are visible and the server drops skipped answers.
When proof of work is required, the form explains why JavaScript is needed
and keeps Send disabled. If the revision has multiple sections, the form
shows one at a time and skips sections with no asked questions. Next checks
for required answers on that page. The visitor submits once from the last
page. Without scripts, all sections appear in order. The browser sends the
endpoint's origin, which `MONDO_PUBLIC_BASE_URL` names. Its content security policy lets only the
allowed origins frame it; anywhere else the frame stays empty and the
browser's console names `frame-ancestors`. Wrong answers come back in the
frame with a message beside each question and the answers kept. An accepted
form shows a confirmation, or goes to the owner's success page when one is
set. The page sets no cookie and loads nothing, and its look cannot be
changed ([ADR-25](docs/adr/25-render-the-public-form-as-html-and-let-only-allowed-origins-frame-it.md)).

A page can instead post its own form when the owner turns plain posts on
for the page's origin:

```html
<meta name="referrer" content="strict-origin">
<form method="post" action="https://forms.example.com/f/instrument_01…/form">
  <p>We use these details to contact you about the waitlist.</p>
  <p>Your answers are attributed to this submission and read by the owner of this form. They are not linked to an account.</p>
  <p>Your answers are kept for 30 days after you send them, then deleted.</p>
  <input type="hidden" name="mondo_revision" value="3">
  <label>Name <input name="question_01…" required></label>
  <label>Work email <input name="question_01…" type="email" required></label>
  <label class="off-screen" aria-hidden="true">Leave this field empty <input name="website" tabindex="-1" autocomplete="off"></label>
  <button>Send</button>
</form>
```

Each answer's field is named by its question id. `mondo_revision` is the
revision whose consent the page shows, and it is required. When the owner
publishes a new revision, the copy is refused with `409` until its consent,
attribution, retention and hidden revision are updated together. `website`
is a decoy: a post with it filled is discarded and answered as received.
`mondo_key`, from 16 to 128 characters, makes retries of one submission
create one response. It must differ for every visitor, so only a page
rendered on a server for each view can send it; a key written into a static
page would make every later visitor a retry of the first. Without it, identical answers within the same hour
count once. The browser must send the page's origin, so do not set
`no-referrer` on the page. A field that names no question, a missing or
unexpected `Origin`, and a post when plain posts are off are refused. An
error page names the failing questions by prompt and shows no entered value.
Plain posts give up the minimum fill time, the single-use token and proof
of work, so keep them off unless the page cannot frame the form.

Each answer domain takes these values:

| Domain | Control | Value |
| --- | --- | --- |
| Yes or no | two radio buttons | `yes` or `no` |
| Single choice | radio buttons | the option's key |
| Multiple choice | checkboxes with one name | an option's key, once per selected option |
| Scale of up to 11 points | radio buttons | the point, such as `4` |
| Larger scale | a text input with `inputmode="numeric"` | an integer in range |
| Number | a text input with `inputmode="decimal"` | a decimal number, such as `12.5` |
| Date | `<input type="date">` | `YYYY-MM-DD` |
| Free text | `<textarea>` | the text; line breaks are kept |
| Email, URL, telephone | `type="email"`, `"url"` or `"tel"` | the text |

An empty value is no answer. Values other than free text are trimmed.

### Removal

Create a separate login role for hard deletion and apply
`psql --set=removal_role=<role> --file=mondo-migrations/removal-grants.sql`
as the database owner. Set `MONDO_REMOVAL_DATABASE_URL` only in the worker,
pointing to that role on the same database as `DATABASE_URL`. The removal
login enables physical cleanup and retention processing.

Set `"operator": true` on the API token used to call `POST /operator/erasures`,
and on no other. An operator token can also discard visitor responses on every
instrument.
Supply an `Idempotency-Key` and either a subject such as
`{"kind":"person","subject":"person-1"}` or a link holder's
`{"invitationId":"<invitation id>"}`, or one visitor response's
`{"responseId":"<response id>"}` for a visitor who asks. Poll `GET /operator/removals/{removalId}`
until it reports `complete`. A job reports `waiting_on_lease` while a history
lease delays hard deletion. A request with no remaining target returns
`{"removed":0}`. Erasure preserves instruments the person owned or drafted.

#### Discarding spam from a public form

The owner of a public instrument can discard visitor responses that got
past the intake checks, with a person's token or the token of an agent that
acts for the owner; the operator can do the same on any instrument. The
removal audit records only the role: `owner`, `owner-agent` or `operator`.
Responses from invitations cannot be discarded.

1. Find the window. The intake report,
   `GET /instruments/{instrumentId}/intake?from=<time>&to=<time>`, shows
   the hours with unusual admissions, and the submission times in
   `GET /instruments/{instrumentId}/responses` narrow them down.
2. Preview it:
   `GET /instruments/{instrumentId}/visitor-responses/discards/preview?submittedFrom=<time>&submittedTo=<time>`
   answers `{"count":n}`. The window starts at `submittedFrom`, ends before
   `submittedTo`, and must end no later than now. Write `+` in an offset as
   `%2B`.
3. Discard it: `POST /instruments/{instrumentId}/visitor-responses/discards`
   with an `Idempotency-Key` and
   `{"submittedFrom":"<time>","submittedTo":"<time>","expectedCount":n}`.
   The answer is `202 {"removalId":"…","count":n}`, and the responses
   leave results at once. A different count in the window answers
   `409 discard_count_changed`; preview again. A window over
   `limits.discard-responses` (`MONDO_LIMIT_DISCARD_RESPONSES`, 10,000 by
   default) answers `422 discard_too_large`. An empty window answers
   `200 {"count":0}`.
4. Poll `GET /instruments/{instrumentId}/visitor-responses/discards/{removalId}`
   until it reports `complete`.

One response goes with
`POST /instruments/{instrumentId}/visitor-responses/{responseId}/discard`
and an `Idempotency-Key`. A discard cannot be undone. It publishes no fact,
withholds any submission fact not yet delivered, and does not free room
under the day's cap. A fact consumer that stored a response reference must
treat `404 response_not_found` for it as removal.

A respondent can withdraw using `POST /my/invitations/{invitationId}/response/withdraw`
or `POST /link/response/withdraw` with the applicable credential and an
`Idempotency-Key`. Withdrawal hides the response at commit. A configured
webhook has up to 60 seconds to deliver the answer-free notice, and operator
erasure takes priority. The worker resumes pending jobs after a restart.
Removal applies to the active database. Backups, write-ahead logs and data
already delivered to receivers follow the operator's and receiver's
retention policies.

Run `nix develop -c just check` for the workspace checks, including the HTTP
acceptance suites on an isolated PostgreSQL cluster. Run `nix develop -c just
http-conformance` to rerun those suites alone.

The need, the services that do not cover it, and the decision to build Mondo as an independent
project are recorded in `mori://shinzui/kikan/okf/research/concepts/RES-8`. Kikan describes
Mondo composed into the platform in five use cases,
`mori://shinzui/kikan/okf/use-cases/concepts/UC-51` to
`mori://shinzui/kikan/okf/use-cases/concepts/UC-55`.
