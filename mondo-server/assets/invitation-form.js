(() => {
  "use strict";

  const root = document.getElementById("form-content");
  const responsePath = "/link/response";
  const unavailableMessage = "Reopen the link from your email. If it still doesn’t work, contact the sender.";
  const numberToken = /-?(?:0|[1-9][0-9]*)(?:\.[0-9]+)?(?:[eE][+-]?[0-9]+)?/;
  const validNumber = new RegExp("^(?:" + numberToken.source + ")$");
  const jsonToken = new RegExp(String.raw`"(?:[^"\\]|\\[\s\S])*"|` + numberToken.source, "g");
  let active;

  // Preserve JSON numbers as strings before JSON.parse can round them. Mondo's
  // fields and answer kinds tell us which strings represent numeric values.
  function parseDocument(text) {
    return JSON.parse(text.replace(jsonToken, (token) => token.startsWith('"') ? token : JSON.stringify(token)));
  }

  function exactNumber(text) {
    if (!validNumber.test(text)) throw new Error("Invalid number");
    return text;
  }

  function element(parent, name, text) {
    const node = document.createElement(name);
    if (text !== undefined) node.textContent = text;
    parent.append(node);
    return node;
  }

  function screen(name, title) {
    root.replaceChildren();
    root.dataset.screen = name;
    const heading = element(root, "h1", title);
    heading.tabIndex = -1;
    heading.focus();
  }

  function button(parent, label, action, primary = false) {
    const node = element(parent, "button", label);
    node.type = "button";
    if (primary) node.dataset.primary = "";
    node.addEventListener("click", action);
    return node;
  }

  function alert(parent, message) {
    const node = element(parent, "p", message);
    node.setAttribute("role", "alert");
    node.tabIndex = -1;
    node.focus();
    return node;
  }

  function clearSession() {
    if (active) {
      active.controller.abort();
      active.token = "";
      active = undefined;
    }
  }

  function unavailable() {
    clearSession();
    screen("unavailable", "This invitation is unavailable");
    element(root, "p", unavailableMessage);
  }

  function confirmation() {
    clearSession();
    screen("submitted", "Response submitted");
    element(root, "p", "Thank you for your feedback.");
  }

  function outage(retry) {
    screen("retry", "Unable to connect");
    element(root, "p", "Try again to continue.");
    button(root, "Retry", retry, true);
  }

  async function request(session, path, method, body, key) {
    const headers = { "Mondo-Link": session.token };
    if (key !== undefined) {
      headers["Content-Type"] = "application/json";
      headers["Idempotency-Key"] = key;
    }
    const reply = await fetch(path, {
      method, headers, body, credentials: "omit", redirect: "error", cache: "no-store",
      referrerPolicy: "no-referrer", signal: session.controller.signal,
    });
    return { status: reply.status, data: parseDocument(await reply.text()) };
  }

  function begin() {
    const token = location.hash.slice(1);
    history.replaceState(null, "", "/link/form");
    clearSession();
    if (!/^[A-Za-z0-9_-]{42}[AEIMQUYcgkosw048]$/.test(token)) {
      unavailable();
      return;
    }
    active = { token, controller: new AbortController() };
    preview(active);
  }

  function isCurrent(session) {
    return session === active && location.hash === "";
  }

  async function preview(session) {
    if (!isCurrent(session)) return;
    screen("loading", "Opening invitation");
    let reply;
    try {
      reply = await request(session, "/link/invitation", "GET");
    } catch {
      if (isCurrent(session)) outage(() => preview(session));
      return;
    }
    if (!isCurrent(session)) return;
    if (reply.status === 404) return unavailable();
    if (reply.status !== 200) return outage(() => preview(session));
    const preview = reply.data;
    if (preview.participation === "submitted") return confirmation();
    if (preview.participation !== "not_started" && preview.participation !== "in_progress") return unavailable();

    screen("consent", preview.title);
    element(root, "h2", "Before you begin");
    element(root, "p", preview.consentText);
    element(root, "p", preview.attribution);
    element(root, "p", "Anyone with this link can respond on behalf of the recipient.");
    element(root, "p", `Responses are retained for ${preview.retentionDays} days.`);
    element(root, "p", preview.voluntary ? "Taking part is voluntary." : "The sender expects a response.");
    if (preview.invitation.deadline) {
      element(root, "p", "Invitation deadline: " + new Date(preview.invitation.deadline).toLocaleString());
    }
    button(root, preview.participation === "not_started" ? "Start" : "Resume", () => {
      write(session, "POST", responsePath,
        `{"acknowledgedRevision":${exactNumber(preview.invitation.revision)},"collectionMode":"form"}`);
    }, true);
  }

  function render(session, draft, notice) {
    if (draft.state === "submitted") return confirmation();
    if (draft.state !== "in_progress") return unavailable();
    const next = draft.questions.find((question) => question.questionId === draft.nextQuestion);
    if (next) questionScreen(session, draft, next, notice);
    else review(session, draft, notice);
  }

  async function refresh(session) {
    if (!isCurrent(session)) return;
    screen("loading", "Refreshing your response");
    let reply;
    try {
      reply = await request(session, responsePath, "GET");
    } catch {
      if (isCurrent(session)) outage(() => refresh(session));
      return;
    }
    if (!isCurrent(session)) return;
    if (reply.status === 200) {
      render(session, reply.data, "Your response changed in another tab. Check the current answers before submitting.");
    } else if (reply.status === 404 || reply.data.code === "response_ended") {
      preview(session);
    } else {
      outage(() => refresh(session));
    }
  }

  async function write(session, method, path, body, onInvalid, key = crypto.randomUUID()) {
    if (!isCurrent(session) || session.pending) return;
    const controls = [...root.querySelectorAll("button,fieldset,input,textarea")];
    controls.forEach((control) => { control.disabled = true; });
    root.querySelector("[data-retry]")?.remove();
    session.pending = true;
    let reply;
    try {
      reply = await request(session, path, method, body, key);
    } catch {
      // A request may have succeeded even if its reply could not be read.
    } finally {
      session.pending = false;
    }
    if (!isCurrent(session)) return;
    if (reply?.status === 200) return render(session, reply.data);
    if (reply?.status === 409 && reply.data.code === "response_changed") return refresh(session);
    if (reply?.status === 404 || (reply?.status === 409 && reply.data.code === "response_ended")) {
      return preview(session);
    }
    if (reply?.status === 422 && onInvalid) {
      controls.forEach((control) => { control.disabled = false; });
      return onInvalid(reply.data);
    }
    // Hold the exact action until the reply is known. The respondent may
    // reopen the email to recover instead of retrying from this page.
    const retry = element(root, "div");
    retry.dataset.retry = "";
    alert(retry, "The action could not be confirmed. Retry to continue.");
    button(retry, "Retry", () => write(session, method, path, body, onInvalid, key), true);
  }

  function optionsFor(domain) {
    return domain.kind === "yesNo" ? [{ key: "yes", label: "Yes" }, { key: "no", label: "No" }] : domain.options;
  }

  function answerControl(form, heading, question) {
    const domain = question.domain;
    const existing = question.answer?.value;
    const options = optionsFor(domain);
    if (options) {
      const multiple = domain.kind === "multipleChoice";
      const selected = multiple ? (existing ?? []) : [domain.kind === "yesNo" && existing !== undefined ? (existing ? "yes" : "no") : existing];
      const fieldset = element(form, "fieldset");
      fieldset.setAttribute("aria-labelledby", heading.id);
      if (multiple) element(fieldset, "p", `Choose between ${domain.minSelected} and ${domain.maxSelected} options.`);
      for (const option of options) {
        const label = element(fieldset, "label");
        const input = element(label, "input");
        input.type = multiple ? "checkbox" : "radio";
        input.name = "answer";
        input.value = option.key;
        input.checked = selected.includes(option.key);
        label.append(document.createTextNode(option.label));
      }
      return () => {
        const selected = [...fieldset.querySelectorAll("input:checked")].map((input) => input.value);
        if (multiple) return { kind: "options", value: selected };
        if (!selected.length) throw new Error("Choose an answer.");
        if (domain.kind === "yesNo") return { kind: "boolean", value: selected[0] === "yes" };
        return { kind: "option", value: selected[0] };
      };
    }

    const input = element(form, domain.kind === "text" ? "textarea" : "input");
    input.setAttribute("aria-labelledby", heading.id);
    input.value = existing ?? "";
    if (domain.kind === "date") {
      input.type = "date";
      input.min = domain.low;
      input.max = domain.high;
    }
    if ((domain.kind === "number" || domain.kind === "scale") && !domain.low.startsWith("-")) {
      input.inputMode = domain.kind === "scale" ? "numeric" : "decimal";
    }
    if (domain.kind === "text") element(form, "p", `Up to ${domain.maxLength} characters.`);
    if (domain.kind === "formattedText") {
      input.type = domain.format === "telephone" ? "tel" : domain.format;
      element(form, "p", `Expected format: ${domain.format}.`);
    }
    if (domain.low !== undefined) {
      const low = domain.lowLabel ? `${domain.low} (${domain.lowLabel})` : domain.low;
      const high = domain.highLabel ? `${domain.high} (${domain.highLabel})` : domain.high;
      element(form, "p", `From ${low} to ${high}.`);
    }
    input.autocomplete = "off";
    if (question.required) input.setAttribute("aria-required", "true");
    return () => {
      if (domain.kind === "number" || domain.kind === "scale") {
        const value = input.value.trim();
        if (!validNumber.test(value)) throw new Error("Enter a number, using a decimal point if needed.");
        return { kind: domain.kind, value };
      }
      if (domain.kind === "date") {
        if (!input.value) throw new Error("Enter a date.");
        return { kind: "date", value: input.value };
      }
      return { kind: "text", value: input.value };
    };
  }

  function answerJson(answer) {
    if (answer.kind === "scale" || answer.kind === "number") {
      return `{"kind":${JSON.stringify(answer.kind)},"value":${exactNumber(answer.value)}}`;
    }
    return JSON.stringify(answer);
  }

  const problems = {
    answer_required: "An answer is required.",
    answer_out_of_bounds: "Check the displayed limits and try again.",
    answer_bad_format: "Enter the requested text format.",
    answer_unknown_option: "Choose from the displayed options.",
    answer_wrong_kind: "Enter an answer in the expected format.",
  };

  function displayProblem(problem, question) {
    return (problem.errors ?? [])
      .filter((error) => error.questionId === question.questionId)
      .map((error) => problems[error.code] ?? "Check the answer against the requirements shown.")
      .join(" ") || "Check your answer and try again.";
  }

  function questionScreen(session, draft, question, notice) {
    screen("question", question.prompt);
    const heading = root.querySelector("h1");
    heading.id = "question-prompt";
    if (notice) element(root, "p", notice);
    element(root, "p", question.required ? "Required" : "Optional");
    const form = element(root, "form");
    form.noValidate = true;
    const getAnswer = answerControl(form, heading, question);
    const errorBox = element(form, "div");
    errorBox.id = "answer-errors";
    for (const input of form.querySelectorAll("input,textarea")) input.setAttribute("aria-describedby", errorBox.id);
    function showError(message) {
      for (const input of form.querySelectorAll("input,textarea")) input.setAttribute("aria-invalid", "true");
      errorBox.replaceChildren();
      alert(errorBox, message);
    }
    function save(blank) {
      let entry;
      try {
        entry = blank ? '"blank":true' : '"answer":' + answerJson(getAnswer());
      } catch (error) {
        showError(error.message);
        return;
      }
      for (const input of form.querySelectorAll("input,textarea")) input.removeAttribute("aria-invalid");
      errorBox.replaceChildren();
      write(session, "PUT", responsePath + "/answers",
        `{"expectedSaveCount":${exactNumber(draft.saveCount)},"answers":[{"question":${JSON.stringify(question.questionId)},${entry}}]}`,
        (problem) => showError(displayProblem(problem, question)));
    }
    form.addEventListener("submit", (event) => {
      event.preventDefault();
      if (!session.pending && !saveButton.disabled) save(false);
    });
    const saveButton = element(form, "button", "Save and continue");
    saveButton.type = "submit";
    saveButton.dataset.primary = "";
    if (!question.required) button(form, "Skip", () => save(true));
    if (draft.questions.some((question) => question.answer || question.blank)) {
      button(root, "Review saved answers", () => review(session, draft));
    }
  }

  function answerLabel(question) {
    if (question.blank) return "Skipped";
    if (!question.answer) return "Unanswered";
    const value = question.answer.value;
    switch (question.answer.kind) {
      case "boolean": return value ? "Yes" : "No";
      case "option":
      case "options": {
        const keys = Array.isArray(value) ? value : [value];
        return keys.map((key) => question.domain.options.find((option) => option.key === key)?.label ?? key).join(", ");
      }
      default: return value;
    }
  }

  function review(session, draft, notice) {
    screen("review", "Review your answers");
    if (notice) element(root, "p", notice);
    const list = element(root, "ol");
    list.className = "review";
    const errors = new Map();
    for (const question of draft.questions) {
      const row = element(list, "li");
      element(row, "h2", question.prompt);
      element(row, "p", answerLabel(question));
      errors.set(question.questionId, element(row, "div"));
      const edit = button(row, "Edit", () => questionScreen(session, draft, question));
      edit.setAttribute("aria-label", `Edit: ${question.prompt}`);
    }
    const errorBox = element(root, "div");
    const next = draft.questions.find((question) => question.questionId === draft.nextQuestion);
    if (next) {
      button(root, "Continue answering", () => questionScreen(session, draft, next), true);
      return;
    }
    button(root, "Submit", () => write(session, "POST", responsePath + "/submit",
      `{"expectedSaveCount":${exactNumber(draft.saveCount)}}`, (problem) => {
        errorBox.replaceChildren();
        errors.forEach((box) => box.replaceChildren());
        for (const question of draft.questions) {
          if (problem.errors?.some((entry) => entry.questionId === question.questionId)) {
            element(errors.get(question.questionId), "p", displayProblem(problem, question));
          }
        }
        alert(errorBox, "Check your answers and try again.");
      }), true);
  }

  window.addEventListener("hashchange", begin);
  window.addEventListener("pagehide", () => {
    clearSession();
    root.replaceChildren();
  });
  window.addEventListener("pageshow", (event) => { if (event.persisted) unavailable(); });
  begin();
})();
