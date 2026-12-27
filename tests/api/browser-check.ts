// The browser checks of the HTML form, driven through the Chrome DevTools
// Protocol against the running processes. tests/api/run-instruments runs it
// when MONDO_BROWSER names a Chromium or Chrome binary; the result goes to
// browser-check.json in the evidence directory given as the first argument.
//
// It serves tests/api/pages from two local origins, one allowed and one not,
// and checks that:
// - embed.html on the allowed origin shows the form in its frame, and on the
//   other origin the frame stays empty and the console names frame-ancestors;
// - the framed form answers a wrong answer with 422, and the corrected form
//   is received and counted;
// - with proof of work the submit button is usable within two seconds;
// - static.html posts with plain posts on and lands on the confirmation or
//   the owner's success page, while a post from another origin, and one with
//   the decoy filled, is never counted;
// - no cookie is set for any host.
import { mkdtempSync, readFileSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { invitationCases } from "./invitation-browser";

const evidence = process.argv[2] ?? ".";
const base = need("MONDO_BASE_URL");
const publicUrl = need("MONDO_PUBLIC_URL");
const owner = need("MONDO_OWNER_TOKEN");
const browserPath = need("MONDO_BROWSER");
const pages = join(import.meta.dir, "pages");

function need(name: string): string {
  const value = process.env[name];
  if (!value) throw new Error(`${name} is not set`);
  return value;
}

function check(condition: unknown, message: string): asserts condition {
  if (!condition) throw new Error(message);
}

const sleep = (ms: number) => new Promise((resolve) => setTimeout(resolve, ms));

// The owner's API ----------------------------------------------------------

async function ownerCall(method: string, path: string, body?: unknown, key?: string): Promise<any> {
  const response = await fetch(base + path, {
    method,
    headers: { Authorization: `Bearer ${owner}`, "Content-Type": "application/json", ...(key ? { "Idempotency-Key": key } : {}) },
    body: body === undefined ? undefined : JSON.stringify(body),
  });
  const text = await response.text();
  if (!response.ok) throw new Error(`${method} ${path}: ${response.status} ${text}`);
  return text ? JSON.parse(text) : null;
}

type DraftQuestion = { id?: string; prompt: string; domain: object; required: boolean; rule?: object; section?: { title?: string } };
const defaultQuestions: DraftQuestion[] = [
  { prompt: "Did you visit before?", domain: { kind: "yesNo" }, required: true },
  { prompt: "Your email", domain: { kind: "formattedText", format: "email" }, required: true },
];

async function createFixture(name: string, questions: DraftQuestion[], consentText: string, call = ownerCall) {
  const created = await call("POST", "/instruments", { title: `Browser ${name}`, identityPolicy: "attributed" }, `browser-${name}-create`);
  const id: string = created.instrumentId;
  await call("PUT", `/instruments/${id}/draft`, {
    consentText,
    questions,
  }, `browser-${name}-draft`);
  const revision = await call("POST", `/instruments/${id}/revisions`, { draftSequence: 1, expectedCurrentRevision: 0 }, `browser-${name}-publish`);
  await call("PUT", `/instruments/${id}/settings`, { voluntary: false, minimumGroupSize: 1, retentionDays: 30 }, `browser-${name}-settings`);
  await call("POST", `/instruments/${id}/open`, {}, `browser-${name}-open`);
  const ids: string[] = revision.definition.questions.map((question: { id: string }) => question.id);
  return { id, ids };
}

async function fixture(name: string, access: object, questions = defaultQuestions) {
  const { id, ids } = await createFixture(name, questions, "We use these details to contact you about the waitlist.");
  await setAccess(id, `browser-${name}-access`, access);
  return { id, visited: ids[0], email: ids[1] };
}

async function setAccess(id: string, key: string, access: object): Promise<void> {
  await ownerCall("PUT", `/instruments/${id}/public-access`, { enabled: true, ...access }, key);
}

async function responses(id: string) {
  const page = await ownerCall("GET", `/instruments/${id}/responses?revision=1`);
  return page.responses.edges.map((edge: { node: { responseId: string; path: { questionId: string; asked: boolean }[]; answers: Record<string, unknown> } }) => edge.node);
}

async function received(id: string): Promise<number> {
  return (await ownerCall("GET", `/instruments/${id}/progress`)).visitorSubmissions ?? 0;
}

// The pages, from two origins ----------------------------------------------

function pageServer() {
  return Bun.serve({
    hostname: "127.0.0.1",
    port: 0,
    fetch(request) {
      const name = new URL(request.url).pathname.slice(1);
      if (name !== "embed.html" && name !== "static.html") return new Response("Not found", { status: 404 });
      return new Response(readFileSync(join(pages, name)), { headers: { "Content-Type": "text/html; charset=utf-8" } });
    },
  });
}

const allowedServer = pageServer();
const otherServer = pageServer();
const allowed = `http://localhost:${allowedServer.port}`;
const other = `http://localhost:${otherServer.port}`;

// A small DevTools client ----------------------------------------------------

type Message = { id?: number; method?: string; params?: any; result?: any; error?: any; sessionId?: string };

class Devtools {
  private next = 0;
  private waiting = new Map<number, { resolve: (value: any) => void; reject: (error: Error) => void }>();
  private listeners: ((message: Message) => void)[] = [];
  private constructor(private socket: WebSocket) {
    socket.onmessage = (event) => {
      const message: Message = JSON.parse(String(event.data));
      if (message.id !== undefined) {
        const pending = this.waiting.get(message.id);
        this.waiting.delete(message.id);
        if (message.error) pending?.reject(new Error(JSON.stringify(message.error)));
        else pending?.resolve(message.result);
      } else for (const listener of this.listeners) listener(message);
    };
  }

  static connect(url: string): Promise<Devtools> {
    return new Promise((resolve, reject) => {
      const socket = new WebSocket(url);
      socket.onopen = () => resolve(new Devtools(socket));
      socket.onerror = () => reject(new Error(`Cannot connect to ${url}`));
    });
  }

  send(method: string, params: object = {}, sessionId?: string): Promise<any> {
    const id = ++this.next;
    this.socket.send(JSON.stringify({ id, method, params, ...(sessionId ? { sessionId } : {}) }));
    return new Promise((resolve, reject) => this.waiting.set(id, { resolve, reject }));
  }

  on(listener: (message: Message) => void): void {
    this.listeners.push(listener);
  }

  close(): void {
    this.socket.close();
  }
}

const profile = mkdtempSync(join(tmpdir(), "mondo-browser-"));
const browser = Bun.spawn([browserPath, "--headless=new", "--remote-debugging-port=0", `--user-data-dir=${profile}`, "--no-first-run", "--no-default-browser-check", "about:blank"], { stdout: "ignore", stderr: "ignore" });

let portFile = "";
for (let attempt = 0; attempt < 100 && !portFile; attempt++) {
  try {
    portFile = readFileSync(join(profile, "DevToolsActivePort"), "utf8");
  } catch {
    await sleep(100);
  }
}
check(portFile, "The browser did not open its DevTools port.");
const [devtoolsPort, devtoolsPath] = portFile.trim().split("\n");
const devtools = await Devtools.connect(`ws://127.0.0.1:${devtoolsPort}${devtoolsPath}`);

const version = (await devtools.send("Browser.getVersion")).product as string;
const consoleText: string[] = [];
const frames = new Map<string, { sessionId: string; url: string }>();
// The public process trusts the loopback proxy, so each tab and its frames
// name their own client, as a proxy would, and stay under the post rate.
const clients = new Map<string, string>();
let nextClient = 200;

const privateSessions = new Set<string>();

devtools.on((message) => {
  if (message.sessionId && privateSessions.has(message.sessionId)) return;
  if (message.method === "Log.entryAdded") consoleText.push(message.params.entry.text);
  if (message.method === "Runtime.consoleAPICalled") consoleText.push(message.params.args.map((arg: any) => arg.value ?? "").join(" "));
  if (message.method === "Runtime.exceptionThrown") consoleText.push(message.params.exceptionDetails.text);
  if (message.method === "Target.attachedToTarget" && message.params.targetInfo.type === "iframe") {
    const sessionId = message.params.sessionId;
    frames.set(message.params.targetInfo.targetId, { sessionId, url: message.params.targetInfo.url });
    for (const method of ["Runtime.enable", "Log.enable"]) devtools.send(method, {}, sessionId).catch(() => {});
    const client = clients.get(message.sessionId ?? "");
    if (client) {
      clients.set(sessionId, client);
      devtools.send("Network.setExtraHTTPHeaders", { headers: { "X-Forwarded-For": client } }, sessionId).catch(() => {});
    }
    devtools.send("Runtime.runIfWaitingForDebugger", {}, sessionId).catch(() => {});
  }
  if (message.method === "Fetch.requestPaused") {
    // The owner's success page is answered here, so nothing leaves the machine.
    devtools.send("Fetch.fulfillRequest", {
      requestId: message.params.requestId,
      responseCode: 200,
      responseHeaders: [{ name: "Content-Type", value: "text/html; charset=utf-8" }],
      body: Buffer.from("<!DOCTYPE html><title>Thanks</title><p>Owner's thank-you page.</p>").toString("base64"),
    }, message.sessionId).catch(() => {});
  }
});

async function openTab(): Promise<string> {
  const { targetId } = await devtools.send("Target.createTarget", { url: "about:blank" });
  const { sessionId } = await devtools.send("Target.attachToTarget", { targetId, flatten: true });
  for (const method of ["Page.enable", "Runtime.enable", "Log.enable", "Network.enable"]) await devtools.send(method, {}, sessionId);
  const client = `203.0.113.${nextClient++}`;
  clients.set(sessionId, client);
  await devtools.send("Network.setExtraHTTPHeaders", { headers: { "X-Forwarded-For": client } }, sessionId);
  await devtools.send("Target.setAutoAttach", { autoAttach: true, waitForDebuggerOnStart: false, flatten: true }, sessionId);
  await devtools.send("Fetch.enable", { patterns: [{ urlPattern: "https://www.example.com/*" }] }, sessionId);
  return sessionId;
}

async function evaluate(sessionId: string, expression: string): Promise<any> {
  const { result, exceptionDetails } = await devtools.send("Runtime.evaluate", { expression, awaitPromise: true, returnByValue: true }, sessionId);
  if (exceptionDetails) throw new Error(exceptionDetails.exception?.description ?? exceptionDetails.text);
  return result.value;
}

// Poll an expression until it is truthy, ignoring a document between loads.
async function until(sessionId: () => string | undefined | Promise<string | undefined>, expression: string, what: string, ms = 10_000): Promise<any> {
  const deadline = Date.now() + ms;
  while (Date.now() < deadline) {
    const session = await sessionId();
    if (session) {
      try {
        const value = await evaluate(session, expression);
        if (value) return value;
      } catch {}
    }
    await sleep(50);
  }
  const session = await sessionId();
  const where = session ? await evaluate(session, `location.href + " " + (document.body ? document.body.innerText : "")`).catch((error) => String(error)) : "no frame";
  throw new Error(`Timed out waiting for ${what}; the document is ${where}`);
}

async function navigate(sessionId: string, url: string): Promise<void> {
  await devtools.send("Page.navigate", { url }, sessionId);
  await until(() => sessionId, `document.readyState === "complete" && location.href === ${JSON.stringify(url)}`, `the page ${url}`);
}

// The newest frame whose document is at the given URL. A frame's URL when it
// attaches may still be blank, so each is asked where it is now.
const frameAt = (formUrl: string, exact = false) => async (): Promise<string | undefined> => {
  for (const frame of [...frames.values()].reverse()) {
    try {
      const href: string = await evaluate(frame.sessionId, "location.href");
      if (exact ? href === formUrl : href.startsWith(formUrl)) return frame.sessionId;
    } catch {}
  }
  return undefined;
};
const bodyText = `document.body ? document.body.innerText : ""`;
const results: Record<string, unknown> = { browser: version };

try {
  // The framed form, from the allowed origin.
  const framed = await fixture("framed", { allowedOrigins: [allowed] });
  const framedUrl = `${publicUrl}/f/${framed.id}/form`;
  const tab = await openTab();
  await navigate(tab, `${allowed}/embed.html?form=${encodeURIComponent(framedUrl)}`);
  const inFrame = frameAt(framedUrl);
  await until(inFrame, `document.querySelector("input[name=mondo_token]") !== null`, "the framed form");
  check((await evaluate((await inFrame())!, bodyText)).includes("We use these details"), "The framed form shows no consent.");
  await sleep(1100);
  const fill = (visited: string, email: string, value: string) =>
    `(() => { document.querySelector('input[name="${visited}"][value="yes"]').checked = true;
              document.querySelector('input[name="${email}"]').value = ${JSON.stringify(value)};
              document.querySelector('form button[type="submit"]').click(); return true; })()`;
  await evaluate((await inFrame())!, fill(framed.visited, framed.email, "not-an-address"));
  await until(inFrame, `document.body && document.body.innerText.includes("This answer is not in the expected format.")`, "the 422 page in the frame");
  check((await evaluate((await inFrame())!, `document.querySelector('input[name="${framed.email}"]').value`)) === "not-an-address", "The entered value was lost.");
  check((await received(framed.id)) === 0, "A wrong answer was counted.");
  await sleep(1100);
  await evaluate((await inFrame())!, `(() => { document.querySelector('input[name="${framed.email}"]').value = "framed@example.com"; document.querySelector('form button[type="submit"]').click(); return true; })()`);
  await until(inFrame, `document.body && document.body.innerText.includes("Your answers were received.")`, "the confirmation in the frame");
  check((await received(framed.id)) === 1, "The corrected framed form was not counted.");
  check(!consoleText.some((text) => /Content Security Policy|frame-ancestors|Refused/.test(text)), `A policy was violated: ${consoleText.join(" | ")}`);
  results.framed = "shown in the frame; 422 kept the entered value; the corrected form was received and counted; no policy violation";

  // The same page from another origin: an empty frame and frame-ancestors in
  // the console.
  const before = consoleText.length;
  const otherTab = await openTab();
  await navigate(otherTab, `${other}/embed.html?form=${encodeURIComponent(framedUrl)}`);
  await sleep(1500);
  const blockedMessages = consoleText.slice(before).filter((text) => text.includes("frame-ancestors"));
  check(blockedMessages.length > 0, `The console does not name frame-ancestors: ${consoleText.slice(before).join(" | ")}`);
  const otherFrame = await evaluate(otherTab, `(() => { try { return document.querySelector("iframe").contentDocument?.body?.innerText ?? "cross-origin"; } catch { return "cross-origin"; } })()`);
  const shown = await Promise.all(
    [...frames.values()].map((frame) => evaluate(frame.sessionId, bodyText).catch(() => "")),
  );
  check(!shown.some((text: string) => text.includes("We use these details")), `The form showed on an origin that is not allowed: ${JSON.stringify(shown)}`);
  results.blockedFrame = otherFrame;
  results.blocked = blockedMessages[0];

  // Proof of work in the frame.
  const working = await fixture("working", { allowedOrigins: [allowed], proofOfWork: true });
  const workingUrl = `${publicUrl}/f/${working.id}/form`;
  const workTab = await openTab();
  await navigate(workTab, `${allowed}/embed.html?form=${encodeURIComponent(workingUrl)}`);
  const inWorkFrame = frameAt(workingUrl);
  await until(inWorkFrame, `document.querySelector("form[data-work-bits]") !== null`, "the proof-of-work form");
  const usable = await evaluate((await inWorkFrame())!, `new Promise((resolve) => { const button = document.querySelector('form button[type="submit"]');
    const poll = () => button.disabled ? setTimeout(poll, 5) : resolve(Math.round(performance.now())); poll(); })`);
  const bits = await evaluate((await inWorkFrame())!, `document.querySelector("form").dataset.workBits`);
  check(usable < 2000, `The submit button took ${usable} ms.`);
  await sleep(1100);
  await evaluate((await inWorkFrame())!, fill(working.visited, working.email, "worked@example.com"));
  await until(inWorkFrame, `document.body && document.body.innerText.includes("Your answers were received.")`, "the confirmation after proof of work");
  check((await received(working.id)) === 1, "The solved form was not counted.");
  results.proofOfWork = `${bits} bits; the button was usable ${usable} ms after navigation began; the submission was counted`;

  // A static page's own form.
  const plain = await fixture("plain", { allowedOrigins: [allowed, "https://www.example.com"], plainPost: true });
  const staticPage = (origin: string) =>
    `${origin}/static.html?action=${encodeURIComponent(`${publicUrl}/f/${plain.id}/form`)}&revision=1&visited=${plain.visited}&email=${plain.email}`;
  const staticTab = await openTab();
  const postStatic = async (origin: string, email: string, decoy = false) => {
    await navigate(staticTab, staticPage(origin));
    await evaluate(staticTab, `(() => { document.getElementById("visited-yes").checked = true;
      document.getElementById("email").value = ${JSON.stringify(email)};
      ${decoy ? `document.querySelector('input[name="website"]').value = "https://spam.example";` : ""}
      document.querySelector("form button").click(); return true; })()`);
  };
  await postStatic(allowed, "static@example.com");
  await until(() => staticTab, `location.href.startsWith(${JSON.stringify(publicUrl)}) && document.body.innerText.includes("Your answers were received.")`, "the static confirmation");
  check((await received(plain.id)) === 1, "The static post was not counted.");
  await postStatic(other, "other-origin@example.com");
  await until(() => staticTab, `location.href.startsWith(${JSON.stringify(publicUrl)}) && document.body.innerText.includes("Not allowed")`, "the refusal of another origin");
  await postStatic(allowed, "decoy@example.com", true);
  await until(() => staticTab, `location.href.startsWith(${JSON.stringify(publicUrl)}) && document.body.innerText.includes("Your answers were received.")`, "the decoy's confirmation");
  check((await received(plain.id)) === 1, "A refused or discarded static post was counted.");
  await setAccess(plain.id, "browser-plain-success", { allowedOrigins: [allowed, "https://www.example.com"], plainPost: true, successUrl: "https://www.example.com/thanks" });
  await postStatic(allowed, "success@example.com");
  await until(() => staticTab, `location.href === "https://www.example.com/thanks"`, "the owner's success page");
  check((await received(plain.id)) === 2, "The post that reached the success page was not counted.");
  results.static = "confirmation from the allowed origin; Not allowed from another; the decoy confirmed and not counted; the success URL reached; two counted";

  const firstId = "question_01h455vb4pex5vsknk084sn020";
  const secondId = "question_01h455vb4pex5vsknk084sn021";
  const thirdId = "question_01h455vb4pex5vsknk084sn022";
  const whenYes = (question: string) => ({ kind: "condition", when: { kind: "equals", question, value: true } });
  const conditional = await fixture("conditional", {}, [
    { id: firstId, prompt: "Open the follow-ups?", domain: { kind: "yesNo" }, required: true },
    { id: secondId, prompt: "One more follow-up?", domain: { kind: "yesNo" }, required: true, rule: whenYes(firstId) },
    { id: thirdId, prompt: "What did you find?", domain: { kind: "text", maxLength: 200 }, required: true, rule: whenYes(secondId) },
  ]);
  const conditionalTab = await openTab();
  const conditionalUrl = `${publicUrl}/f/${conditional.id}/form`;
  const conditionalRequests: string[] = [];
  devtools.on((message) => {
    if (message.sessionId === conditionalTab && message.method === "Network.requestWillBeSent") {
      conditionalRequests.push(message.params.request.url);
    }
  });
  await navigate(conditionalTab, conditionalUrl);
  const choose = (id: string, value: string) => `document.querySelector('input[name="${id}"][value="${value}"]').click()`;
  const questionHidden = (id: string) => `document.querySelector('[data-question="${id}"]').hidden`;
  const control = (id: string) => `document.querySelector('[name="${id}"]')`;
  check(await evaluate(conditionalTab, `${questionHidden(secondId)} && ${questionHidden(thirdId)}`), "Conditional questions started visible.");
  await evaluate(conditionalTab, choose(firstId, "yes"));
  await evaluate(conditionalTab, choose(secondId, "yes"));
  await evaluate(conditionalTab, `${control(thirdId)}.value = "Saved follow-up"`);
  await evaluate(conditionalTab, choose(firstId, "no"));
  check(await evaluate(conditionalTab, `${questionHidden(secondId)} && ${questionHidden(thirdId)} && ${control(secondId)}.disabled && ${control(thirdId)}.disabled`), "The dependents were not hidden and disabled.");
  await evaluate(conditionalTab, choose(firstId, "yes"));
  check(await evaluate(conditionalTab, `!${questionHidden(secondId)} && !${questionHidden(thirdId)} && ${control(secondId)}.checked && ${control(thirdId)}.value === "Saved follow-up" && !document.querySelector('[data-question="${thirdId}"] .required').hidden`), "Both dependents and the required marker did not return in one update.");
  check(conditionalRequests.every((url) => url === conditionalUrl), `The form requested another resource: ${conditionalRequests.join(", ")}`);
  await evaluate(conditionalTab, choose(firstId, "no"));
  await sleep(1100);
  await evaluate(conditionalTab, `document.querySelector('form button[type="submit"]').click()`);
  await until(() => conditionalTab, `(${bodyText}).includes("Your answers were received.")`, "the conditional form confirmation");
  const conditionalResponses = await responses(conditional.id);
  check(conditionalResponses.length === 1 && (await received(conditional.id)) === 1, "The conditional form did not create exactly one response.");
  for (const skipped of [secondId, thirdId]) {
    check(conditionalResponses[0].path.some((step: { questionId: string; asked: boolean }) => step.questionId === skipped && !step.asked)
      && !(skipped in conditionalResponses[0].answers), "A skipped follow-up was stored.");
  }
  results.conditions = "two dependent answers restored together; skipped path and absent answers verified in one owner response; no external requests";

  const paged = await fixture("paged", {}, [
    { id: firstId, prompt: "Show the middle section?", domain: { kind: "yesNo" }, required: true, section: { title: "Start" } },
    { id: secondId, prompt: "Middle email", domain: { kind: "formattedText", format: "email" }, required: true, rule: whenYes(firstId), section: { title: "Middle" } },
    { id: thirdId, prompt: "Finish?", domain: { kind: "yesNo" }, required: true, section: { title: "Finish" } },
  ]);
  const pagedTab = await openTab();
  await navigate(pagedTab, `${publicUrl}/f/${paged.id}/form`);
  const pageState = `(() => {
    const shown = [...document.querySelectorAll("section.page")].filter((section) => !section.hidden);
    return [shown.map((section) => section.querySelector("h2").textContent).join(", "),
      document.querySelector(".progress").textContent, document.querySelector(".consent").hidden,
      document.querySelector('button[type="submit"]').hidden];
  })()`;
  async function expectPage(title: string, progress: string, hideConsent: boolean, hideSend: boolean) {
    const actual = await evaluate(pagedTab, pageState);
    const expected = [title, progress, hideConsent, hideSend];
    check(JSON.stringify(actual) === JSON.stringify(expected), `Page state: ${JSON.stringify(actual)}, expected ${JSON.stringify(expected)}`);
  }
  const click = (tabId: string, selector: string) =>
    evaluate(tabId, `document.querySelector(${JSON.stringify(selector)}).click()`);
  await expectPage("Start", "Page 1 of 2", false, true);
  await evaluate(pagedTab, choose(firstId, "no"));
  await click(pagedTab, ".next");
  await expectPage("Finish", "Page 2 of 2", true, false);
  await click(pagedTab, ".back");
  await expectPage("Start", "Page 1 of 2", false, true);
  await evaluate(pagedTab, choose(firstId, "yes"));
  await click(pagedTab, ".next");
  await expectPage("Middle", "Page 2 of 3", true, true);
  await click(pagedTab, ".next");
  await expectPage("Middle", "Page 2 of 3", true, true);
  check(await evaluate(pagedTab, `document.activeElement === ${control(secondId)} &&
    ${control(secondId)}.getAttribute("aria-invalid") === "true" &&
    document.querySelector('[data-question="${secondId}"] .problem').textContent === "This question needs an answer."`),
  "Next did not explain and focus the missing answer.");

  await evaluate(pagedTab, `${control(secondId)}.value = "not-an-email"; ${control(secondId)}.dispatchEvent(new Event("input", { bubbles: true }))`);
  await devtools.send("Input.dispatchKeyEvent", { type: "keyDown", key: "Enter", code: "Enter", windowsVirtualKeyCode: 13, text: "\r" }, pagedTab);
  await devtools.send("Input.dispatchKeyEvent", { type: "keyUp", key: "Enter", code: "Enter", windowsVirtualKeyCode: 13 }, pagedTab);
  await expectPage("Finish", "Page 3 of 3", true, false);
  check((await received(paged.id)) === 0, "Enter on the middle page submitted the form.");
  await evaluate(pagedTab, choose(thirdId, "yes"));
  await sleep(1100);
  await click(pagedTab, 'button[type="submit"]');
  await until(() => pagedTab, `(${bodyText}).includes("This answer is not in the expected format.")`, "the paged form's 422");
  await expectPage("Middle", "Page 2 of 3", true, true);
  check((await evaluate(pagedTab, `${control(secondId)}.value`)) === "not-an-email", "The invalid paged answer was lost.");
  await evaluate(pagedTab, `${control(secondId)}.value = "paged@example.com"`);
  await click(pagedTab, ".next");
  await expectPage("Finish", "Page 3 of 3", true, false);
  await sleep(1100);
  await click(pagedTab, 'button[type="submit"]');
  await until(() => pagedTab, `(${bodyText}).includes("Your answers were received.")`, "the paged form's confirmation");
  check((await received(paged.id)) === 1, "Paging did not produce exactly one response.");
  results.paging = "skipped an empty page in both directions; required control received focus; Enter advanced; 422 reopened the problem page; one response";

  const localized = await fixture("japanese", { locale: "ja" }, [
    { prompt: "以前に利用したことがありますか？", domain: { kind: "yesNo" }, required: true },
    { prompt: "メールアドレス", domain: { kind: "formattedText", format: "email" }, required: true },
  ]);
  const localizedTab = await openTab();
  await navigate(localizedTab, `${publicUrl}/f/${localized.id}/form`);
  check(await evaluate(localizedTab, `document.documentElement.lang === "ja" &&
      document.querySelector('button[type="submit"]').textContent === "送信"`), "The served form did not use Japanese wording.");
  await sleep(1100);
  await click(localizedTab, 'button[type="submit"]');
  await until(() => localizedTab, `(${bodyText}).includes("この質問には回答が必要です。")`, "the Japanese required-answer problem");
  await evaluate(localizedTab, choose(localized.visited, "yes"));
  await evaluate(localizedTab, `${control(localized.email)}.value = "japanese@example.com"`);
  await sleep(1100);
  await click(localizedTab, 'button[type="submit"]');
  await until(() => localizedTab, `(${bodyText}).includes("回答を受け付けました。")`, "the Japanese confirmation");
  check((await received(localized.id)) === 1, "The corrected Japanese form was not counted once.");
  results.japanese = "Japanese document, Send, required-answer error, and confirmation; one response";

  const combined = await fixture("japanese-paging", { locale: "ja" }, [
    { id: firstId, prompt: "詳しい質問に回答しますか？", domain: { kind: "yesNo" }, required: true, section: { title: "はじめに" } },
    { id: secondId, prompt: "詳しくお聞かせください。", domain: { kind: "text", maxLength: 200 }, required: true, rule: whenYes(firstId), section: { title: "詳細" } },
    { id: thirdId, prompt: "回答を送信しますか？", domain: { kind: "yesNo" }, required: true, section: { title: "確認" } },
  ]);
  const combinedUrl = `${publicUrl}/f/${combined.id}/form`;
  const combinedTab = await openTab();
  await navigate(combinedTab, combinedUrl);
  const keyField = `document.querySelector('input[name="mondo_token"]').value`;
  const scriptedToken = await evaluate(combinedTab, keyField);
  await evaluate(combinedTab, choose(firstId, "no"));
  check(await evaluate(combinedTab, `${questionHidden(secondId)} && document.querySelector(".next").textContent === "次へ"`),
    "The Japanese form did not skip the middle question or localize Next.");
  await click(combinedTab, ".next");
  check(await evaluate(combinedTab, `document.documentElement.lang === "ja" &&
      document.querySelector(".progress").textContent === "2ページ中2ページ目" &&
      document.querySelector(".back").textContent === "戻る" &&
      !document.querySelector('button[type="submit"]').hidden &&
      document.querySelector('button[type="submit"]').textContent === "送信"`), "The Japanese form did not show its last reachable page.");
  await evaluate(combinedTab, choose(thirdId, "yes"));
  await sleep(1100);
  await click(combinedTab, 'button[type="submit"]');
  await until(() => combinedTab, `(${bodyText}).includes("回答を受け付けました。")`, "the paged Japanese confirmation");
  check((await received(combined.id)) === 1, "The scripted Japanese form was not counted once.");

  const noScriptTab = await openTab();
  await devtools.send("Emulation.setScriptExecutionDisabled", { value: true }, noScriptTab);
  await navigate(noScriptTab, combinedUrl);
  check((await evaluate(noScriptTab, keyField)) !== scriptedToken, "The script-free form reused the prior token.");
  check(await evaluate(noScriptTab, `document.documentElement.lang === "ja" && typeof globalThis.mondoForm === "undefined" &&
      [...document.querySelectorAll(".page, .question")].length === 6 &&
      [...document.querySelectorAll(".page, .question")].every((element) => element.getClientRects().length > 0) &&
      [...document.querySelectorAll(".progress, .back, .next")].every((element) => element.hidden)`),
    "The script-free Japanese form did not show all sections and hide navigation.");
  await evaluate(noScriptTab, choose(firstId, "no"));
  await evaluate(noScriptTab, choose(thirdId, "yes"));
  await evaluate(noScriptTab, `${control(secondId)}.value = "Dropped script-free answer";`);
  check(await evaluate(noScriptTab, `new FormData(document.querySelector("form")).get(${JSON.stringify(secondId)}) === "Dropped script-free answer"`),
    "The script-free browser did not include its skipped answer in the post.");
  await sleep(1100);
  await click(noScriptTab, 'button[type="submit"]');
  await until(() => noScriptTab, `(${bodyText}).includes("回答を受け付けました。")`, "the script-free Japanese confirmation");
  const combinedResponses = await responses(combined.id);
  check((await received(combined.id)) === 2 && combinedResponses.length === 2 &&
    new Set(combinedResponses.map((response: { responseId: string }) => response.responseId)).size === 2,
    "Expected one stored response for each Japanese paging run.");
  for (const response of combinedResponses) {
    check(response.path.some((step: { questionId: string; asked: boolean }) => step.questionId === secondId && !step.asked) &&
      !(secondId in response.answers), "The skipped middle-section answer was stored.");
  }
  results.japanesePaging = "Japanese page two of two; all sections visible and navigation hidden with scripts off; one response per run and the skipped answer dropped";

  // No host set a cookie.
  const { cookies } = await devtools.send("Storage.getCookies");
  check(cookies.length === 0, `Cookies were set: ${JSON.stringify(cookies)}`);
  results.cookies = "none";

  results.invitationForm = await invitationCases({
    devtools, evaluate, createFixture, privateSessions, base, publicUrl, evidence, allowed,
  });

  writeFileSync(join(evidence, "browser-check.json"), JSON.stringify(results, null, 2) + "\n");
  console.log(JSON.stringify(results, null, 2));
} finally {
  devtools.close();
  browser.kill();
  await browser.exited;
  allowedServer.stop(true);
  otherServer.stop(true);
  rmSync(profile, { recursive: true, force: true });
}
