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

const LEVELS = {
  verified: { label: "Verified", note: "Checked against an outside source." },
  documented: { label: "Documented", note: "Shown in a document, such as a resume line." },
  self_reported: { label: "Self-reported", note: "The candidate says so, but no project or proof is shown." },
  hypothetical: { label: "Hypothetical", note: "Only something the candidate could do, not something they did." },
};
const STATUS_LABELS = { ready_for_review: ["Ready for review", "info"] };
const STRONG_LEVELS = ["verified", "documented"];

function el(tag, className, text) {
  const node = document.createElement(tag);
  if (className) node.className = className;
  if (text !== undefined && text !== null) node.textContent = text;
  return node;
}

function has(value) {
  return value !== undefined && value !== null && String(value).trim() !== "";
}

function levelTag(level) {
  const info = LEVELS[level];
  const tag = el("span", "tag " + (info ? level : "unknown"), info ? info.label : has(level) ? String(level) : "No level");
  return tag;
}

function safeUrl(value) {
  try {
    const url = new URL(String(value));
    return url.protocol === "http:" || url.protocol === "https:" ? url.href : null;
  } catch (e) {
    return null;
  }
}

function prettyStatus(status) {
  if (STATUS_LABELS[status]) return STATUS_LABELS[status];
  const text = has(status) ? String(status).replace(/_/g, " ") : "Unknown";
  return [text.charAt(0).toUpperCase() + text.slice(1), "info"];
}

function summaryCard(label, value, extra) {
  const card = el("div", "card");
  card.append(el("div", "muted", label), el("div", "number", value));
  if (extra) card.append(extra);
  return card;
}

function renderHeader(data) {
  document.getElementById("title").textContent = "Evidence report: " + (has(data.candidate) ? data.candidate : "Unknown candidate");
  const sub = document.getElementById("subtitle");
  sub.textContent = "";
  sub.append("Applied for: ");
  sub.append(el("strong", "", has(data.job) ? data.job : "—"));
  sub.append(" • Application #" + (has(data.application_id) ? data.application_id : "—") + " • ");
  const [text, kind] = prettyStatus(data.status);
  sub.append(el("span", "status " + kind, text));
}

function renderSummary(data) {
  const skills = Array.isArray(data.skills) ? data.skills : [];
  const strong = skills.filter((s) => STRONG_LEVELS.includes(s.evidence_level)).length;
  const missing = Array.isArray(data.missing) ? data.missing : [];

  const matchNumber = typeof data.match === "number" ? data.match : null;
  let bar = null;
  if (matchNumber !== null) {
    bar = el("div", "bar");
    bar.setAttribute("role", "img");
    bar.setAttribute("aria-label", "Match " + matchNumber + " percent");
    const fill = el("div", "bar-fill");
    fill.style.width = Math.max(0, Math.min(100, matchNumber)) + "%";
    bar.append(fill);
  }

  const reply = data.candidate_reply;
  const replyState = reply && has(reply.answer) ? "Received" : reply ? "Asked, no answer yet" : "Not asked";

  const box = document.getElementById("summary");
  box.textContent = "";
  box.append(
    summaryCard("Match", matchNumber !== null ? matchNumber + "%" : "—", bar),
    summaryCard("Skills with proof", strong + " of " + skills.length),
    summaryCard("Missing skills", String(missing.length)),
    summaryCard("Candidate reply", replyState)
  );
  box.querySelectorAll(".card")[3].querySelector(".number").classList.add("number-small");
}

