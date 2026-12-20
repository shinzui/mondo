// Replay the form decoder and path's Haskell fixtures through the shipped script.
import { readFileSync } from "node:fs";

type Question = { id: string; kind: string; when?: unknown };
type Fields = [string, string][];
type Fixture = { questions: Question[]; fields: Fields; asked: boolean[]; sections: string[][]; pages: number[] };

const script = readFileSync(new URL("../../mondo-server/public/assets/form.js", import.meta.url), "utf8");
const fixtures: Fixture[] = JSON.parse(readFileSync(new URL("condition-cases.json", import.meta.url), "utf8"));
const scriptRoot = {} as { mondoForm: {
  path(questions: Question[], fields: Fields): { id: string; asked: boolean }[];
  pages(sections: string[][], asked: string[]): number[];
} };
const initialize = new Function("globalThis", "document", script);
initialize(scriptRoot, undefined);

function equal(actual: unknown, expected: unknown, context: string): void {
  if (JSON.stringify(actual) !== JSON.stringify(expected)) {
    throw new Error(`${context}: expected ${JSON.stringify(expected)}, got ${JSON.stringify(actual)}`);
  }
}

for (const [index, fixture] of fixtures.entries()) {
  const actual = scriptRoot.mondoForm.path(fixture.questions, fixture.fields);
  equal(actual.map((step) => step.asked), fixture.asked, `case ${index + 1} ${JSON.stringify(fixture.fields)}`);
  const asked = actual.filter((step) => step.asked).map((step) => step.id);
  equal(scriptRoot.mondoForm.pages(fixture.sections, asked), fixture.pages, `case ${index + 1} reachable pages`);
}

// The document portion only needs the controls, their wrappers and form events.
function question(name: string, when?: object, required = false) {
  const control = { name, type: "radio", value: "yes", checked: false, disabled: false };
  const marker = required ? { hidden: true } : null;
  const element = {
    hidden: false,
    dataset: { question: name, kind: "yesNo", when: when && JSON.stringify(when) },
    querySelectorAll: () => [control],
    querySelector: () => marker,
  };
  return { element, control, marker };
}

const first = question("first");
const second = question("second", { kind: "equals", question: "first", value: true });
const third = question("third", { kind: "equals", question: "second", value: true }, true);
const questions = [first, second, third];
const events: string[][] = [];
const form = new EventTarget();
form.addEventListener("mondo:path", (event) => events.push((event as CustomEvent).detail.asked));
Object.assign(form, { querySelectorAll: (selector: string) => selector === "section.page" ? [] : questions.map(({ element }) => element) });
initialize(scriptRoot, { querySelector: () => form });

const applied = () => questions.map(({ element, control, marker }) => [element.hidden, control.disabled, marker?.hidden ?? null]);
const posted = () => questions.filter(({ control }) => control.checked && !control.disabled).map(({ control }) => control.name);
const change = () => form.dispatchEvent(new Event("change"));
equal(applied(), [[false, false, null], [true, true, null], [true, true, true]], "initial state");
first.control.checked = true;
change();
second.control.checked = true;
form.dispatchEvent(new Event("input"));
third.control.checked = true;
first.control.value = "no";
change();
equal(applied(), [[false, false, null], [true, true, null], [true, true, true]], "skipped dependents");
equal(posted(), ["first"], "skipped answers are omitted");
first.control.value = "yes";
change();
equal(applied(), [[false, false, null], [false, false, null], [false, false, false]], "restored dependents");
equal(posted(), ["first", "second", "third"], "restored answers submit");
change();
equal(events, [["first"], ["first", "second"], ["first", "second", "third"], ["first"], ["first", "second", "third"]], "path events");

console.log(`conditions-check: ${fixtures.length} paths and page sets agree, and chained controls restore together`);
