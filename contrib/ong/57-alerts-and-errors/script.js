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
/*
  Task #57: Alerts and Errors Monitoring Script
  Business Logic Rules & Error Handling:
  1. Priority Sorting: Unresolved alerts (Open / Investigating) appear before Resolved alerts,
     ranked by Severity (Critical > Warning > Info) and newest timestamp first.
  2. Status Lifecycle & Instant Inspection:
     - Clicking "Investigate" transitions an Open alert to Investigating (purple theme)
       and immediately opens its diagnostic stack trace modal.
     - Investigating alerts keep a clickable purple "🔎 Investigating" button to reopen logs anytime.
  3. Critical Alert Resolution Safeguard: Resolving any alert requires a resolution category,
     a >= 10 character note, and a confirmation checkbox; Critical errors show an extra red warning.
  4. Local file:// fallback & XSS escaping (escapeHTML) for safe rendering.
*/

const FALLBACK_ALERTS = [
  {
    id: "ALT-901",
    code: "ERR_LLM_429",
    title: "OpenRouter Free Tier Rate Limit Exceeded",
    service: "LLM Gateway",
    severity: "Critical",
    status: "Open",
    occurredAt: "2026-11-26 11:42",
    description: "The OpenRouter API returned HTTP 429 (Too Many Requests) during career advice generation. System automatically switched to local sample data fallback.",
    trace: "POST https://openrouter.ai/api/v1/chat/completions -> 429 Too Many Requests\n  at app/llm/client.py:114 in request_completion()\n  Fallback triggered: serving cached sample response (OPENROUTER_FALLBACK=true)",
    resolutionNote: ""
  },
  {
    id: "ALT-902",
    code: "SEC_RBAC_403",
    title: "Unauthorized Admin Route Access Attempt Blocked",
    service: "Auth & Security",
    severity: "Critical",
    status: "Open",
    occurredAt: "2026-11-26 10:15",
    description: "A logged-in Job Seeker token (user_id=412) attempted 5 consecutive POST requests to /api/admin/models/deploy. Middleware rejected all requests with 403 Forbidden.",
    trace: "POST /api/admin/models/deploy -> 403 Forbidden\n  role='Job Seeker' lacks required scope='admin:write'\n  IP: 175.139.xx.xx | Security test trigger (#65 aligned)",
    resolutionNote: ""
  },
  {
    id: "ALT-903",
    code: "ERR_PDF_CORRUPT",
    title: "pdfplumber Failed to Parse Encrypted Resume PDF",
    service: "Resume X-Ray",
    severity: "Warning",
    status: "Investigating",
    occurredAt: "2026-11-26 09:28",
    description: "Seeker uploaded a password-protected PDF resume. Layout analyzer (#62) caught PDFSyntaxError and returned a friendly validation message to the user.",
    trace: "pdfminer.pdfdocument.PDFPasswordIncorrect\n  at app/services/layout.py:47 in inspect_resume_layout()\n  Handled gracefully -> HTTP 422 Unprocessable Entity",
    resolutionNote: ""
  },
  {
    id: "ALT-904",
    code: "WARN_AI_LATENCY",
    title: "Suspicious Job Detection Inference Latency Spike",
    service: "AI Pipeline",
    severity: "Warning",
    status: "Open",
    occurredAt: "2026-11-25 22:10",
    description: "Random Forest model v1.2-prod took 2,480ms (threshold: 1,000ms) while batch-scoring 45 newly submitted recruiter job posts.",
    trace: "app/ml/predict.py:82 -> batch_score_jobs(n=45)\n  elapsed_ms=2480 (p95 threshold=1000ms)\n  Recommendation: enable TF-IDF vectorizer caching",
    resolutionNote: ""
  },
  {
    id: "ALT-905",
    code: "ERR_FASTAPI_500",
    title: "Unhandled JSON Decode Error on Sample Store Reload",
    service: "FastAPI Backend",
    severity: "Critical",
    status: "Investigating",
    occurredAt: "2026-11-25 18:04",
    description: "A trailing comma in sample_data.json caused store.py reload to fail during local testing.",
    trace: "json.decoder.JSONDecodeError: Expecting property name enclosed in double quotes: line 84\n  at contrib/_starter_api/store.py:19 in load_store()",
    resolutionNote: ""
  },
  {
    id: "ALT-906",
    code: "WARN_MISSING_KEY",
    title: "OPENROUTER_API_KEY Not Found in .env (Fallback Active)",
    service: "LLM Gateway",
    severity: "Warning",
    status: "Open",
    occurredAt: "2026-11-25 14:30",
    description: "Backend started without an OpenRouter key in local .env. Running safely in offline sample-data mode as required by project guidelines.",
    trace: "app/core/config.py:31 -> OPENROUTER_API_KEY is empty\n  Mode switched: SAMPLE_DATA_ONLY=True (No external LLM calls will be made)",
    resolutionNote: ""
  },
  {
    id: "ALT-907",
    code: "WARN_PII_REDACT",
    title: "PII Redaction Filter Triggered Before LLM Call",
    service: "Auth & Security",
    severity: "Info",
    status: "Open",
    occurredAt: "2026-11-25 11:12",
    description: "Detected Malaysian IC number pattern and personal phone number in uploaded draft resume; redact.py masked sensitive tokens before LLM evaluation.",
    trace: "app/llm/redact.py:52 -> Masked 1 NRIC pattern, 1 phone number, 1 personal email\n  Action: Proceeded safely with redacted text",
    resolutionNote: ""
  },
  {
    id: "ALT-908",
    code: "INFO_MODEL_SYNC",
    title: "AI Model Registry Checksum Verified on Startup",
    service: "AI Pipeline",
    severity: "Info",
    status: "Resolved",
    occurredAt: "2026-11-24 20:00",
    description: "All 3 active production models (#61 Fraud Detector, #62 Layout Analyzer, Role Fit Matcher) passed SHA-256 integrity checks.",
    trace: "app/ml/registry.py:44 -> 3/3 active artifacts verified OK",
    resolutionNote: "Root cause fixed & verified — Automated startup health check completed with zero warnings."
  },
  {
    id: "ALT-909",
    code: "ERR_CORS_BLOCK",
    title: "CORS Preflight Rejected from Localhost Port 5500",
    service: "FastAPI Backend",
    severity: "Warning",
    status: "Resolved",
    occurredAt: "2026-11-24 16:45",
    description: "Frontend HTML page opened via Live Server (port 5500) failed preflight OPTIONS check against FastAPI backend on port 8000.",
    trace: "OPTIONS /api/companies -> 400 Disallowed CORS origin: http://127.0.0.1:5500\n  at app/main.py:24",
    resolutionNote: "Root cause fixed & verified — Added http://127.0.0.1:5500 and http://localhost:5500 to FastAPI CORSMiddleware allow_origins."
  },
  {
    id: "ALT-910",
    code: "WARN_PDF_OCR",
    title: "Image-Only Scanned Resume Detected (Zero Extractable Text)",
    service: "Resume X-Ray",
    severity: "Warning",
    status: "Resolved",
    occurredAt: "2026-11-24 13:18",
    description: "pdfplumber extracted 0 characters from an image-based Canva PDF resume. Prompted user to export a text-selectable PDF.",
    trace: "app/services/resume_text.py:66 -> total_chars=0 across 2 pages\n  Returned layout flag: IMAGE_ONLY_PDF",
    resolutionNote: "Root cause fixed & verified — Added user guidance banner in Resume X-Ray recommending standard text-layer PDF export."
  },
  {
    id: "ALT-911",
    code: "ERR_DB_TIMEOUT",
    title: "Database Connection Pool Timeout During Seed Script",
    service: "FastAPI Backend",
    severity: "Critical",
    status: "Resolved",
    occurredAt: "2026-11-23 19:50",
    description: "Catalog seeding script timed out after 30s while bulk-inserting 110 Malaysian roles.",
    trace: "TimeoutError: QueuePool limit of size 5 overflow 10 reached\n  at app/catalog/seed.py:210",
    resolutionNote: "Root cause fixed & verified — Batched inserts in chunks of 25 rows and closed idle sessions cleanly."
  },
  {
    id: "ALT-912",
    code: "INFO_KEEPALIVE",
    title: "GitHub Actions Keep-Alive Health Ping Succeeded",
    service: "FastAPI Backend",
    severity: "Info",
    status: "Resolved",
    occurredAt: "2026-11-23 08:00",
    description: "Scheduled workflow pinged /api/health endpoint and received 200 OK in 112ms.",
    trace: "GET /api/health -> 200 OK (112ms) | workflow: .github/workflows/keep-alive.yml",
    resolutionNote: "False positive / transient network timeout — Routine scheduled health check logged for uptime record."
  }
];

