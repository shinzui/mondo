// Private browser assertions must report fixed messages, including when a
// DevTools exception contains the URL fragment or a value from a control.
import { existsSync, readFileSync } from "node:fs";
import { join } from "node:path";

type BrowserMessage = { method?: string; params?: any; sessionId?: string };
type OwnerCall = (method: string, path: string, body?: unknown, key?: string) => Promise<any>;
type Question = { id?: string; prompt: string; domain: object; required: boolean; rule?: object };
type Options = {
  devtools: {
    send(method: string, params?: object, sessionId?: string): Promise<any>;
    on(listener: (message: BrowserMessage) => void): void;
  };
  evaluate(session: string, expression: string): Promise<any>;
  createFixture(name: string, questions: Question[], consent: string, call: OwnerCall): Promise<{ id: string; ids: string[] }>;
  privateSessions: Set<string>;
  base: string;
  publicUrl: string;
  evidence: string;
  allowed: string;
};

class PrivateAssertion extends Error {}

const check = (condition: unknown, label: string) => {
  if (!condition) throw new PrivateAssertion(label);
};
const literal = JSON.stringify;
const path = "/link/form";
const previewPath = "/link/invitation";
const responsePath = "/link/response";
const answersPath = responsePath + "/answers";
const submitPath = responsePath + "/submit";
const unavailable = "This invitation is unavailable";
const decimal = "0.1234567890123456789";
const scale = "9007199254740993";

async function poll<T>(probe: () => Promise<T>, label: string, ms = 10_000): Promise<NonNullable<T>> {
  const deadline = Date.now() + ms;
  do {
    try {
      const value = await probe();
      if (value) return value;
    } catch {}
    await Bun.sleep(50);
  } while (Date.now() < deadline);
  throw new PrivateAssertion(label);
}

function exactDecimal(text: string): string {
  const [coefficient, exponent = "0"] = text.toLowerCase().split("e");
  const [whole, fraction = ""] = coefficient.split(".");
  return `${BigInt(whole + fraction)}e${Number(exponent) - fraction.length}`.replace(/(\d+?)(0+)e(-?\d+)$/, (_, digits, zeros, power) => `${digits}e${Number(power) + zeros.length}`);
}