function renderSkills(data) {
  const body = document.getElementById("skills-body");
  body.textContent = "";
  const skills = Array.isArray(data.skills) ? data.skills : [];
  if (skills.length === 0) {
    const row = el("tr");
    const cell = el("td", "muted", "No skills in this report.");
    cell.colSpan = 4;
    row.append(cell);
    body.append(row);
  }
  skills.forEach((s) => {
    const row = el("tr");
    const skillCell = el("td");
    skillCell.append(el("strong", "", has(s.skill) ? s.skill : "—"), el("br"));
    skillCell.append(el("span", "req " + (s.required ? "yes" : "no"), s.required ? "Required" : "Nice to have"));
    const levelCell = el("td");
    levelCell.append(levelTag(s.evidence_level));
    const proofCell = el("td");
    proofCell.append(has(s.proof) ? el("blockquote", "quote", s.proof) : el("span", "muted", "No proof given"));
    const sourceCell = el("td", "muted", has(s.source) ? s.source : "—");
    row.append(skillCell, levelCell, proofCell, sourceCell);
    body.append(row);
  });

  const legend = document.getElementById("legend");
  legend.textContent = "";
  legend.append(el("strong", "", "Evidence levels: "));
  Object.keys(LEVELS).forEach((key) => {
    const item = el("span", "legend-item");
    item.append(levelTag(key), el("span", "muted", " " + LEVELS[key].note));
    legend.append(item);
  });
}

function renderMissing(data) {
  const box = document.getElementById("missing");
  box.textContent = "";
  const missing = Array.isArray(data.missing) ? data.missing : [];
  if (missing.length === 0) {
    box.append(el("p", "status ok", "Nothing missing"));
    return;
  }
  const list = el("ul", "missing-list");
  missing.forEach((item) => {
    const li = el("li");
    li.append(el("strong", "", String(item)), el("span", "muted", " — not found in the resume"));
    list.append(li);
  });
  box.append(list);
}

function renderReply(data) {
  const box = document.getElementById("reply");
  box.textContent = "";
  const r = data.candidate_reply;
  if (!r) {
    box.append(el("p", "muted", "The agent has not asked this candidate anything."));
    return;
  }
  if (r.consent === false) {
    box.append(el("p", "notice warn", "The candidate did not agree to share this reply, so it is hidden."));
    if (has(r.question)) {
      box.append(el("div", "label-small", "Agent asked"), el("p", "", r.question));
    }
    return;
  }
  box.append(el("div", "label-small", "Agent asked"), el("p", "", has(r.question) ? r.question : "—"));
  box.append(el("div", "label-small", "Candidate answered"));
  box.append(has(r.answer) ? el("blockquote", "quote", r.answer) : el("p", "muted", "No written answer."));

  if (has(r.link)) {
    box.append(el("div", "label-small", "Link shared"));
    const href = safeUrl(r.link);
    if (href) {
      const a = el("a", "", r.link);
      a.href = href;
      a.target = "_blank";
      a.rel = "noopener noreferrer";
      const p = el("p");
      p.append(a);
      box.append(p);
    } else {
      box.append(el("p", "", r.link + " (not a web link, so it is not clickable)"));
    }
  }

  const foot = el("div", "reply-foot");
  foot.append(el("span", "muted", "Evidence level: "), levelTag(r.evidence_level));
  foot.append(el("span", "consent " + (r.consent ? "yes" : "unknown"),
    r.consent ? "✔ Candidate agreed to share this reply" : "Consent not stated"));
  box.append(foot);
}

function render(data) {
  renderHeader(data);
  renderSummary(data);
  renderSkills(data);
  renderMissing(data);
  renderReply(data);
  document.getElementById("note").textContent = has(data.note) ? data.note : "Evidence report only. The recruiter makes the decision.";
}

async function loadEvidenceReport() {
  // Opened by double-click: Chrome blocks fetch() on files, so go straight to the copy in data.js.
  if (location.protocol === "file:" && window.SAMPLE_EVIDENCE_REPORT) return window.SAMPLE_EVIDENCE_REPORT;
  try {
    const response = await fetch("evidence-report.json", { cache: "no-store" });
    if (!response.ok) throw new Error("HTTP " + response.status);
    return await response.json();
  } catch (error) {
    if (window.SAMPLE_EVIDENCE_REPORT) return window.SAMPLE_EVIDENCE_REPORT;
    throw error;
  }
}

loadEvidenceReport()
  .then(render)
  .catch((error) => {
    document.getElementById("subtitle").textContent = "";
    const box = document.getElementById("load-error");
    box.hidden = false;
    box.textContent = "Could not load the evidence report (" + error.message + ").";
  });