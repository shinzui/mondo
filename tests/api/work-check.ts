// The served form's own proof-of-work search, against the running public
// process: a counter it finds is accepted and counted in the owner's
// progress, and a counter that fails the check is discarded silently and
// counted nowhere. Run by tests/api/run-instruments with the server's and
// the public process's URLs and the owner's token in the environment.
import { readFileSync } from "node:fs";
import { join } from "node:path";

const base = need("MONDO_BASE_URL");
const publicUrl = need("MONDO_PUBLIC_URL");
const owner = need("MONDO_OWNER_TOKEN");

new Function(readFileSync(join(import.meta.dir, "../../mondo-server/public/assets/work.js"), "utf8"))();
const work = (globalThis as any).mondoWork as {
  sha256(bytes: Uint8Array): Uint8Array;
  leadingZeroBits(digest: Uint8Array): number;
  solveWork(token: string, bits: number): string;
};

function need(name: string): string {
  const value = process.env[name];
  if (!value) throw new Error(`${name} is not set`);
  return value;
}

async function ownerCall(method: string, path: string, body: unknown, key?: string): Promise<any> {
  const response = await fetch(base + path, {
    method,
    headers: {
      Authorization: `Bearer ${owner}`,
      "Content-Type": "application/json",
      ...(key ? { "Idempotency-Key": key } : {}),
    },
    body: body === undefined ? undefined : JSON.stringify(body),
  });
  const text = await response.text();
  if (!response.ok) throw new Error(`${method} ${path}: ${response.status} ${text}`);
  return text ? JSON.parse(text) : null;
}

async function served(client: string): Promise<{ token: string; bits: number; read: number }> {
  const response = await fetch(`${publicUrl}/f/${instrument}/form`, { headers: { "X-Forwarded-For": client } });
  const page = await response.text();
  if (response.status !== 200) throw new Error(`form read: ${response.status}`);
  const token = /name="mondo_token" value="([^"]+)"/.exec(page)?.[1];
  const bits = /data-work-bits="(\d+)"/.exec(page)?.[1];
  if (!token || !bits) throw new Error("The served form carries no token or no proof of work.");
  return { token, bits: Number(bits), read: performance.now() };
}

async function post(client: string, token: string, counter: string): Promise<Response> {
  const body = new URLSearchParams({ mondo_token: token, mondo_revision: "1", mondo_work: counter, [question]: "yes" });
  return fetch(`${publicUrl}/f/${instrument}/form`, {
    method: "POST",
    redirect: "manual",
    headers: { "Content-Type": "application/x-www-form-urlencoded", Origin: new URL(publicUrl).origin, "X-Forwarded-For": client },
    body,
  });
}

async function visitorSubmissions(): Promise<number> {
  return (await ownerCall("GET", `/instruments/${instrument}/progress`, undefined)).visitorSubmissions ?? 0;
}

async function waitForFill(read: number): Promise<void> {
  const left = 1100 - (performance.now() - read);
  if (left > 0) await new Promise((resolve) => setTimeout(resolve, left));
}

const created = await ownerCall("POST", "/instruments", { title: "Work check", identityPolicy: "attributed" }, "work-check-create");
const instrument: string = created.instrumentId;
await ownerCall("PUT", `/instruments/${instrument}/draft`, {
  consentText: "The team reads these answers.",
  questions: [{ prompt: "Did you visit before?", domain: { kind: "yesNo" }, required: true }],
}, "work-check-draft");
const revision = await ownerCall("POST", `/instruments/${instrument}/revisions`, { draftSequence: 1, expectedCurrentRevision: 0 }, "work-check-publish");
const question: string = revision.definition.questions[0].id;
await ownerCall("PUT", `/instruments/${instrument}/settings`, { voluntary: false, retentionDays: 30 }, "work-check-settings");
await ownerCall("POST", `/instruments/${instrument}/open`, {}, "work-check-open");
await ownerCall("PUT", `/instruments/${instrument}/public-access`, { enabled: true, allowedOrigins: [], proofOfWork: true }, "work-check-access");

// The form's function finds the counter, and the process accepts it.
const solved = await served("203.0.113.240");
const started = performance.now();
const counter = work.solveWork(solved.token, solved.bits);
const elapsed = Math.round(performance.now() - started);
await waitForFill(solved.read);
const accepted = await post("203.0.113.241", solved.token, counter);
const acceptedPage = await accepted.text();
if (accepted.status !== 200 || !acceptedPage.includes("Your answers were received.")) throw new Error(`The solved form was not received: ${accepted.status}`);
if ((await visitorSubmissions()) !== 1) throw new Error("The solved form was not counted in the owner's progress.");

// A counter that fails the check is answered the same and stores nothing.
const failing = await served("203.0.113.242");
let wrong = 0;
const encoder = new TextEncoder();
while (work.leadingZeroBits(work.sha256(encoder.encode(`${failing.token}:${wrong}`))) >= failing.bits) wrong++;
await waitForFill(failing.read);
const dropped = await post("203.0.113.243", failing.token, String(wrong));
const droppedPage = await dropped.text();
if (dropped.status !== 200 || droppedPage !== acceptedPage) throw new Error("A failing counter was not answered like an acceptance.");
if ((await visitorSubmissions()) !== 1) throw new Error("A failing counter was counted.");

console.log(`proof of work: ${solved.bits} bits solved in ${elapsed} ms; a failing counter was discarded`);