export async function invitationCases({ devtools, evaluate, createFixture, privateSessions, base, publicUrl, evidence, allowed }: Options) {
  const owner = process.env.MONDO_OWNER_TOKEN;
  const requestPaths = new Set([previewPath, responsePath, answersPath, submitPath]);
  const formUrl = base + path;
  const sensitive = new Set<string>();
  const contexts: string[] = [];
  const exchanges: { session: string; path: string; method: string; id: string; body?: string; key?: string; status?: number }[] = [];
  const outbound = new Set<string>();
  let networkOK = true;
  let dropSave: string | undefined;
  let dropped = 0;
  let tamperStart: { session: string; instrument: string } | undefined;
  let tampered = false;
  let frameRefused = false;
  let stage = "Create private browser fixtures";

  function recordSecret(text: string) {
    check(typeof text === "string" && text.length > 0, "Missing private fixture value");
    sensitive.add(text);
    return text;
  }

  async function rawOwner(method: string, path: string, body?: unknown, key?: string) {
    try {
      const reply = await fetch(base + path, {
        method, body: body === undefined ? undefined : JSON.stringify(body),
        headers: { Authorization: `Bearer ${owner}`, "Content-Type": "application/json", ...(key ? { "Idempotency-Key": key } : {}) },
      });
      if (reply.ok) return await reply.text();
    } catch {}
    throw new Error("Private owner API call failed");
  }
  const call: OwnerCall = async (...args) => {
    try {
      return JSON.parse(await rawOwner(...args));
    } catch {
      throw new Error("Private owner API call failed");
    }
  };

  async function privateTab(scripts = true) {
    const { browserContextId } = await devtools.send("Target.createBrowserContext");
    contexts.push(browserContextId);
    const { targetId } = await devtools.send("Target.createTarget", { url: "about:blank", browserContextId });
    const { sessionId } = await devtools.send("Target.attachToTarget", { targetId, flatten: true });
    privateSessions.add(sessionId);
    for (const method of ["Page.enable", "Runtime.enable", "Network.enable", "Log.enable"]) await devtools.send(method, {}, sessionId);
    if (!scripts) await devtools.send("Emulation.setScriptExecutionDisabled", { value: true }, sessionId);
    return sessionId as string;
  }

  const text = (value: string) => `document.querySelector("main")?.innerText.includes(${literal(value)})`;
  const screen = (value: string) => `document.querySelector("main")?.dataset.screen === ${literal(value)}`;
  const wait = (tab: string, expression: string, label: string, ms?: number) =>
    poll(() => evaluate(tab, expression), label, ms);
  const onScreen = (tab: string, name: string, copy?: string) =>
    wait(tab, copy ? `${screen(name)} && ${text(copy)}` : screen(name), `Invitation did not reach ${name}`);

  async function open(tab: string, token: string, content: string, query = "") {
    await devtools.send("Page.navigate", { url: formUrl + query + "#" + token }, tab);
    await wait(tab, `document.readyState === "complete" && location.pathname === ${literal(path)} &&
      location.hash === "" && location.search === "" && ${text(content)}`, "Open invitation");
  }

  const press = (tab: string, label: string) => wait(tab,
    `(() => { const button = [...document.querySelectorAll("button")].find((button) =>
      !button.disabled && (button.textContent === ${literal(label)} || button.getAttribute("aria-label") === ${literal(label)}));
      if (!button) return false; button.click(); return true; })()`, "Invitation action unavailable");
  const select = (tab: string, value: string) => wait(tab, `(() => {
    const input = [...document.querySelectorAll("input")].find((input) => input.value === ${literal(value)});
    if (!input) return false; input.click(); return true; })()`, "Invitation option unavailable");
  const fill = (tab: string, value: string) => wait(tab, `(() => {
    const input = document.querySelector("input:not([type=radio],[type=checkbox]),textarea");
    if (!input) return false; input.value = ${literal(value)}; return input.value === ${literal(value)}; })()`, "Invitation field unavailable");
  const save = (tab: string) => press(tab, "Save and continue");
  const arm = (tab: string) => wait(tab, `document.querySelector("h1") === document.activeElement`, "Invitation did not focus its heading");
  const votes = (tab: string, value: "yes" | "no") => select(tab, value).then(() => save(tab));

  async function preview(token: string) {
    const reply = await fetch(base + previewPath, { headers: { "Mondo-Link": token } });
    check(reply.ok, "Invitation preview failed");
    const body = await reply.text();
    check([...sensitive].every((value) => !body.includes(value)), "Invitation preview exposed a private value");
    return JSON.parse(body);
  }

  async function issue(id: string, name: string, dates = {}) {
    const reference = recordSecret(`browser-cancellation-private-${name}`);
    const issue = () => call("POST", `/instruments/${id}/link-invitations`, { recipientReference: reference, ...dates }, `browser-cancel-${name}`);
    const issued = await issue();
    const token = recordSecret(issued.link?.token);
    const retry = await issue();
    check(!retry.link?.token && retry.invitation.invitationId === issued.invitation.invitationId, "Cancellation repeated delivery");
    return { issued, token, reference };
  }

  async function ownerSubmission(id: string, reference: string, parse = JSON.parse) {
    const rows = await poll(async () => {
      const raw = await rawOwner("GET", `/instruments/${id}/responses?revision=1`);
      const nodes = parse(raw).responses.edges.map((edge: any) => edge.node);
      return nodes.length ? nodes : null;
    }, "Invitation submission did not appear", 15_000);
    check(rows.length === 1, "Expected one owner-visible submission");
    const row = rows[0];
    const direct = parse(await rawOwner("GET", `/responses/${row.responseId}`));
    for (const result of [row, direct]) {
      check(result.instrumentId === id && result.recipientReference === reference &&
        result.subject === null && result.respondentKind === "link-holder" &&
        [1, "1"].includes(result.revision) && result.collectionMode === "form", "Owner submission attribution differed");
    }
    check(literal(direct.answers) === literal(row.answers), "Owner response answers differed between reads");
    return row;
  }

  const getResponse = async (entry: typeof exchanges[number]) => {
    const { body, base64Encoded } = await devtools.send("Network.getResponseBody", { requestId: entry.id }, entry.session);
    return JSON.parse(base64Encoded ? Buffer.from(body, "base64").toString() : body);
  };
  const latest = (tab: string, method: string, path: string) =>
    exchanges.findLast((entry) => entry.session === tab && entry.path === path && entry.method === method);

  devtools.on((message) => {
    const session = message.sessionId;
    if (!session || !privateSessions.has(session)) return;
    const params = message.params;
    if (message.method === "Network.requestWillBeSent") {
      const { request, requestId } = params;
      const url = new URL(request.url);
      const headers = new Map(Object.entries(request.headers).map(([name, value]) => [name.toLowerCase(), value]));
      const link = headers.get("mondo-link");
      const scoped = url.origin === base && requestPaths.has(url.pathname);
      if (url.protocol.startsWith("http")) outbound.add(url.origin + url.pathname);
      if (headers.has("authorization") || headers.has("cookie") ||
          [...sensitive].some((value) => request.url.includes(value) ||
            [...headers].some(([name, header]) => name !== "mondo-link" && String(header).includes(value))) ||
          (link !== undefined && (!scoped || typeof link !== "string" || !sensitive.has(link))) ||
          (scoped && (link === undefined || url.search || url.hash))) networkOK = false;
      exchanges.push({
        session, path: url.pathname, method: request.method, id: requestId, body: request.postData,
        key: headers.get("idempotency-key") as string | undefined,
      });
    }
    if (message.method === "Network.requestWillBeSentExtraInfo") {
      const names = Object.keys(params.headers).map((name) => name.toLowerCase());
      if (names.includes("authorization") || names.includes("cookie")) networkOK = false;
    }
    if (message.method === "Network.responseReceived") {
      const entry = exchanges.findLast((entry) => entry.id === params.requestId && entry.session === session);
      if (entry) entry.status = params.response.status;
    }
    if (message.method === "Log.entryAdded" && params.entry.text.includes("frame-ancestors")) frameRefused = true;
    if (message.method === "Fetch.requestPaused") {
      const { requestId, responseStatusCode, request } = params;
      if (tamperStart?.session === session && request.method === "POST" && responseStatusCode === undefined) {
        const body = { ...JSON.parse(request.postData), instrumentId: tamperStart.instrument, recipientReference: "ignored" };
        tamperStart = undefined;
        tampered = true;
        void devtools.send("Fetch.continueRequest", { requestId, postData: Buffer.from(literal(body)).toString("base64") }, session)
          .catch(() => { networkOK = false; });
        return;
      }
      const drop = session === dropSave && responseStatusCode === 200;
      if (drop) {
        dropSave = undefined;
        dropped++;
      }
      void devtools.send(drop ? "Fetch.failRequest" : "Fetch.continueResponse",
        drop ? { requestId, errorReason: "Failed" } : { requestId }, session).catch(() => { networkOK = false; });
    }
  });

  try {
    const trialPrompt = "Did you finish setup?";
    const paidPrompt = "Was price a factor?";
    const pricePrompt = "What price would have worked?";
    const trialConsent = "The trial team can read your feedback.";
    const paidConsent = "The membership team can read your feedback.";
    const yesNo = { kind: "yesNo" };
    const yes = (question: string) => ({ kind: "condition", when: { kind: "equals", question, value: true } });
    const priceGate = "question_01h455vb4pex5vsknk084sn020";
    const markup = "Feedback <script>window.fixtureMarkupExecuted = true</script>";
    const options = [{ key: "quality", label: "Quality" }, { key: "time", label: "Time" }, { key: "other", label: "Other" }];
    const marker = recordSecret("Private cancellation browser answer 1f75844");
    const email = recordSecret("private-browser-answer@example.net");
    const trial = await createFixture("private-trial", [{ prompt: trialPrompt, domain: yesNo, required: true }], trialConsent, call);
    const scaleDomain = { kind: "scale", low: 9007199254740990, high: 9007199254741000, lowLabel: "Low", highLabel: "High" };
    const paid = await createFixture("private-paid", [
      { id: priceGate, prompt: paidPrompt, domain: yesNo, required: true },
      { prompt: pricePrompt, domain: { kind: "number", low: 0, high: 1 }, required: true, rule: yes(priceGate) },
      { prompt: "Primary factor", domain: { kind: "singleChoice", options }, required: true },
      { prompt: "Other factors", domain: { kind: "multipleChoice", options, minSelected: 1, maxSelected: 2 }, required: true },
      { prompt: "Rating", domain: scaleDomain, required: true },
      { prompt: "Your cancellation date", domain: { kind: "date", low: "2026-01-01", high: "2026-12-31" }, required: true },
      { prompt: markup, domain: { kind: "text", maxLength: 100 }, required: true },
      { prompt: "Optional comment", domain: { kind: "text", maxLength: 100 }, required: false },
      { prompt: "Contact for a follow-up", domain: { kind: "formattedText", format: "email" }, required: true },
    ], paidConsent, call);
    const targets = new Map([["trial", trial.id], ["paid", paid.id]]);
    const cancellation = (type: string) => {
      const instrument = targets.get(type);
      return instrument ? issue(instrument, type) : undefined;
    };
    check(cancellation("unknown") === undefined, "Unknown membership type produced an invitation");
    const trialMail = (await cancellation("trial"))!;
    const paidMail = (await cancellation("paid"))!;
    await call("PUT", `/instruments/${trial.id}/draft`, {
      consentText: "Consent for revision two",
      questions: [{ id: trial.ids[0], prompt: "A later trial question", domain: yesNo, required: true }],
    }, "browser-private-trial-draft-next");
    await call("POST", `/instruments/${trial.id}/revisions`, { draftSequence: 2, expectedCurrentRevision: 1 }, "browser-private-trial-revise");

    stage = "Private shell and preview";
    const first = await privateTab();
    await open(first, trialMail.token, trialConsent, `?instrumentId=${paid.id}&recipientReference=ignored`);
    await arm(first);
    check((await preview(trialMail.token)).participation === "not_started", "Preview reserved a response");
    await open(first, paidMail.token, paidConsent);
    check(!await evaluate(first, text(trialConsent)), "Same-tab navigation kept old consent");
    await open(first, trialMail.token, trialConsent);
    check((await preview(trialMail.token)).participation === "not_started" &&
      (await preview(paidMail.token)).participation === "not_started", "Repeated preview reserved a response");
    const timeoutLabel = "Private wait timeout";
    const diagnostic = await wait(first, "false", timeoutLabel, 10).catch((error) => error.message);
    check(diagnostic === timeoutLabel, "Private wait reported extra diagnostic content");
    await devtools.send("Fetch.enable", { patterns: [{ urlPattern: base + responsePath, requestStage: "Request" }] }, first);
    tamperStart = { session: first, instrument: paid.id };
    const cookie = await devtools.send("Network.setCookie", { name: "invitation-cookie-fixture", value: "present", url: base, httpOnly: true }, first);
    check(cookie.success, "Could not seed the private cookie fixture");
    await press(first, "Start");
    await onScreen(first, "question", trialPrompt);
    check(tampered, "Start fixture did not send the attempted reassignment");
    await devtools.send("Network.deleteCookies", { name: "invitation-cookie-fixture", url: base }, first);
    await devtools.send("Fetch.disable", {}, first);
    check(!await evaluate(first, text(paidPrompt)), "Trial form contained a paid question");
    await votes(first, "yes");
    await onScreen(first, "review");
    await press(first, "Submit");
    await onScreen(first, "submitted");
    await open(first, trialMail.token, "Response submitted");
    check((await ownerSubmission(trial.id, trialMail.reference)).answers[trial.ids[0]].value === true, "Trial answer differed");
    check(exchanges.filter((entry) => entry.session === first && entry.method === "POST" && entry.path === responsePath).length === 1,
      "Submitted link opened an editable response");

    stage = "Paid draft and lost reply";
    await open(first, paidMail.token, paidConsent);
    await press(first, "Start");
    await onScreen(first, "question", paidPrompt);
    await votes(first, "yes");
    await onScreen(first, "question", pricePrompt);
    await devtools.send("Fetch.enable", { patterns: [{ urlPattern: base + answersPath, requestStage: "Response" }] }, first);
    dropSave = first;
    await fill(first, decimal);
    await save(first);
    await wait(first, text("The action could not be confirmed"), "Lost save did not offer retry");
    const lost = latest(first, "PUT", answersPath);
    await press(first, "Retry");
    await onScreen(first, "question", "Primary factor");
    const replay = latest(first, "PUT", answersPath);
    check(dropped === 1 && lost && replay && lost.id !== replay.id && lost.key === replay.key && lost.body === replay.body &&
      (await getResponse(replay)).saveCount === 2, "Lost save was not replayed exactly once");
    await devtools.send("Fetch.disable", {}, first);

    stage = "Resume and concurrent branch edits";
    const second = await privateTab();
    await open(second, paidMail.token, paidConsent);
    await press(second, "Resume");
    await onScreen(second, "question", "Primary factor");
    const resume = latest(second, "POST", responsePath);
    check(resume && JSON.parse(resume.body ?? "{}").acknowledgedRevision === 1, "Resume did not acknowledge the pinned revision");
    const resumed = await getResponse(resume!);
    check(resumed.responseId === (await getResponse(replay!)).responseId && resumed.saveCount === 2 &&
      resumed.questions.find((item: any) => item.questionId === paid.ids[1])?.answer.value === Number(decimal),
    "Resume did not recover the saved response");
    await press(second, "Review saved answers");
    await onScreen(second, "review", decimal);
    await press(second, `Edit: ${paidPrompt}`);
    await onScreen(second, "question", paidPrompt);
    await votes(second, "no");
    await onScreen(second, "question", "Primary factor");
    await select(first, "quality");
    await save(first);
    await onScreen(first, "question", "Your response changed in another tab");
    await press(first, "Review saved answers");
    await onScreen(first, "review");
    check(!await evaluate(first, text(pricePrompt)), "Cleared follow-up remained in review");
    await press(first, `Edit: ${paidPrompt}`);
    await votes(first, "yes");
    await onScreen(first, "question", pricePrompt);
    check(await evaluate(first, 'document.querySelector("input").value === ""'), "Reintroduced branch retained its answer");
    await fill(first, "1.2");
    await save(first);
    await wait(first, 'document.querySelector("[role=alert]") === document.activeElement && document.querySelector("input").value === "1.2"', "Validation did not preserve the answer or focus its error");
    check(latest(first, "PUT", answersPath)?.status === 422, "Out-of-range price did not reach server validation");
    await fill(first, decimal);
    await save(first);

    stage = "Complete typed answers and review";
    await onScreen(first, "question", "Primary factor");
    await select(first, "quality");
    await save(first);
    await onScreen(first, "question", "Other factors");
    await select(first, "time");
    await select(first, "other");
    await save(first);
    await onScreen(first, "question", "Rating");
    await fill(first, scale);
    await save(first);
    await onScreen(first, "question", "Your cancellation date");
    await fill(first, "2026-12-19");
    await save(first);
    await onScreen(first, "question", markup);
    check(await evaluate(first, 'document.querySelectorAll("main script").length === 0 && !window.fixtureMarkupExecuted'), "Markup rendered as code");
    await fill(first, marker);
    await save(first);
    await onScreen(first, "question", "Optional comment");
    await press(first, "Skip");
    await onScreen(first, "question", "Contact for a follow-up");
    await fill(first, email);
    await save(first);
    await onScreen(first, "review", decimal);
    check(await evaluate(first, `(async () => ${text(scale)} && ${text("Skipped")} && localStorage.length === 0 &&
      sessionStorage.length === 0 && (await indexedDB.databases()).length === 0 && (await caches.keys()).length === 0)()`), "Review lost precision or stored private state");
    await press(first, "Submit");
    await onScreen(first, "submitted");
    await select(second, "time");
    await save(second);
    await onScreen(second, "submitted");
    check(!await evaluate(second, 'document.querySelector("input,textarea,button")'), "Late edit left controls editable");
    const exact = (raw: string) => JSON.parse(raw, (_key, value, context) => typeof value === "number" ? context.source : value);
    const row = await ownerSubmission(paid.id, paidMail.reference, exact);
    const answers = paid.ids.map((id) => row.answers[id]);
    check(answers[0].value === true && exactDecimal(answers[1].value) === exactDecimal(decimal) &&
      answers[2].value === "quality" && answers[3].value.length === 2 &&
      answers[3].value.includes("time") && answers[3].value.includes("other") &&
      exactDecimal(answers[4].value) === exactDecimal(scale) &&
      answers[5].value === "2026-12-19" && answers[6].value === marker && !answers[7] &&
      answers[8].value === email && row.path.length === paid.ids.length && row.path.every((step: any, i: number) =>
        step.questionId === paid.ids[i] && step.asked), "Paid answers or path did not match the review");

    stage = "Unavailable links and browser navigation privacy";
    await devtools.send("Page.reload", {}, first);
    await onScreen(first, "unavailable");
    const invalid = await privateTab();
    await open(invalid, recordSecret("A".repeat(43)), unavailable);
    const unknown = await evaluate(invalid, "document.querySelector('main').innerText");
    await open(invalid, "malformed", unavailable);
    check(await evaluate(invalid, "document.querySelector('main').innerText") === unknown, "Unavailable pages differed");
    const closable = await createFixture("private-closure", [
      { prompt: "A question in the closing form", domain: yesNo, required: true },
    ], paidConsent, call);
    for (const mode of ["rotate", "revoke", "expire", "close"]) {
      const mail = await issue(mode === "close" ? closable.id : paid.id, mode, mode === "expire" ? { expiresAt: new Date(Date.now() + 4_000).toISOString() } : {});
      await open(invalid, mail.token, paidConsent);
      const invitation = `/invitations/${mail.issued.invitation.invitationId}`;
      if (mode === "rotate") recordSecret((await call("POST", invitation + "/links", {}, "browser-rotate-private")).link.token);
      if (mode === "revoke") await call("POST", invitation + "/revoke", undefined, "browser-revoke-private");
      if (mode === "close") await call("POST", `/instruments/${closable.id}/close`, {}, "browser-close-private");
      if (mode === "expire") {
        await poll(async () => (await fetch(base + previewPath, { headers: { "Mondo-Link": mail.token } })).status === 404,
          "Browser fixture link did not expire");
      }
      await press(invalid, "Start");
      await onScreen(invalid, "unavailable");
      check(await evaluate(invalid, "document.querySelector('main').innerText") === unknown, "Invalidated invitation showed a distinct refusal");
    }
    const scriptless = await privateTab(false);
    await devtools.send("Page.navigate", { url: formUrl + "#" + trialMail.token }, scriptless);
    await wait(scriptless, `document.readyState === "complete" && ${text("JavaScript is required")} && location.hash.length === 44`, "Script-free form did not explain its requirement");
    check(!exchanges.some((entry) => entry.session === scriptless && requestPaths.has(entry.path)), "Script-free form made an invitation API call");
    const scriptlessDiagnostic = await wait(scriptless, "false", timeoutLabel, 10).catch((error) => error.message);
    check(scriptlessDiagnostic === timeoutLabel, "Private wait exposed the uncleaned address");

    const back = await privateTab();
    const draft = await issue(paid.id, "back");
    await open(back, draft.token, paidConsent);
    await press(back, "Start");
    await onScreen(back, "question", paidPrompt);
    await devtools.send("Page.navigate", { url: "about:blank" }, back);
    await wait(back, 'location.href === "about:blank"', "Leave private form");
    const history = await devtools.send("Page.getNavigationHistory", {}, back);
    await devtools.send("Page.navigateToHistoryEntry", { entryId: history.entries[history.currentIndex - 1].id }, back);
    await onScreen(back, "unavailable");
    check(!await evaluate(back, text(paidPrompt)), "Back navigation revealed the prior form");

    const framed = await privateTab();
    await devtools.send("Page.navigate", { url: `${allowed}/embed.html?form=${encodeURIComponent(formUrl)}` }, framed);
    await wait(framed, 'document.readyState === "complete" && !!document.querySelector("iframe")', "Framed invitation navigation");
    await poll(async () => frameRefused, "Browser did not enforce the invitation framing policy");
    check((await fetch(publicUrl + path)).status === 404, "Visitor server served a private form");
    const allowedRequests = new Set([formUrl, ...[...requestPaths].map((path) => base + path), allowed + "/embed.html", allowed + "/favicon.ico"]);
    check(networkOK && [...outbound].every((request) => allowedRequests.has(request)), "Private browser sent an unexpected request or credential");
    await Bun.sleep(600);
    for (const file of ["server.log", "public.log", "worker.log", "postgres.log", "server.otlp", "worker.otlp", "webhook.jsonl", "suite.log", "lease.json"]) {
      const artifact = join(evidence, file);
      if (!existsSync(artifact)) continue;
      const data = readFileSync(artifact);
      check([...sensitive].every((value) => !data.includes(value)), "Private invitation data escaped into evidence");
    }
    return { cancellationSubmissions: 2, consentPreviews: true, exactAnswerTypes: 8, conflictRecovery: true, lostReplyRetries: dropped, privacy: true };
  } catch (error) {
    throw new Error(error instanceof PrivateAssertion ? `${stage}. ${error.message}` : stage);
  } finally {
    for (const browserContextId of contexts) {
      await devtools.send("Target.disposeBrowserContext", { browserContextId }).catch(() => {});
    }
  }
}
