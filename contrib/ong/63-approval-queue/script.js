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
/*
  Task #63: Admin Agent Approval Queue Script
  Aligned to official sample JSON: contrib/_samples/agent/approval-queue.json
  Kept field names: id, run_id, agent, action, level, affects, reason, proposed_at, status
*/

const FALLBACK_APPROVALS = [
  {
    id: "apr_17",
    run_id: "run_2210",
    agent: "Recruitment Workflow",
    action: "Ask Danial (sample) for proof of Dart",
    level: "L3",
    affects: "Danial (sample), applicant",
    reason: "Dart is required but not named in the resume",
    proposed_at: "2026-12-04T15:20:00+08:00",
    status: "pending"
  },
  {
    id: "apr_18",
    run_id: "run_2214",
    agent: "Recruitment Workflow",
    action: "Send interview practice tips to Farah (sample)",
    level: "L3",
    affects: "Farah (sample), applicant",
    reason: "Shortlisted for interview",
    proposed_at: "2026-12-04T16:05:00+08:00",
    status: "pending"
  }
];

let approvals = [];
const sessionNotes = {}; // UI-only audit notes so original JSON fields stay clean
let activeStatusFilter = "all"; // 'all' | 'pending' | 'approved' | 'rejected'
let currentPage = 1;
let pageSize = 5;
let activeInspectId = null;
let targetDecisionId = null;
let targetDecisionAction = null; // 'approved' | 'rejected'