// Application state
let alerts = [];
let activeKpiFilter = "all"; // 'all' | 'Critical' | 'Active' | 'Resolved'
let currentPage = 1;
let pageSize = 5;
let activeDetailAlertId = null;
let targetResolveAlertId = null;

/**
 * Escape HTML special characters to prevent XSS injection.
 */
function escapeHTML(str) {
  return String(str || "")
    .replace(/&/g, "&amp;")
    .replace(/</g, "&lt;")
    .replace(/>/g, "&gt;")
    .replace(/"/g, "&quot;")
    .replace(/'/g, "&#39;");
}

/**
 * Show a status or error message in the bottom feedback bar.
 */
function showFeedback(text, isError = false) {
  const msgEl = document.getElementById("message");
  msgEl.textContent = text;
  msgEl.style.color = isError ? "var(--bad)" : "var(--sub)";
}

/**
 * Load alerts from mock/alerts.json (or future #60 FastAPI endpoint).
 * Falls back gracefully to FALLBACK_ALERTS when opened via file:// in Chrome.
 */
async function loadAlerts() {
  try {
    const response = await fetch("mock/alerts.json");
    if (!response.ok) throw new Error(`HTTP ${response.status}`);
    const data = await response.json();
    if (!Array.isArray(data)) throw new Error("Invalid JSON array");
    alerts = data;
  } catch (error) {
    alerts = structuredClone(FALLBACK_ALERTS);
  }
  renderAlertsTable();
}

/**
 * Priority sorting helper: Unresolved first -> Critical > Warning > Info -> newest first.
 */
function sortAlertsByPriority(list) {
  const statusWeight = { Open: 1, Investigating: 2, Resolved: 3 };
  const sevWeight = { Critical: 1, Warning: 2, Info: 3 };

  return [...list].sort((a, b) => {
    const swDiff = (statusWeight[a.status] || 9) - (statusWeight[b.status] || 9);
    if (swDiff !== 0) return swDiff;

    const sevDiff = (sevWeight[a.severity] || 9) - (sevWeight[b.severity] || 9);
    if (sevDiff !== 0) return sevDiff;

    return String(b.occurredAt).localeCompare(String(a.occurredAt));
  });
}

/**
 * Update the 4 clickable KPI cards and active indicator pill.
 */
function updateKPIsAndActiveCard(filteredCount) {
  const activeCriticalCount = alerts.filter((a) => a.severity === "Critical" && a.status !== "Resolved").length;
  const openOrInvCount = alerts.filter((a) => a.status === "Open" || a.status === "Investigating").length;
  const resolvedCount = alerts.filter((a) => a.status === "Resolved").length;

  document.getElementById("stat-total").textContent = alerts.length;
  document.getElementById("stat-critical").textContent = activeCriticalCount;
  document.getElementById("stat-open").textContent = openOrInvCount;
  document.getElementById("stat-resolved").textContent = resolvedCount;

  // Highlight selected KPI card
  document.querySelectorAll(".kpi-card").forEach((card) => {
    const isSelected = card.dataset.filter === activeKpiFilter;
    card.classList.toggle("active", isSelected);
    card.setAttribute("aria-selected", isSelected ? "true" : "false");
  });

  // Update "Displaying: ..." pill
  const badgeEl = document.getElementById("current-view-badge");
  const labelMap = {
    all: "All Alerts & Errors",
    Critical: "Active Critical Errors",
    Active: "Open & Investigating",
    Resolved: "Resolved Alerts"
  };
  badgeEl.textContent = `Displaying: ${labelMap[activeKpiFilter] || activeKpiFilter} (${filteredCount})`;
  badgeEl.className =
    activeKpiFilter === "Critical"
      ? "status bad"
      : activeKpiFilter === "Active"
      ? "status warn"
      : activeKpiFilter === "Resolved"
      ? "status ok"
      : "status info";
}

/**
 * Render numbered pagination buttons (Prev, 1, 2, 3..., Next).
 */
function renderPagination(totalItems) {
  const summaryEl = document.getElementById("pagination-summary");
  const controlsEl = document.getElementById("pagination-controls");
  controlsEl.innerHTML = "";

  if (totalItems === 0) {
    summaryEl.textContent = "Showing 0 of 0 alerts";
    return;
  }

  const totalPages = Math.ceil(totalItems / pageSize);
  if (currentPage > totalPages) currentPage = totalPages;
  if (currentPage < 1) currentPage = 1;

  const startIdx = (currentPage - 1) * pageSize + 1;
  const endIdx = Math.min(currentPage * pageSize, totalItems);
  summaryEl.textContent = `Showing ${startIdx}–${endIdx} of ${totalItems} alerts`;

  const prevBtn = document.createElement("button");
  prevBtn.type = "button";
  prevBtn.className = "page-btn";
  prevBtn.textContent = "‹ Prev";
  prevBtn.disabled = currentPage === 1;
  prevBtn.addEventListener("click", () => {
    if (currentPage > 1) {
      currentPage--;
      renderAlertsTable();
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
      renderAlertsTable();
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
      renderAlertsTable();
    }
  });
  controlsEl.appendChild(nextBtn);
}

/**
 * Return the CSS badge class for Severity labels (Critical=red, Warning=amber, Info=blue).
 */
function getSeverityClass(severity) {
  if (severity === "Critical") return "bad";
  if (severity === "Warning") return "warn";
  return "info";
}

/**
 * Return the CSS badge class for Status labels (Open=amber, Investigating=purple, Resolved=green).
 */
function getStatusClass(status) {
  if (status === "Resolved") return "ok";
  if (status === "Investigating") return "investigating";
  return "warn";
}

/**
 * Render the Alerts and Errors table with priority sorting, filtering, search, and pagination.
 */
function renderAlertsTable() {
  const sevFilter = document.getElementById("severity-select").value;
  const serviceFilter = document.getElementById("service-select").value;
  const searchQuery = document.getElementById("search-input").value.trim().toLowerCase();
  document.getElementById("clear-search-btn").hidden = !searchQuery;

  const tbody = document.getElementById("alerts-tbody");
  tbody.innerHTML = "";

  const sorted = sortAlertsByPriority(alerts);

  const filtered = sorted.filter((item) => {
    // 1. KPI Card Filter
    let matchesCard = true;
    if (activeKpiFilter === "Critical") matchesCard = item.severity === "Critical" && item.status !== "Resolved";
    else if (activeKpiFilter === "Active") matchesCard = item.status === "Open" || item.status === "Investigating";
    else if (activeKpiFilter === "Resolved") matchesCard = item.status === "Resolved";

    // 2. Dropdown filters
    const matchesSev = sevFilter === "all" || item.severity === sevFilter;
    const matchesService = serviceFilter === "all" || item.service === serviceFilter;

    // 3. Search input filter
    const matchesSearch =
      !searchQuery ||
      item.id.toLowerCase().includes(searchQuery) ||
      item.code.toLowerCase().includes(searchQuery) ||
      item.title.toLowerCase().includes(searchQuery) ||
      item.service.toLowerCase().includes(searchQuery) ||
      item.description.toLowerCase().includes(searchQuery);

    return matchesCard && matchesSev && matchesService && matchesSearch;
  });

  updateKPIsAndActiveCard(filtered.length);
  renderPagination(filtered.length);

  if (filtered.length === 0) {
    tbody.innerHTML = `
      <tr>
        <td colspan="6" class="muted" style="text-align:center; padding:28px;">
          No system alerts or error logs match your selected filter.
        </td>
      </tr>
    `;
    return;
  }

  const startIndex = (currentPage - 1) * pageSize;
  const pageItems = filtered.slice(startIndex, startIndex + pageSize);

  pageItems.forEach((item) => {
    const tr = document.createElement("tr");
    const isResolved = item.status === "Resolved";
    const isInvestigating = item.status === "Investigating";

    const resolutionHtml =
      isResolved && item.resolutionNote
        ? `<div class="resolution-inline"><strong>Resolution:</strong> ${escapeHTML(item.resolutionNote)}</div>`
        : "";

    // Distinct button styling per status: Indigo (Investigate) -> Purple (Investigating) -> Neutral (View Log)
    const inspectActionHtml = isResolved
      ? `<button type="button" class="btn sm" onclick="openDetailModal('${escapeHTML(item.id)}')">View Log</button>`
      : isInvestigating
      ? `<button type="button" class="btn sm inv-active-btn" onclick="openDetailModal('${escapeHTML(item.id)}')">🔎 Investigating</button>`
      : `<button type="button" class="btn sm inv-btn" onclick="markInvestigating('${escapeHTML(item.id)}')">Investigate</button>`;

    tr.innerHTML = `
      <td>
        <div style="display:flex; align-items:center; gap:8px; flex-wrap:wrap;">
          <span class="code-pill">${escapeHTML(item.code)}</span>
          <button type="button" class="alert-title-btn" onclick="openDetailModal('${escapeHTML(item.id)}')">
            ${escapeHTML(item.title)}
          </button>
        </div>
        <div class="alert-meta">${escapeHTML(item.id)} • ${escapeHTML(item.description)}</div>
        ${resolutionHtml}
      </td>
      <td><span class="status ${getSeverityClass(item.severity)}">${escapeHTML(item.severity)}</span></td>
      <td><span class="service-tag">${escapeHTML(item.service)}</span></td>
      <td style="white-space:nowrap;">${escapeHTML(item.occurredAt)}</td>
      <td><span class="status ${getStatusClass(item.status)}">${escapeHTML(item.status)}</span></td>
      <td>
        <div class="action-btns">
          ${inspectActionHtml}
          <button type="button" class="btn sm ok-btn" ${isResolved ? "disabled" : ""} onclick="openResolveModal('${escapeHTML(item.id)}')">
            ${isResolved ? "Resolved ✓" : "Resolve"}
          </button>
        </div>
      </td>
    `;
    tbody.appendChild(tr);
  });
}

/**
 * Transition an Open alert to Investigating status and immediately open its diagnostic log modal.
 */
window.markInvestigating = function (alertId) {
  const item = alerts.find((a) => a.id === alertId);
  if (!item) {
    showFeedback(`Error: Alert "${alertId}" not found.`, true);
    return;
  }
  if (item.status === "Resolved") {
    showFeedback(`Alert "${alertId}" is already resolved.`, true);
    return;
  }

  item.status = "Investigating";
  showFeedback(`🔎 Marked ${item.id} (${item.code}) as Investigating and opened diagnostic log.`);
  renderAlertsTable();

  // Open the error detail modal right away so the admin can inspect the stack trace immediately
  openDetailModal(alertId);
};

/**
 * Open the Alert & Stack Trace Details Inspector Modal.
 */
window.openDetailModal = function (alertId) {
  const item = alerts.find((a) => a.id === alertId);
  if (!item) return;

  activeDetailAlertId = alertId;
  document.getElementById("det-title").textContent = item.title;
  document.getElementById("det-sub").textContent = `Alert ID: ${item.id}`;
  document.getElementById("det-code").textContent = item.code;
  document.getElementById("det-service").textContent = item.service;
  document.getElementById("det-severity").innerHTML = `<span class="status ${getSeverityClass(item.severity)}">${escapeHTML(item.severity)}</span>`;
  document.getElementById("det-status").innerHTML = `<span class="status ${getStatusClass(item.status)}">${escapeHTML(item.status)}</span>`;
  document.getElementById("det-description").textContent = item.description;
  document.getElementById("det-trace").textContent = item.trace;
  document.getElementById("det-timestamp").textContent = `Occurred at: ${item.occurredAt}`;

  const resWrap = document.getElementById("det-resolution-wrap");
  if (item.resolutionNote) {
    document.getElementById("det-resolution-text").textContent = item.resolutionNote;
    resWrap.hidden = false;
  } else {
    resWrap.hidden = true;
  }

  const invBtn = document.getElementById("det-investigate-btn");
  if (item.status === "Open") {
    invBtn.disabled = false;
    invBtn.textContent = "Mark Investigating";
  } else if (item.status === "Investigating") {
    invBtn.disabled = true;
    invBtn.textContent = "🔎 Investigating";
  } else {
    invBtn.disabled = true;
    invBtn.textContent = "Investigated ✓";
  }

  document.getElementById("det-resolve-btn").disabled = item.status === "Resolved";

  document.getElementById("detail-modal").hidden = false;
};

document.getElementById("close-detail-btn").addEventListener("click", () => {
  document.getElementById("detail-modal").hidden = true;
  activeDetailAlertId = null;
});

document.getElementById("det-investigate-btn").addEventListener("click", () => {
  if (!activeDetailAlertId) return;
  markInvestigating(activeDetailAlertId);
});

document.getElementById("det-resolve-btn").addEventListener("click", () => {
  if (!activeDetailAlertId) return;
  const id = activeDetailAlertId;
  document.getElementById("detail-modal").hidden = true;
  openResolveModal(id);
});

/**
 * Open Resolve Alert Confirmation Modal with mandatory resolution note and Critical warning.
 */
window.openResolveModal = function (alertId) {
  const item = alerts.find((a) => a.id === alertId);
  if (!item || item.status === "Resolved") return;

  targetResolveAlertId = alertId;
  document.getElementById("resolve-modal-sub").textContent = `${item.id} (${item.code}) — ${item.title}`;
  document.getElementById("critical-resolve-warning").hidden = item.severity !== "Critical";
  document.getElementById("resolve-note-input").value = "";
  document.getElementById("resolve-confirm-check").checked = false;
  document.getElementById("resolve-error").hidden = true;
  document.getElementById("resolve-modal").hidden = false;
  document.getElementById("resolve-note-input").focus();
};

document.getElementById("cancel-resolve-btn").addEventListener("click", () => {
  document.getElementById("resolve-modal").hidden = true;
  targetResolveAlertId = null;
});

document.getElementById("confirm-resolve-btn").addEventListener("click", () => {
  const item = alerts.find((a) => a.id === targetResolveAlertId);
  if (!item) return;

  const category = document.getElementById("resolve-category").value;
  const details = document.getElementById("resolve-note-input").value.trim();
  const isChecked = document.getElementById("resolve-confirm-check").checked;
  const errorEl = document.getElementById("resolve-error");

  // Error handling: enforce meaningful resolution details (>= 10 characters)
  if (details.length < 10) {
    errorEl.textContent = "Please enter a clear resolution explanation (at least 10 characters).";
    errorEl.hidden = false;
    document.getElementById("resolve-note-input").focus();
    return;
  }

  if (!isChecked) {
    errorEl.textContent = "Please tick the confirmation checkbox before resolving this alert.";
    errorEl.hidden = false;
    return;
  }

  item.status = "Resolved";
  item.resolutionNote = `${category} — ${details}`;
  showFeedback(`✅ Resolved ${item.id} (${item.code}). Resolution logged in audit trail.`);

  document.getElementById("resolve-modal").hidden = true;
  targetResolveAlertId = null;
  renderAlertsTable();
});

// Close modals on Escape key
document.addEventListener("keydown", (event) => {
  if (event.key === "Escape") {
    document.getElementById("detail-modal").hidden = true;
    document.getElementById("resolve-modal").hidden = true;
  }
});

// Bind clickable KPI cards
document.querySelectorAll(".kpi-card").forEach((card) => {
  card.addEventListener("click", () => {
    activeKpiFilter = card.dataset.filter;
    currentPage = 1;
    renderAlertsTable();
  });
});

// Bind dropdown filters, search, clear button, and page size selector
document.getElementById("severity-select").addEventListener("change", () => {
  currentPage = 1;
  renderAlertsTable();
});

document.getElementById("service-select").addEventListener("change", () => {
  currentPage = 1;
  renderAlertsTable();
});

document.getElementById("search-input").addEventListener("input", () => {
  currentPage = 1;
  renderAlertsTable();
});

document.getElementById("clear-search-btn").addEventListener("click", () => {
  document.getElementById("search-input").value = "";
  currentPage = 1;
  renderAlertsTable();
});

document.getElementById("page-size-select").addEventListener("change", (event) => {
  pageSize = Number(event.target.value) || 5;
  currentPage = 1;
  renderAlertsTable();
});

// Initialize page
loadAlerts();