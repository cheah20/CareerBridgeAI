// Example 1: tabs. Buttons with data-tab show the matching <section data-panel>.
document.querySelectorAll(".tabs button").forEach((button) => {
  button.addEventListener("click", () => {
    document.querySelectorAll(".tabs button").forEach((b) => b.classList.toggle("active", b === button));
    document.querySelectorAll("[data-panel]").forEach((p) => (p.hidden = p.dataset.panel !== button.dataset.tab));
  });
});

// Example 2: a button that shows a message instead of saving.
document.querySelectorAll("[data-demo]").forEach((button) => {
  button.addEventListener("click", () => {
    document.getElementById("message").textContent = button.dataset.demo;
  });
});

// ---- Your own code below this line ----

const MAX_FILE_MB = 5;
const FILE_TYPES = ".pdf,.png,.jpg,.jpeg,.docx,.txt";
const REPLY_STATUS = {
  open: ["Waiting for your reply", "warn"],
  answered: ["You replied", "ok"],
  declined: ["You declined", "info"],
};

let request = null;   // the loaded JSON
let outcome = null;   // null, or {type: "sent"|"declined", ...} after a demo action

function el(tag, className, text) {
  const node = document.createElement(tag);
  if (className) node.className = className;
  if (text !== undefined && text !== null) node.textContent = text;
  return node;
}

function has(value) {
  return value !== undefined && value !== null && String(value).trim() !== "";
}

function safeUrl(value) {
  try {
    const url = new URL(String(value).trim());
    return url.protocol === "http:" || url.protocol === "https:" ? url.href : null;
  } catch (e) {
    return null;
  }
}

function statusInfo(status) {
  if (REPLY_STATUS[status]) return REPLY_STATUS[status];
  const text = has(status) ? String(status).replace(/_/g, " ") : "Unknown";
  return [text.charAt(0).toUpperCase() + text.slice(1), "info"];
}

function currentStatus() {
  if (outcome) return outcome.type === "sent" ? "answered" : "declined";
  return request.status;
}

function renderHeader() {
  const sub = document.getElementById("subtitle");
  sub.textContent = "";
  sub.append(el("strong", "", has(request.company) ? request.company : "A company"));
  sub.append(" asked about your application for ");
  sub.append(el("strong", "", has(request.job) ? request.job : "a job"));
  sub.append(" • Request " + (has(request.request_id) ? request.request_id : "—") + " • ");
  const [text, kind] = statusInfo(currentStatus());
  sub.append(el("span", "status " + kind, text));
}

function renderRequest() {
  const box = document.getElementById("request");
  box.textContent = "";
  box.append(el("div", "label-small", "Skill"));
  box.append(el("p", "skill-chip", has(request.skill) ? request.skill : "—"));
  box.append(el("div", "label-small", "Question"));
  box.append(el("p", "question", has(request.question) ? request.question : "—"));
  if (has(request.why)) {
    const why = el("div", "why-box");
    why.append(el("strong", "", "Why am I being asked? "), document.createTextNode(request.why));
    box.append(why);
  }
}

// ----- the reply form -----
function field(id, labelText, control, hint) {
  const wrap = el("div", "field");
  const label = el("label", "", labelText);
  label.htmlFor = id;
  wrap.append(label, control);
  if (hint) {
    const h = el("div", "hint", hint);
    h.id = id + "-hint";
    control.setAttribute("aria-describedby", h.id);
    wrap.append(h);
  }
  return wrap;
}