function escapeHTML(str) {
  return String(str ?? "")
    .replace(/&/g, "&amp;")
    .replace(/</g, "&lt;")
    .replace(/>/g, "&gt;")
    .replace(/"/g, "&quot;")
    .replace(/'/g, "&#39;");
}

function formatDateTime(isoStr) {
  if (!isoStr) return "—";
  const d = new Date(isoStr);
  if (Number.isNaN(d.getTime())) return String(isoStr);
  const pad = (n) => String(n).padStart(2, "0");
  return `${d.getFullYear()}-${pad(d.getMonth() + 1)}-${pad(d.getDate())} ${pad(d.getHours())}:${pad(d.getMinutes())}`;
}

function showFeedback(text, isError = false) {
  const msgEl = document.getElementById("message");
  msgEl.textContent = text;
  msgEl.style.color = isError ? "var(--bad)" : "var(--sub)";
}

function normalizeStatus(status) {
  return String(status ?? "pending").trim().toLowerCase();
}

function getStatusBadgeClass(status) {
  const s = normalizeStatus(status);
  if (s === "approved") return "ok";
  if (s === "rejected") return "bad";
  return "warn";
}

function getLevelBadgeClass(level) {
  const l = String(level ?? "").toUpperCase();
  if (l === "L3" || l === "L4") return "bad";
  if (l === "L2") return "warn";
  return "info";
}

function populateFilters() {
  const agentSelect = document.getElementById("agent-select");
  const levelSelect = document.getElementById("level-select");
  const prevAgent = agentSelect.value;
  const prevLevel = levelSelect.value;

  const uniqueAgents = [...new Set(approvals.map((i) => i.agent).filter(Boolean))].sort();
  const uniqueLevels = [...new Set(approvals.map((i) => i.level).filter(Boolean))].sort();

  agentSelect.innerHTML = `<option value="all">All Agents</option>`;
  uniqueAgents.forEach((name) => {
    const opt = document.createElement("option");
    opt.value = name;
    opt.textContent = name;
    agentSelect.appendChild(opt);
  });
  if (uniqueAgents.includes(prevAgent)) agentSelect.value = prevAgent;

  levelSelect.innerHTML = `<option value="all">All Levels</option>`;
  uniqueLevels.forEach((lvl) => {
    const opt = document.createElement("option");
    opt.value = lvl;
    opt.textContent = lvl;
    levelSelect.appendChild(opt);
  });
  if (uniqueLevels.includes(prevLevel)) levelSelect.value = prevLevel;
}

async function loadApprovals() {
  try {
    const response = await fetch("approval-queue.json");
    if (!response.ok) throw new Error(`HTTP ${response.status}`);
    const data = await response.json();
    if (!Array.isArray(data)) throw new Error("Expected JSON array");
    approvals = data;
  } catch (error) {
    approvals = structuredClone(FALLBACK_APPROVALS);
  }
  populateFilters();
  renderTable();
}

function sortApprovals(list) {
  const statusWeight = { pending: 1, approved: 2, rejected: 3 };
  return [...list].sort((a, b) => {
    const swDiff = (statusWeight[normalizeStatus(a.status)] || 9) - (statusWeight[normalizeStatus(b.status)] || 9);
    if (swDiff !== 0) return swDiff;
    return String(b.proposed_at ?? "").localeCompare(String(a.proposed_at ?? ""));
  });
}

function updateKPIsAndBadge(filteredCount) {
  const pendingCount = approvals.filter((i) => normalizeStatus(i.status) === "pending").length;
  const approvedCount = approvals.filter((i) => normalizeStatus(i.status) === "approved").length;
  const rejectedCount = approvals.filter((i) => normalizeStatus(i.status) === "rejected").length;

  document.getElementById("stat-total").textContent = approvals.length;
  document.getElementById("stat-pending").textContent = pendingCount;
  document.getElementById("stat-approved").textContent = approvedCount;
  document.getElementById("stat-rejected").textContent = rejectedCount;

  document.querySelectorAll(".kpi-card").forEach((card) => {
    const isSelected = card.dataset.filter === activeStatusFilter;
    card.classList.toggle("active", isSelected);
    card.setAttribute("aria-selected", isSelected ? "true" : "false");
  });

  const badgeEl = document.getElementById("current-view-badge");
  const labelMap = {
    all: "All Requests",
    pending: "Pending Review",
    approved: "Approved",
    rejected: "Rejected"
  };
  badgeEl.textContent = `Displaying: ${labelMap[activeStatusFilter] || activeStatusFilter} (${filteredCount})`;
  badgeEl.className =
    activeStatusFilter === "pending"
      ? "status warn"
      : activeStatusFilter === "approved"
      ? "status ok"
      : activeStatusFilter === "rejected"
      ? "status bad"
      : "status info";
}

function renderPagination(totalItems) {
  const summaryEl = document.getElementById("pagination-summary");
  const controlsEl = document.getElementById("pagination-controls");
  controlsEl.innerHTML = "";

  if (totalItems === 0) {
    summaryEl.textContent = "Showing 0 of 0 requests";
    return;
  }

  const totalPages = Math.ceil(totalItems / pageSize);
  if (currentPage > totalPages) currentPage = totalPages;
  if (currentPage < 1) currentPage = 1;

  const startIdx = (currentPage - 1) * pageSize + 1;
  const endIdx = Math.min(currentPage * pageSize, totalItems);
  summaryEl.textContent = `Showing ${startIdx}–${endIdx} of ${totalItems} requests`;

  const prevBtn = document.createElement("button");
  prevBtn.type = "button";
  prevBtn.className = "page-btn";
  prevBtn.textContent = "‹ Prev";
  prevBtn.disabled = currentPage === 1;
  prevBtn.addEventListener("click", () => {
    if (currentPage > 1) {
      currentPage--;
      renderTable();
    }
  });
  controlsEl.appendChild(prevBtn);

  for (let p = 1; p <= totalPages; p++) {
    const pageBtn = document.createElement("button");
    pageBtn.type = "button";
    pageBtn.className = `page-btn ${p === currentPage ? "active" : ""}`;
    pageBtn.textContent = String(p);
    pageBtn.addEventListener("click", () => {
      currentPage = p;
      renderTable();
    });
    controlsEl.appendChild(pageBtn);
  }

  const nextBtn = document.createElement("button");
  nextBtn.type = "button";
  nextBtn.className = "page-btn";
  nextBtn.textContent = "Next ›";
  nextBtn.disabled = currentPage === totalPages;
  nextBtn.addEventListener("click", () => {
    if (currentPage < totalPages) {
      currentPage++;
      renderTable();
    }
  });
  controlsEl.appendChild(nextBtn);
}

function renderTable() {
  const levelFilter = document.getElementById("level-select").value;
  const agentFilter = document.getElementById("agent-select").value;
  const searchQuery = document.getElementById("search-input").value.trim().toLowerCase();
  document.getElementById("clear-search-btn").hidden = !searchQuery;

  const tbody = document.getElementById("approvals-tbody");
  tbody.innerHTML = "";

  const filtered = sortApprovals(approvals).filter((item) => {
    const s = normalizeStatus(item.status);
    const matchesStatus = activeStatusFilter === "all" || s === activeStatusFilter;
    const matchesLevel = levelFilter === "all" || item.level === levelFilter;
    const matchesAgent = agentFilter === "all" || item.agent === agentFilter;

    const matchesSearch =
      !searchQuery ||
      String(item.id).toLowerCase().includes(searchQuery) ||
      String(item.run_id).toLowerCase().includes(searchQuery) ||
      String(item.agent).toLowerCase().includes(searchQuery) ||
      String(item.action).toLowerCase().includes(searchQuery) ||
      String(item.affects).toLowerCase().includes(searchQuery) ||
      String(item.reason).toLowerCase().includes(searchQuery);

    return matchesStatus && matchesLevel && matchesAgent && matchesSearch;
  });

  updateKPIsAndBadge(filtered.length);
  renderPagination(filtered.length);

  if (filtered.length === 0) {
    tbody.innerHTML = `
      <tr>
        <td colspan="6" class="muted" style="text-align:center; padding:28px;">
          No approval requests match the selected filter or search query.
        </td>
      </tr>
    `;
    return;
  }

  const startIndex = (currentPage - 1) * pageSize;
  const pageItems = filtered.slice(startIndex, startIndex + pageSize);

  pageItems.forEach((item) => {
    const tr = document.createElement("tr");
    const s = normalizeStatus(item.status);
    const isPending = s === "pending";
    if (isPending && String(item.level).toUpperCase() === "L3") {
      tr.className = "pending-high-row";
    }

    const noteInfo = sessionNotes[item.id];
    const decisionHtml =
      !isPending && noteInfo
        ? `<div class="decision-inline ${s}">
             <strong>${escapeHTML(item.status)}</strong> (${escapeHTML(noteInfo.at)}): ${escapeHTML(noteInfo.note)}
           </div>`
        : "";

    tr.innerHTML = `
      <td>
        <div style="display:flex; align-items:center; gap:6px; flex-wrap:wrap;">
          <span class="code-pill">${escapeHTML(item.id)}</span>
          <span class="code-pill" title="run_id">${escapeHTML(item.run_id)}</span>
          <button type="button" class="action-title-btn" data-action="inspect" data-id="${escapeHTML(item.id)}">
            ${escapeHTML(item.action)}
          </button>
        </div>
        <div class="item-meta"><strong>Reason:</strong> ${escapeHTML(item.reason)}</div>
        ${decisionHtml}
      </td>
      <td>
        <span class="agent-tag">${escapeHTML(item.agent)}</span>
        <div class="item-meta" style="margin-top:6px;"><strong>Affects:</strong> ${escapeHTML(item.affects)}</div>
      </td>
      <td><span class="status ${getLevelBadgeClass(item.level)}">${escapeHTML(item.level)}</span></td>
      <td>
        <div>${escapeHTML(formatDateTime(item.proposed_at))}</div>
        <div class="item-meta" style="font-size:11.5px;">${escapeHTML(item.proposed_at)}</div>
      </td>
      <td><span class="status ${getStatusBadgeClass(item.status)}">${escapeHTML(item.status)}</span></td>
      <td>
        <div class="action-btns">
          <button type="button" class="btn sm" data-action="inspect" data-id="${escapeHTML(item.id)}">Inspect</button>
          <button type="button" class="btn sm ok-btn" data-action="approve" data-id="${escapeHTML(item.id)}" ${isPending ? "" : "disabled"}>Approve</button>
          <button type="button" class="btn sm danger-btn" data-action="reject" data-id="${escapeHTML(item.id)}" ${isPending ? "" : "disabled"}>Reject</button>
        </div>
      </td>
    `;
    tbody.appendChild(tr);
  });
}

function openInspectorModal(requestId) {
  const item = approvals.find((entry) => entry.id === requestId);
  if (!item) return;

  activeInspectId = requestId;
  const isPending = normalizeStatus(item.status) === "pending";

  document.getElementById("ins-title").textContent = item.action;
  document.getElementById("ins-sub").textContent = `id: ${item.id} • run_id: ${item.run_id}`;
  document.getElementById("ins-id").textContent = item.id;
  document.getElementById("ins-run-id").textContent = item.run_id;
  document.getElementById("ins-level").innerHTML = `<span class="status ${getLevelBadgeClass(item.level)}">${escapeHTML(item.level)}</span>`;
  document.getElementById("ins-status").innerHTML = `<span class="status ${getStatusBadgeClass(item.status)}">${escapeHTML(item.status)}</span>`;
  document.getElementById("ins-agent").textContent = item.agent;
  document.getElementById("ins-proposed-at").textContent = `${formatDateTime(item.proposed_at)} (${item.proposed_at})`;
  document.getElementById("ins-action").textContent = item.action;
  document.getElementById("ins-affects").textContent = item.affects;
  document.getElementById("ins-reason").textContent = item.reason;

  const auditWrap = document.getElementById("ins-audit-wrap");
  const noteInfo = sessionNotes[item.id];
  if (!isPending && noteInfo) {
    const auditBox = document.getElementById("ins-audit-box");
    auditBox.className = `audit-callout ${normalizeStatus(item.status)}`;
    document.getElementById("ins-audit-meta").textContent = `${item.status} at ${noteInfo.at}`;
    document.getElementById("ins-audit-note").textContent = noteInfo.note;
    auditWrap.hidden = false;
  } else {
    auditWrap.hidden = true;
  }

  document.getElementById("ins-footer-meta").textContent = isPending
    ? "Awaiting human reviewer decision"
    : `Status updated to ${item.status} (demo only)`;

  document.getElementById("ins-approve-btn").disabled = !isPending;
  document.getElementById("ins-reject-btn").disabled = !isPending;
  document.getElementById("inspector-modal").hidden = false;
}

function openDecisionModal(requestId, actionType) {
  const item = approvals.find((entry) => entry.id === requestId);
  if (!item || normalizeStatus(item.status) !== "pending") return;

  targetDecisionId = requestId;
  targetDecisionAction = actionType;

  const isApprove = actionType === "approved";
  const requiresNote = !isApprove;

  document.getElementById("dec-title").textContent = isApprove
    ? `Approve ${item.id} (${item.run_id})`
    : `Reject ${item.id} (${item.run_id})`;
  document.getElementById("dec-sub").textContent = `${item.agent} — ${item.level}`;

  const outcomeBox = document.getElementById("dec-outcome-box");
  outcomeBox.className = `decision-outcome-box ${isApprove ? "approve" : "reject"}`;
  document.getElementById("dec-outcome-label").textContent = "Proposed Action & Target";
  document.getElementById("dec-outcome-text").textContent = `${item.action} (Affects: ${item.affects})`;

  const warningBox = document.getElementById("dec-warning-box");
  if (!isApprove) {
    warningBox.className = "high-risk-alert danger";
    document.getElementById("dec-warning-title").textContent = "⚠️ Rejection Reason Required";
    document.getElementById("dec-warning-desc").textContent = "Please write a short reason (at least 10 characters) explaining why this action is rejected.";
    warningBox.hidden = false;
  } else {
    warningBox.hidden = true;
  }

  document.getElementById("dec-note-required").hidden = !requiresNote;
  const noteInput = document.getElementById("dec-note-input");
  noteInput.value = "";
  noteInput.placeholder = requiresNote
    ? "Required (min 10 chars): Explain why you are rejecting this request..."
    : "Optional: Add a short note...";

  document.getElementById("dec-confirm-check").checked = false;
  const submitBtn = document.getElementById("dec-submit-btn");
  submitBtn.className = isApprove ? "btn ok-btn" : "btn danger-btn";
  submitBtn.textContent = isApprove ? "Confirm Approval" : "Confirm Rejection";

  document.getElementById("dec-error").hidden = true;
  document.getElementById("decision-modal").hidden = false;
  noteInput.focus();
}

function submitDecision() {
  const item = approvals.find((entry) => entry.id === targetDecisionId);
  if (!item || !targetDecisionAction) return;

  const isApprove = targetDecisionAction === "approved";
  const noteText = document.getElementById("dec-note-input").value.trim();
  const isChecked = document.getElementById("dec-confirm-check").checked;
  const errorEl = document.getElementById("dec-error");

  if (!isApprove && noteText.length < 10) {
    errorEl.textContent = "Please enter a clear rejection reason (at least 10 characters).";
    errorEl.hidden = false;
    document.getElementById("dec-note-input").focus();
    return;
  }

  if (!isChecked) {
    errorEl.textContent = "Please tick the confirmation checkbox before submitting.";
    errorEl.hidden = false;
    return;
  }

  item.status = targetDecisionAction;
  sessionNotes[item.id] = {
    at: formatDateTime(new Date().toISOString()),
    note: noteText || (isApprove ? "Approved by reviewer." : "Rejected by reviewer.")
  };

  showFeedback(`${isApprove ? "Approved" : "Rejected"} ${item.id} (${item.action}) in this preview session.`);
  closeDecisionModal();
  renderTable();
}

function closeInspectorModal() {
  document.getElementById("inspector-modal").hidden = true;
  activeInspectId = null;
}

function closeDecisionModal() {
  document.getElementById("decision-modal").hidden = true;
  targetDecisionId = null;
  targetDecisionAction = null;
}

// Event delegation for table row buttons
document.getElementById("approvals-tbody").addEventListener("click", (event) => {
  const btn = event.target.closest("[data-action]");
  if (!btn || btn.disabled) return;
  const { action, id } = btn.dataset;
  if (action === "inspect") openInspectorModal(id);
  else if (action === "approve") openDecisionModal(id, "approved");
  else if (action === "reject") openDecisionModal(id, "rejected");
});

document.getElementById("close-inspector-btn").addEventListener("click", closeInspectorModal);
document.getElementById("ins-approve-btn").addEventListener("click", () => {
  if (!activeInspectId) return;
  const id = activeInspectId;
  closeInspectorModal();
  openDecisionModal(id, "approved");
});
document.getElementById("ins-reject-btn").addEventListener("click", () => {
  if (!activeInspectId) return;
  const id = activeInspectId;
  closeInspectorModal();
  openDecisionModal(id, "rejected");
});

document.getElementById("dec-cancel-btn").addEventListener("click", closeDecisionModal);
document.getElementById("dec-submit-btn").addEventListener("click", submitDecision);

document.getElementById("inspector-modal").addEventListener("click", (e) => {
  if (e.target.id === "inspector-modal") closeInspectorModal();
});
document.getElementById("decision-modal").addEventListener("click", (e) => {
  if (e.target.id === "decision-modal") closeDecisionModal();
});
document.addEventListener("keydown", (e) => {
  if (e.key === "Escape") {
    closeInspectorModal();
    closeDecisionModal();
  }
});

document.querySelectorAll(".kpi-card").forEach((card) => {
  card.addEventListener("click", () => {
    activeStatusFilter = card.dataset.filter;
    currentPage = 1;
    renderTable();
  });
});

document.getElementById("level-select").addEventListener("change", () => {
  currentPage = 1;
  renderTable();
});
document.getElementById("agent-select").addEventListener("change", () => {
  currentPage = 1;
  renderTable();
});
document.getElementById("search-input").addEventListener("input", () => {
  currentPage = 1;
  renderTable();
});
document.getElementById("clear-search-btn").addEventListener("click", () => {
  document.getElementById("search-input").value = "";
  currentPage = 1;
  renderTable();
});
document.getElementById("page-size-select").addEventListener("change", (e) => {
  pageSize = Number(e.target.value) || 5;
  currentPage = 1;
  renderTable();
});

loadApprovals();