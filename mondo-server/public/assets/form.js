(function (root) {
  "use strict";

  // Text.strip accepts the Unicode space separators and ASCII white space.
  const trim = (value) => value.replace(/^[\x09-\x0d\p{Zs}]+|[\x09-\x0d\p{Zs}]+$/gu, "");

  function decimal(value) {
    const match = /^([+-]?)(\d+)(?:\.(\d*))?(?:[eE]([+-]?\d+))?$/.exec(value);
    if (!match) return undefined;
    const [, sign, whole, fraction = "", exponent = "0"] = match;
    const digits = (whole + fraction).replace(/^0+/, "");
    if (!digits) return { sign: 0, digits: "", order: 0n };
    // FormBody reads the exponent as a signed Int on the 64-bit server.
    const power = BigInt.asIntN(64, BigInt(exponent) - BigInt(fraction.length));
    return { sign: sign === "-" ? -1 : 1, digits: digits.replace(/0+$/, ""), order: power + BigInt(digits.length) };
  }

  const compare = (left, right) => left < right ? -1 : left > right ? 1 : 0;

  function compareDecimal(left, right) {
    if (left.sign !== right.sign) return compare(left.sign, right.sign);
    return left.sign * (compare(left.order, right.order) || compare(left.digits, right.digits));
  }

  function readDate(value) {
    if (!/^\d{4}-\d{2}-\d{2}$/.test(value)) return undefined;
    const [year, month, day] = value.split("-").map(Number);
    const leap = year % 4 === 0 && (year % 100 !== 0 || year % 400 === 0);
    const days = [31, leap ? 29 : 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31];
    return month >= 1 && month <= 12 && day >= 1 && day <= days[month - 1] ? value : undefined;
  }

  function read(kind, values) {
    if (kind === "multipleChoice") {
      const selected = values.map(trim).filter(Boolean);
      const unique = new Set(selected);
      return unique.size > 0 && unique.size === selected.length ? unique : undefined;
    }
    if (values.length !== 1) return undefined;
    const value = trim(values[0]);
    if (!value) return undefined;
    switch (kind) {
      case "yesNo": return value === "yes" ? true : value === "no" ? false : undefined;
      case "singleChoice": return value;
      case "scale": return /^-?\d{1,18}$/.test(value) ? decimal(value) : undefined;
      case "numberRange": return value.length <= 64 ? decimal(value) : undefined;
      case "dateRange": return readDate(value);
      default: return undefined;
    }
  }

  function dateOrder(value) {
    const [, year, month, day] = /^([+-]?\d+)-(\d{2})-(\d{2})$/.exec(value);
    return BigInt(year) * 10000n + BigInt(month + day);
  }

  function holds(condition, known) {
    const { kind, question, value } = condition;
    if (kind === "all") return condition.conditions.every((item) => holds(item, known));
    if (kind === "any") return condition.conditions.some((item) => holds(item, known));
    if (kind === "not") return !holds(condition.condition, known);
    if (!known.has(question)) return false;

    const answer = known.get(question);
    switch (kind) {
      case "answered": return true;
      case "includes": return answer.has(condition.option);
      case "equals":
        if (Array.isArray(value)) return answer.size === new Set(value).size && value.every((item) => answer.has(item));
        if (value?.decimal !== undefined) return compareDecimal(answer, decimal(value.decimal)) === 0;
        return answer === value;
      case "atLeast":
      case "atMost": {
        const order = value?.decimal === undefined
          ? compare(dateOrder(answer), dateOrder(value))
          : compareDecimal(answer, decimal(value.decimal));
        return kind === "atLeast" ? order >= 0 : order <= 0;
      }
      default: return false;
    }
  }

  function path(questions, fields) {
    const values = new Map();
    for (const [name, value] of fields) {
      if (!values.has(name)) values.set(name, []);
      values.get(name).push(value);
    }
    const known = new Map();
    return questions.map(({ id, kind, when }) => {
      const asked = !when || holds(when, known);
      if (asked) {
        const answer = read(kind, values.get(id) ?? []);
        if (answer !== undefined) known.set(id, answer);
      }
      return { id, asked };
    });
  }

  function pages(sections, asked) {
    const visible = new Set(asked);
    return sections.flatMap((section, index) => section.some((id) => visible.has(id)) ? [index] : []);
  }

  root.mondoForm = { read, holds, path, pages };

  if (typeof document === "undefined") return;
  const form = document.querySelector("form");
  if (!form) return;
  const questions = Array.from(form.querySelectorAll("[data-question]"), (element) => ({
    element,
    id: element.dataset.question,
    kind: element.dataset.kind,
    when: element.dataset.when ? JSON.parse(element.dataset.when) : undefined,
    controls: Array.from(element.querySelectorAll("input[name], textarea[name]")),
    marker: element.querySelector(".required[hidden]"),
  }));
  const disabledByPath = new Set();
  let previous;

  function updatePath() {
    // Read controls this script disabled, so a restored answer can affect
    // later questions in the same pass.
    const fields = [];
    for (const { id, controls } of questions) {
      for (const control of controls) {
        if (control.name !== id || (control.disabled && !disabledByPath.has(control))) continue;
        if ((control.type === "radio" || control.type === "checkbox") && !control.checked) continue;
        fields.push([id, control.value.replace(/\r\n|[\r\n]/g, "\r\n")]);
      }
    }
    const asked = [];
    const steps = path(questions, fields);
    for (const [index, question] of questions.entries()) {
      const step = steps[index];
      question.element.hidden = !step.asked;
      if (question.marker) question.marker.hidden = !step.asked;
      if (step.asked) asked.push(step.id);
      for (const control of question.controls) {
        if (!step.asked && !control.disabled) {
          control.disabled = true;
          disabledByPath.add(control);
        } else if (step.asked && disabledByPath.delete(control)) {
          control.disabled = false;
        }
      }
    }
    if (!previous || previous.length !== asked.length || asked.some((id, index) => id !== previous[index])) {
      previous = asked;
      form.dispatchEvent(new CustomEvent("mondo:path", { detail: { asked } }));
    }
  }

  function setupPages() {
    const sections = Array.from(form.querySelectorAll("section.page"));
    if (sections.length <= 1) return;

    const byId = new Map(questions.map((question) => [question.id, question]));
    const ids = sections.map((section) =>
      Array.from(section.querySelectorAll("[data-question]"), (element) => element.dataset.question));
    const consent = document.querySelector(".consent");
    const progress = form.querySelector(".progress");
    const back = form.querySelector(".back");
    const next = form.querySelector(".next");
    const send = form.querySelector('button[type="submit"]');
    const clientProblems = new Map();
    let current;
    let reachable = [];

    function show(index, focus) {
      current = index;
      const position = reachable.indexOf(index);
      for (const [i, section] of sections.entries()) section.hidden = i !== index;
      consent.hidden = position !== 0;
      back.hidden = position === 0;
      next.hidden = position === reachable.length - 1;
      send.hidden = !next.hidden;
      progress.hidden = false;
      progress.textContent = form.dataset.progress
        .replace("{page}", String(position + 1))
        .replace("{pages}", String(reachable.length));
      if (focus) {
        const first = ids[index].map((id) => byId.get(id)).find(({ element }) => !element.hidden);
        (sections[index].querySelector("h2") ?? first?.controls.find((control) => !control.disabled))?.focus();
      }
    }

    function hasAnswer({ controls }) {
      return controls.some((control) => {
        if (control.disabled) return false;
        if (control.type === "radio" || control.type === "checkbox") return control.checked;
        return trim(control.value) !== "";
      });
    }

    function showProblem(question) {
      if (question.element.querySelector(".problem")) return;
      const described = question.element.querySelector("fieldset") ?? question.controls[0];
      const problem = document.createElement("p");
      problem.className = "problem";
      problem.id = question.id + "-required";
      problem.textContent = form.dataset.requiredProblem;
      const previousDescription = described.getAttribute("aria-describedby");
      const previousInvalid = described.getAttribute("aria-invalid");
      described.setAttribute("aria-invalid", "true");
      described.setAttribute("aria-describedby", previousDescription ? previousDescription + " " + problem.id : problem.id);
      question.element.append(problem);
      clientProblems.set(question, () => {
        problem.remove();
        for (const [attribute, previous] of [["aria-describedby", previousDescription], ["aria-invalid", previousInvalid]]) {
          if (previous === null) described.removeAttribute(attribute);
          else described.setAttribute(attribute, previous);
        }
      });
    }

    function advance() {
      const missing = ids[current].map((id) => byId.get(id)).filter((question) =>
        !question.element.hidden && question.element.hasAttribute("data-required") && !hasAnswer(question));
      if (missing.length > 0) {
        for (const question of missing) showProblem(question);
        missing[0].controls.find((control) => !control.disabled)?.focus();
        return;
      }
      show(reachable[reachable.indexOf(current) + 1], true);
    }

    form.addEventListener("mondo:path", ({ detail }) => {
      reachable = pages(ids, detail.asked);
      if (reachable.includes(current)) show(current, false);
      else {
        const withProblem = reachable.find((index) =>
          ids[index].some((id) => {
            const { element } = byId.get(id);
            return !element.hidden && element.querySelector(".problem");
          }));
        show(withProblem ?? reachable[0], false);
      }
    });
    back.addEventListener("click", () => show(reachable[reachable.indexOf(current) - 1], true));
    next.addEventListener("click", advance);
    form.addEventListener("submit", (event) => {
      if (current === reachable.at(-1)) return;
      event.preventDefault();
      advance();
    });
    const clearProblems = () => {
      for (const [question, clear] of clientProblems) {
        if (question.element.hidden || hasAnswer(question)) {
          clear();
          clientProblems.delete(question);
        }
      }
    };
    form.addEventListener("input", clearProblems);
    form.addEventListener("change", clearProblems);
  }

  form.addEventListener("input", updatePath);
  form.addEventListener("change", updatePath);
  setupPages();
  updatePath();
})(globalThis);