function renderForm() {
  const area = document.getElementById("reply-area");
  area.textContent = "";
  const methods = Array.isArray(request.reply_with) ? request.reply_with : [];
  const isOpen = currentStatus() === "open";
  const form = el("div", "reply-form");

  const known = methods.filter((m) => ["text", "file", "link"].includes(m));
  if (known.length === 0) {
    form.append(el("p", "notice warn", "This request does not allow a written, file or link reply."));
  } else {
    const names = { text: "text", file: "a file", link: "a link" };
    form.append(el("p", "muted", "You can reply with " + known.map((m) => names[m]).join(", ").replace(/, ([^,]*)$/, " or $1") + ". One is enough."));
  }

  if (known.includes("text")) {
    const ta = el("textarea");
    ta.id = "reply-text";
    ta.rows = 5;
    ta.maxLength = 1000;
    ta.placeholder = "Say where and how you used it, and what the result was.";
    form.append(field("reply-text", "Your answer", ta));
    const counter = el("div", "hint right", "0 / 1000");
    ta.addEventListener("input", () => (counter.textContent = ta.value.length + " / 1000"));
    form.append(counter);
  }
  if (known.includes("link")) {
    const input = el("input");
    input.id = "reply-link";
    input.type = "url";
    input.placeholder = "https://";
    form.append(field("reply-link", "Link to a project or page", input, "Must start with http:// or https://"));
  }
  if (known.includes("file")) {
    const input = el("input");
    input.id = "reply-file";
    input.type = "file";
    input.accept = FILE_TYPES;
    form.append(field("reply-file", "Attach a file", input,
      "PDF, image, Word or text file, up to " + MAX_FILE_MB + " MB. Demo: the file is not uploaded anywhere."));
  }

  form.append(el("p", "notice warn small", "Do not share IC numbers, bank details or passwords."));

  const consentRow = el("label", "consent-row");
  const box = el("input");
  box.type = "checkbox";
  box.id = "consent";
  consentRow.append(box, el("span", "", " I agree to share this reply with the recruiter for this job."));
  form.append(consentRow);

  const error = el("div", "form-error");
  error.id = "form-error";
  error.setAttribute("role", "alert");
  form.append(error);

  const actions = el("div", "actions");
  const send = el("button", "btn primary", "Send reply");
  send.type = "button";
  send.id = "send";
  send.disabled = !isOpen || known.length === 0;
  send.addEventListener("click", onSend);
  actions.append(send);
  if (request.can_decline === true) {
    const decline = el("button", "btn danger", "Decline");
    decline.type = "button";
    decline.id = "decline";
    decline.disabled = !isOpen;
    decline.addEventListener("click", showDeclineConfirm);
    actions.append(decline);
  }
  form.append(actions);

  const confirm = el("div", "confirm-box");
  confirm.id = "decline-confirm";
  confirm.hidden = true;
  confirm.append(el("p", "", "Decline this request? The recruiter’s assistant will not get an answer from you for this skill."));
  const yes = el("button", "btn danger", "Yes, decline");
  yes.type = "button";
  yes.id = "decline-yes";
  yes.addEventListener("click", onDecline);
  const no = el("button", "btn", "Go back");
  no.type = "button";
  no.addEventListener("click", () => (confirm.hidden = true));
  confirm.append(yes, document.createTextNode(" "), no);
  form.append(confirm);

  if (!isOpen) {
    form.append(el("p", "notice info", "This request is not open, so the form is switched off."));
    form.querySelectorAll("input, textarea").forEach((n) => (n.disabled = true));
  }
  area.append(form);
}

function showError(message) {
  document.getElementById("form-error").textContent = message;
}

function onSend() {
  showError("");
  const text = document.getElementById("reply-text");
  const link = document.getElementById("reply-link");
  const file = document.getElementById("reply-file");
  const textValue = text ? text.value.trim() : "";
  const linkValue = link ? link.value.trim() : "";
  const fileValue = file && file.files.length ? file.files[0] : null;

  if (!textValue && !linkValue && !fileValue) return showError("Write an answer, add a link or attach a file first.");
  if (linkValue && !safeUrl(linkValue)) return showError("The link must start with http:// or https://");
  if (fileValue && fileValue.size > MAX_FILE_MB * 1024 * 1024) return showError("That file is bigger than " + MAX_FILE_MB + " MB.");
  if (!document.getElementById("consent").checked) return showError("Please tick the box to agree to share this reply.");

  outcome = { type: "sent", text: textValue, link: linkValue ? safeUrl(linkValue) : "", file: fileValue ? fileValue.name : "" };
  renderAll();
}

function showDeclineConfirm() {
  document.getElementById("decline-confirm").hidden = false;
  document.getElementById("decline-yes").focus();
}

function onDecline() {
  outcome = { type: "declined" };
  renderAll();
}

function renderOutcome() {
  const area = document.getElementById("reply-area");
  area.textContent = "";
  const done = el("div", "outcome");
  if (outcome.type === "declined") {
    done.append(el("p", "notice info", "You declined this request. (Demo only: nothing was sent.)"));
  } else {
    done.append(el("p", "notice ok", "Reply sent. (Demo only: nothing was sent.)"));
    if (outcome.text) done.append(el("div", "label-small", "Your answer"), el("blockquote", "quote", outcome.text));
    if (outcome.link) done.append(el("div", "label-small", "Your link"), el("p", "", outcome.link));
    if (outcome.file) done.append(el("div", "label-small", "Your file"), el("p", "", outcome.file));
    done.append(el("p", "muted", "You agreed to share this reply with the recruiter for this job."));
  }
  const again = el("button", "btn", "Start over (demo)");
  again.type = "button";
  again.id = "start-over";
  again.addEventListener("click", () => {
    outcome = null;
    renderAll();
  });
  done.append(again);
  area.append(done);
}

function renderAll() {
  renderHeader();
  renderRequest();
  if (outcome) renderOutcome();
  else renderForm();
}

async function loadEvidenceReply() {
  // Opened by double-click: Chrome blocks fetch() on files, so go straight to the copy in data.js.
  if (location.protocol === "file:" && window.SAMPLE_EVIDENCE_REPLY) return window.SAMPLE_EVIDENCE_REPLY;
  try {
    const response = await fetch("evidence-reply.json", { cache: "no-store" });
    if (!response.ok) throw new Error("HTTP " + response.status);
    return await response.json();
  } catch (error) {
    if (window.SAMPLE_EVIDENCE_REPLY) return window.SAMPLE_EVIDENCE_REPLY;
    throw error;
  }
}

loadEvidenceReply()
  .then((data) => {
    request = data;
    renderAll();
  })
  .catch((error) => {
    document.getElementById("subtitle").textContent = "";
    const box = document.getElementById("load-error");
    box.hidden = false;
    box.textContent = "Could not load the request (" + error.message + ").";
  });