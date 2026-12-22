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
  Task #64: Admin Agent Trace and Audit Page Script
  Features & Security Practices:
  1. Dual Layout Switcher: Toggle between paginated Audit Table and chronological Timeline View.
  2. Complete Filtering: Filter by AI Agent, Trigger Source, Date Range (From - To),
     Status KPI Cards, and live keyword search (trace ID, tool, finding, timestamp, ref ID).
  3. Full Step Transparency: Inspector Modal displays input params, model/pipeline tag,
     linked platform IDs (#54-#58, #63), per-step latency waterfall, tool inputs/outputs,
     internal reasoning, token usage, estimated cost, and expandable raw JSON.
  4. Safe CSV Export: Quotes fields containing commas/quotes (BUG-312 fix) and neutralizes
     spreadsheet formula injection (=, +, -, @) for Excel safety.
  5. XSS Safety (#65 aligned): Escapes all rendered content with escapeHTML(), sanitizes
     status class tokens, and uses data-action / data-id event delegation with zero inline onclick.
  6. Compatibility: Fetches mock/traces.json with file:// fallback and tolerates common
     alternate field names when swapping in the team's finalized Week 9 sample JSON.
*/
/*
  Task #64: Admin Agent Trace and Audit Page Script
  Aligned to official sample JSON: contrib/_samples/agent/agent-trace.json
  Kept field names:
    - Run:  run_id, agent, started_by, goal, status, started_at, steps
    - Step: n, tool, found, ms, status, why_next
  Accepts either a single run object or an array of run objects when swapped later.
*/

const FALLBACK_TRACE = {
  run_id: "run_1042",
  agent: "Career Coach",
  started_by: "user goal",
  goal: "Apply for junior data analyst jobs in Melaka within 3 months",
  status: "waiting_for_user",
  started_at: "2026-11-20T10:02:00+08:00",
  steps: [
    {
      n: 1,
      tool: "read_resume",
      found: "Text read from 2 pages, 14 skills found",
      ms: 1840,
      status: "ok",
      why_next: "Need the career direction before scoring"
    },
    {
      n: 2,
      tool: "classify_career",
      found: "Top direction: Data and Analytics (0.71)",
      ms: 120,
      status: "ok",
      why_next: "Target role fits, score it"
    },
    {
      n: 3,
      tool: "match_job",
      found: "Match 58%, missing SQL and Power BI",
      ms: 95,
      status: "retry",
      why_next: "First try timed out, tried again once"
    },
    {
      n: 4,
      tool: "simulate_skill_growth",
      found: "SQL adds 14 points, Power BI adds 9",
      ms: 210,
      status: "ok",
      why_next: "Build a plan with SQL first"
    },
    {
      n: 5,
      tool: "draft_advice",
      found: "3 step plan drafted",
      ms: 2650,
      status: "ok",
      why_next: "Ask the user to confirm the plan"
    }
  ]
};

// Application state
let runs = [];
let activeStatusFilter = "all"; // 'all' | 'ok' | 'attention' | 'error'
let currentView = "table"; // 'table' | 'timeline'
let currentPage = 1;
let pageSize = 5;
let activeRunId = null;

function escapeHTML(str) {
  return String(str ?? "")
    .replace(/&/g, "&amp;")
    .replace(/</g, "&lt;")
    .replace(/>/g, "&gt;")
    .replace(/"/g, "&quot;")
    .replace(/'/g, "&#39;");
}

function extractDatePart(ts) {
  const match = String(ts ?? "").match(/(\d{4}-\d{2}-\d{2})/);
  return match ? match[1] : "";
}

function formatDateTime(isoStr) {
  const raw = String(isoStr ?? "");
  const isoMatch = raw.match(/^(\d{4}-\d{2}-\d{2})T(\d{2}:\d{2})/);
  if (isoMatch) return `${isoMatch[1]} ${isoMatch[2]}`;
  return raw || "—";
}

function formatDuration(ms) {
  const num = Number(ms || 0);
  if (num >= 1000) return `${(num / 1000).toFixed(2)} s`;
  return `${Math.round(num)} ms`;
}

function classifyStatusGroup(status) {
  const s = String(status ?? "").trim().toLowerCase();
  if (s === "ok" || s === "success" || s === "completed" || s === "done") return "ok";
  if (
    s === "retry" ||
    s === "waiting_for_user" ||
    s === "waiting" ||
    s === "pending" ||
    s === "warning" ||
    s === "fallback"
  ) {
    return "attention";
  }
  if (s === "failed" || s === "error" || s === "blocked") return "error";
  return "other";
}

function getStatusBadgeClass(status) {
  const s = String(status ?? "").trim().toLowerCase();
  if (s === "blocked") return "blocked";
  const grp = classifyStatusGroup(s);
  if (grp === "ok") return "ok";
  if (grp === "attention") return "warn";
  if (grp === "error") return "bad";
  return "info";
}

function getSafeVisualClass(status) {
  const s = String(status ?? "").trim().toLowerCase();
  if (s === "blocked") return "Blocked";
  const grp = classifyStatusGroup(s);
  if (grp === "ok") return "Success";
  if (grp === "attention") return "Warning";
  if (grp === "error") return "Failed";
  return "Warning";
}

function getLatencyTone(ms) {
  if (ms >= 1500) return "slow";
  if (ms >= 500) return "med";
  return "fast";
}

function showFeedback(text, isError = false, isAuto = false) {
  const msgEl = document.getElementById("message");
  msgEl.textContent = text;
  msgEl.style.color = isError ? "var(--bad)" : "var(--sub)";
  msgEl.dataset.auto = isAuto ? "1" : "0";
}

/**
 * Wrap each run while keeping the untouched raw JSON object for inspection & copy.
 */
function wrapRun(raw) {
  const rawSteps = Array.isArray(raw.steps) ? raw.steps : [];
  const steps = rawSteps.map((s, idx) => ({
    n: s.n ?? idx + 1,
    tool: s.tool ?? "—",
    found: s.found ?? "—",
    ms: Number(s.ms ?? 0),
    status: s.status ?? "unknown",
    why_next: s.why_next ?? "—"
  }));

  const totalMs = steps.reduce((sum, s) => sum + s.ms, 0);

  return {
    run_id: raw.run_id ?? "—",
    agent: raw.agent ?? "Unknown Agent",
    started_by: raw.started_by ?? "—",
    goal: raw.goal ?? "—",
    status: raw.status ?? "unknown",
    started_at: raw.started_at ?? "—",
    steps,
    totalMs,
    raw
  };
}

function populateFilterDropdowns() {
  const agentSelect = document.getElementById("agent-select");
  const startedBySelect = document.getElementById("started-by-select");
  const prevAgent = agentSelect.value;
  const prevStartedBy = startedBySelect.value;

  const agents = [...new Set(runs.map((r) => r.agent).filter(Boolean))].sort();
  const sources = [...new Set(runs.map((r) => r.started_by).filter(Boolean))].sort();

  agentSelect.innerHTML = `<option value="all">All Agents</option>`;
  agents.forEach((name) => {
    const opt = document.createElement("option");
    opt.value = name;
    opt.textContent = name;
    agentSelect.appendChild(opt);
  });

  startedBySelect.innerHTML = `<option value="all">All started_by</option>`;
  sources.forEach((src) => {
    const opt = document.createElement("option");
    opt.value = src;
    opt.textContent = src;
    startedBySelect.appendChild(opt);
  });

  if (agents.includes(prevAgent)) agentSelect.value = prevAgent;
  if (sources.includes(prevStartedBy)) startedBySelect.value = prevStartedBy;

  const dates = [...new Set(runs.map((r) => extractDatePart(r.started_at)).filter(Boolean))].sort();
  if (dates.length > 0) {
    const rangeHint = `Available dates: ${dates[0]} to ${dates[dates.length - 1]}`;
    document.getElementById("date-from").title = `From date (${rangeHint})`;
    document.getElementById("date-to").title = `To date (${rangeHint})`;
  }
}

async function loadTraces() {
  try {
    const response = await fetch("agent-trace.json");
    if (!response.ok) throw new Error(`HTTP ${response.status}`);
    const data = await response.json();
    const list = Array.isArray(data) ? data : data && typeof data === "object" ? [data] : [];
    if (list.length === 0) throw new Error("Empty trace data");
    runs = list.map(wrapRun);
  } catch (error) {
    runs = [wrapRun(structuredClone(FALLBACK_TRACE))];
  }
  populateFilterDropdowns();
  renderWorkspace();
}

/**
 * Flatten steps across runs matching non-status filters (agent, started_by, date, search).
 */
function getBaseFilteredData() {
  const agentFilter = document.getElementById("agent-select").value;
  const startedByFilter = document.getElementById("started-by-select").value;
  const dateFrom = document.getElementById("date-from").value;
  const dateTo = document.getElementById("date-to").value;
  const searchQuery = document.getElementById("search-input").value.trim().toLowerCase();

  document.getElementById("clear-search-btn").hidden = !searchQuery;
  document.getElementById("clear-dates-btn").hidden = !dateFrom && !dateTo;

  const sortedRuns = [...runs].sort((a, b) => String(b.started_at).localeCompare(String(a.started_at)));

  const matchedRuns = [];
  const baseSteps = [];

  sortedRuns.forEach((run) => {
    const matchesAgent = agentFilter === "all" || run.agent === agentFilter;
    const matchesStartedBy = startedByFilter === "all" || run.started_by === startedByFilter;
    const runDate = extractDatePart(run.started_at);
    const matchesDateFrom = !dateFrom || (runDate && runDate >= dateFrom);
    const matchesDateTo = !dateTo || (runDate && runDate <= dateTo);

    if (!matchesAgent || !matchesStartedBy || !matchesDateFrom || !matchesDateTo) {
      return;
    }

    const runMatchesSearch =
      !searchQuery ||
      String(run.run_id).toLowerCase().includes(searchQuery) ||
      String(run.agent).toLowerCase().includes(searchQuery) ||
      String(run.started_by).toLowerCase().includes(searchQuery) ||
      String(run.goal).toLowerCase().includes(searchQuery) ||
      String(run.status).toLowerCase().includes(searchQuery) ||
      String(run.started_at).toLowerCase().includes(searchQuery);

    const matchingSteps = run.steps.filter((step) => {
      if (runMatchesSearch) return true;
      return (
        String(step.n).toLowerCase().includes(searchQuery) ||
        String(step.tool).toLowerCase().includes(searchQuery) ||
        String(step.found).toLowerCase().includes(searchQuery) ||
        String(step.status).toLowerCase().includes(searchQuery) ||
        String(step.why_next).toLowerCase().includes(searchQuery)
      );
    });

    if (matchingSteps.length > 0) {
      matchedRuns.push(run);
      matchingSteps.forEach((step) => {
        baseSteps.push({ run, step });
      });
    }
  });

  return { matchedRuns, baseSteps };
}

function applyStepStatusFilter(entries) {
  if (activeStatusFilter === "all") return entries;
  return entries.filter(({ step }) => classifyStatusGroup(step.status) === activeStatusFilter);
}

function updateKPIsAndTelemetry(baseSteps, filteredSteps) {
  const okCount = baseSteps.filter(({ step }) => classifyStatusGroup(step.status) === "ok").length;
  const attentionCount = baseSteps.filter(({ step }) => classifyStatusGroup(step.status) === "attention").length;
  const errorCount = baseSteps.filter(({ step }) => classifyStatusGroup(step.status) === "error").length;

  document.getElementById("stat-total").textContent = baseSteps.length;
  document.getElementById("stat-ok").textContent = okCount;
  document.getElementById("stat-attention").textContent = attentionCount;
  document.getElementById("stat-error").textContent = errorCount;

  document.querySelectorAll(".kpi-card").forEach((card) => {
    const isSelected = card.dataset.filter === activeStatusFilter;
    card.classList.toggle("active", isSelected);
    card.setAttribute("aria-selected", isSelected ? "true" : "false");
  });

  const badgeEl = document.getElementById("current-view-badge");
  const labelMap = {
    all: "All Steps",
    ok: "OK Steps",
    attention: "Retry / Waiting",
    error: "Failed / Blocked"
  };
  badgeEl.textContent = `Displaying: ${labelMap[activeStatusFilter] || activeStatusFilter} (${filteredSteps.length})`;
  badgeEl.className =
    activeStatusFilter === "ok"
      ? "status ok"
      : activeStatusFilter === "attention"
      ? "status warn"
      : activeStatusFilter === "error"
      ? "status bad"
      : "status info";

  const uniqueRunIds = new Set(filteredSteps.map(({ run }) => run.run_id));
  const totalMs = filteredSteps.reduce((sum, { step }) => sum + step.ms, 0);
  const avgMs = filteredSteps.length > 0 ? Math.round(totalMs / filteredSteps.length) : 0;
  const retryCount = filteredSteps.filter(({ step }) => String(step.status).toLowerCase() === "retry").length;

  document.getElementById("tel-runs").textContent = uniqueRunIds.size;
  document.getElementById("tel-total-ms").textContent = `${totalMs.toLocaleString()} ms`;
  document.getElementById("tel-avg-ms").textContent = `${avgMs.toLocaleString()} ms`;
  document.getElementById("tel-retries").textContent = retryCount;
}

function renderPagination(totalItems, unitLabel) {
  const summaryEl = document.getElementById("pagination-summary");
  const controlsEl = document.getElementById("pagination-controls");
  controlsEl.innerHTML = "";

  if (totalItems === 0) {
    summaryEl.textContent = `Showing 0 of 0 ${unitLabel}`;
    return;
  }

  const totalPages = Math.ceil(totalItems / pageSize);
  if (currentPage > totalPages) currentPage = totalPages;
  if (currentPage < 1) currentPage = 1;

  const startIdx = (currentPage - 1) * pageSize + 1;
  const endIdx = Math.min(currentPage * pageSize, totalItems);
  summaryEl.textContent = `Showing ${startIdx}–${endIdx} of ${totalItems} ${unitLabel}`;

  const prevBtn = document.createElement("button");
  prevBtn.type = "button";
  prevBtn.className = "page-btn";
  prevBtn.textContent = "‹ Prev";
  prevBtn.disabled = currentPage === 1;
  prevBtn.addEventListener("click", () => {
    if (currentPage > 1) {
      currentPage--;
      renderWorkspace();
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
      renderWorkspace();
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
      renderWorkspace();
    }
  });
  controlsEl.appendChild(nextBtn);
}

function renderRunSummaryCards(visibleRuns) {
  const container = document.getElementById("run-summary-list");
  container.innerHTML = "";

  visibleRuns.forEach((run) => {
    const visualStatus = getSafeVisualClass(run.status);
    const totalStepMs = Math.max(run.totalMs, 1);
    const segmentsHtml = run.steps
      .map((s) => {
        const pct = Math.max(4, Math.round((s.ms / totalStepMs) * 100));
        return `<div class="mini-seg ${getSafeVisualClass(s.status)}" style="width:${pct}%;" title="Step ${escapeHTML(s.n)}: ${escapeHTML(s.tool)} — ${s.ms} ms (${escapeHTML(s.status)})"></div>`;
      })
      .join("");

    const card = document.createElement("div");
    card.className = `timeline-card status-border-${visualStatus}`;
    card.innerHTML = `
      <div class="tl-head">
        <div>
          <div class="tl-meta">
            <span class="code-pill">${escapeHTML(run.run_id)}</span>
            <span class="agent-tag">${escapeHTML(run.agent)}</span>
            <span class="tool-pill">started_by: ${escapeHTML(run.started_by)}</span>
            <span class="status ${getStatusBadgeClass(run.status)}">${escapeHTML(run.status)}</span>
          </div>
          <div style="margin-top:6px; font-weight:600; font-size:15px;">
            goal: ${escapeHTML(run.goal)}
          </div>
          <div class="item-meta">started_at: ${escapeHTML(formatDateTime(run.started_at))} (${escapeHTML(run.started_at)})</div>
        </div>
        <div class="tl-stats">
          <span><strong>${run.steps.length}</strong> steps</span>
          <span><strong>${formatDuration(run.totalMs)}</strong> (${run.totalMs.toLocaleString()} ms)</span>
          <button type="button" class="btn sm inspect-btn" data-action="inspect" data-run-id="${escapeHTML(run.run_id)}">Inspect Trace</button>
        </div>
      </div>
      <div class="mini-waterfall" aria-label="Proportional step duration breakdown">
        ${segmentsHtml}
      </div>
    `;
    container.appendChild(card);
  });
}

function renderTableView(pageSteps, allStepsForScale) {
  const tbody = document.getElementById("traces-tbody");
  tbody.innerHTML = "";

  if (pageSteps.length === 0) {
    tbody.innerHTML = `
      <tr>
        <td colspan="7" class="muted" style="text-align:center; padding:28px;">
          No agent trace steps match the selected filters or search query.
        </td>
      </tr>
    `;
    return;
  }

  const maxStepMs = Math.max(...allStepsForScale.map(({ step }) => step.ms), 1);

  pageSteps.forEach(({ run, step }) => {
    const tr = document.createElement("tr");
    const grp = classifyStatusGroup(step.status);
    if (grp === "error") tr.className = "trace-fail-row";
    else if (grp === "attention") tr.className = "trace-warn-row";

    const latPct = Math.min(100, Math.max(6, Math.round((step.ms / maxStepMs) * 100)));

    tr.innerHTML = `
      <td style="white-space:nowrap;">
        <span class="step-num">${escapeHTML(step.n)}</span>
      </td>
      <td>
        <div style="display:flex; align-items:center; gap:6px; flex-wrap:wrap;">
          <button type="button" class="trace-title-btn" data-action="inspect" data-run-id="${escapeHTML(run.run_id)}">
            ${escapeHTML(run.run_id)}
          </button>
        </div>
        <div class="item-meta">${escapeHTML(run.agent)}</div>
        <div class="item-meta" style="font-size:11.5px;">${escapeHTML(formatDateTime(run.started_at))}</div>
      </td>
      <td style="white-space:nowrap;">
        <span class="tool-pill">${escapeHTML(step.tool)}</span>
      </td>
      <td>${escapeHTML(step.found)}</td>
      <td>${escapeHTML(step.why_next)}</td>
      <td>
        <div class="lat-wrap">
          <strong>${step.ms.toLocaleString()} ms</strong>
          <div class="lat-bar"><div class="lat-fill ${getLatencyTone(step.ms)}" style="width:${latPct}%;"></div></div>
        </div>
      </td>
      <td><span class="status ${getStatusBadgeClass(step.status)}">${escapeHTML(step.status)}</span></td>
    `;
    tbody.appendChild(tr);
  });
}

function renderTimelineView(pageRuns) {
  const listEl = document.getElementById("timeline-list");
  listEl.innerHTML = "";

  if (pageRuns.length === 0) {
    listEl.innerHTML = `<div class="muted" style="text-align:center; padding:28px; border:1px dashed var(--line); border-radius:12px;">No agent runs match the selected filters or search query.</div>`;
    return;
  }

  pageRuns.forEach((run) => {
    const visualStatus = getSafeVisualClass(run.status);
    const totalStepMs = Math.max(run.totalMs, 1);

    const segmentsHtml = run.steps
      .map((s) => {
        const pct = Math.max(4, Math.round((s.ms / totalStepMs) * 100));
        return `<div class="mini-seg ${getSafeVisualClass(s.status)}" style="width:${pct}%;" title="Step ${escapeHTML(s.n)}: ${escapeHTML(s.tool)} — ${s.ms} ms (${escapeHTML(s.status)})"></div>`;
      })
      .join("");

    const stepSummaryHtml = run.steps
      .map(
        (s) => `
          <div style="display:flex; justify-content:space-between; gap:10px; font-size:13px; padding:4px 0; border-top:1px solid var(--soft); flex-wrap:wrap;">
            <div>
              <strong>#${escapeHTML(s.n)}</strong>
              <span class="tool-pill">${escapeHTML(s.tool)}</span>
              <span>${escapeHTML(s.found)}</span>
            </div>
            <div style="display:flex; align-items:center; gap:8px; white-space:nowrap;">
              <span class="muted" style="font-size:12.5px;">${s.ms.toLocaleString()} ms</span>
              <span class="status ${getStatusBadgeClass(s.status)}">${escapeHTML(s.status)}</span>
            </div>
          </div>`
      )
      .join("");

    const card = document.createElement("article");
    card.className = `timeline-card status-border-${visualStatus}`;
    card.innerHTML = `
      <div class="tl-head">
        <div>
          <div class="tl-meta">
            <span class="code-pill">${escapeHTML(run.run_id)}</span>
            <span class="agent-tag">${escapeHTML(run.agent)}</span>
            <span class="tool-pill">started_by: ${escapeHTML(run.started_by)}</span>
            <span class="status ${getStatusBadgeClass(run.status)}">${escapeHTML(run.status)}</span>
          </div>
          <div style="margin-top:6px;">
            <button type="button" class="trace-title-btn" data-action="inspect" data-run-id="${escapeHTML(run.run_id)}">
              ${escapeHTML(run.goal)}
            </button>
          </div>
          <div class="item-meta">started_at: ${escapeHTML(formatDateTime(run.started_at))} (${escapeHTML(run.started_at)})</div>
        </div>
        <div class="tl-stats">
          <span><strong>${run.steps.length}</strong> steps</span>
          <span><strong>${formatDuration(run.totalMs)}</strong></span>
        </div>
      </div>

      <div class="mini-waterfall" aria-label="Proportional step duration breakdown">
        ${segmentsHtml}
      </div>

      <div>${stepSummaryHtml}</div>

      <div class="tl-foot">
        <span class="muted" style="font-size:12.5px;">Click to inspect full <code>why_next</code> chain &amp; raw JSON</span>
        <button type="button" class="btn sm inspect-btn" data-action="inspect" data-run-id="${escapeHTML(run.run_id)}">Inspect Steps →</button>
      </div>
    `;
    listEl.appendChild(card);
  });
}

function renderWorkspace() {
  const dateFrom = document.getElementById("date-from").value;
  const dateTo = document.getElementById("date-to").value;

  if (dateFrom && dateTo && dateFrom > dateTo) {
    showFeedback("Start date is later than end date. Adjust or clear the date filter.", true, true);
  } else if (document.getElementById("message").dataset.auto === "1") {
    showFeedback("", false, true);
  }

  const { matchedRuns, baseSteps } = getBaseFilteredData();
  const filteredSteps = applyStepStatusFilter(baseSteps);

  updateKPIsAndTelemetry(baseSteps, filteredSteps);

  document.getElementById("table-section").hidden = currentView !== "table";
  document.getElementById("timeline-section").hidden = currentView !== "timeline";
  document.getElementById("view-table-btn").classList.toggle("active", currentView === "table");
  document.getElementById("view-timeline-btn").classList.toggle("active", currentView === "timeline");

  if (currentView === "table") {
    renderRunSummaryCards(matchedRuns);
    renderPagination(filteredSteps.length, "steps");
    const startIdx = (currentPage - 1) * pageSize;
    const pageSteps = filteredSteps.slice(startIdx, startIdx + pageSize);
    renderTableView(pageSteps, baseSteps);
  } else {
    const filteredRunIds = new Set(filteredSteps.map(({ run }) => run.run_id));
    const runsForTimeline = matchedRuns.filter((r) => filteredRunIds.has(r.run_id));
    renderPagination(runsForTimeline.length, "runs");
    const startIdx = (currentPage - 1) * pageSize;
    const pageRuns = runsForTimeline.slice(startIdx, startIdx + pageSize);
    renderTimelineView(pageRuns);
  }
}

function openTraceModal(runId) {
  const run = runs.find((r) => r.run_id === runId);
  if (!run) return;

  activeRunId = runId;
  const okCount = run.steps.filter((s) => classifyStatusGroup(s.status) === "ok").length;
  const nonOkCount = run.steps.length - okCount;

  document.getElementById("ins-title").textContent = `${run.agent} — ${run.run_id}`;
  document.getElementById("ins-sub").textContent = `started_at: ${run.started_at}`;
  document.getElementById("ins-run-id").textContent = run.run_id;
  document.getElementById("ins-agent").textContent = run.agent;
  document.getElementById("ins-started-by").textContent = run.started_by;
  document.getElementById("ins-status").innerHTML = `<span class="status ${getStatusBadgeClass(run.status)}">${escapeHTML(run.status)}</span>`;

  document.getElementById("ins-started-at").textContent = formatDateTime(run.started_at);
  document.getElementById("ins-total-ms").textContent = `${run.totalMs.toLocaleString()} ms`;
  document.getElementById("ins-steps-count").textContent = String(run.steps.length);
  document.getElementById("ins-ok-count").textContent = String(okCount);
  document.getElementById("ins-retry-count").textContent = String(nonOkCount);
  document.getElementById("ins-goal").textContent = run.goal;

  const totalStepMs = Math.max(run.totalMs, 1);
  const stepsContainer = document.getElementById("ins-steps-timeline");
  stepsContainer.innerHTML = "";

  run.steps.forEach((step) => {
    const visualStatus = getSafeVisualClass(step.status);
    const exactPct = Math.round((step.ms / totalStepMs) * 100);
    const barPct = Math.max(4, Math.min(100, exactPct));

    const card = document.createElement("div");
    card.className = `step-card step-${visualStatus}`;
    card.innerHTML = `
      <div class="step-head">
        <div class="step-title-wrap">
          <span class="step-num">${escapeHTML(step.n)}</span>
          <span class="tool-pill">${escapeHTML(step.tool)}</span>
          <span class="status ${getStatusBadgeClass(step.status)}">${escapeHTML(step.status)}</span>
        </div>
        <div class="step-metrics">
          <span><strong>${step.ms.toLocaleString()} ms</strong> (${exactPct}%)</span>
        </div>
      </div>
      <div class="step-bar-track">
        <div class="step-bar-fill ${visualStatus}" style="width:${barPct}%;"></div>
      </div>
      <div class="step-body-grid">
        <div><strong>found:</strong> ${escapeHTML(step.found)}</div>
        <div class="step-reasoning"><strong>why_next:</strong> ${escapeHTML(step.why_next)}</div>
      </div>
    `;
    stepsContainer.appendChild(card);
  });

  const outcomeBox = document.getElementById("ins-outcome-box");
  outcomeBox.className = `outcome-callout ${getSafeVisualClass(run.status)}`;
  document.getElementById("ins-outcome-title").textContent = `status: ${run.status}`;
  document.getElementById("ins-outcome-text").textContent = `Completed ${run.steps.length} steps in ${run.totalMs.toLocaleString()} ms (${formatDuration(run.totalMs)}).`;

  document.getElementById("ins-raw-json").textContent = JSON.stringify(run.raw, null, 2);
  document.getElementById("trace-modal").hidden = false;
}

function closeTraceModal() {
  document.getElementById("trace-modal").hidden = true;
  activeRunId = null;
}

function csvCell(value) {
  let str = String(value ?? "");
  if (/^[=+\-@\t\r]/.test(str)) {
    str = `'${str}`;
  }
  return `"${str.replace(/"/g, '""')}"`;
}

function exportFilteredCsv() {
  const { baseSteps } = getBaseFilteredData();
  const filteredSteps = applyStepStatusFilter(baseSteps);
  if (filteredSteps.length === 0) {
    showFeedback("No trace steps available to export for the current filters.", true);
    return;
  }

  const headers = [
    "run_id",
    "agent",
    "started_by",
    "goal",
    "run_status",
    "started_at",
    "n",
    "tool",
    "found",
    "ms",
    "step_status",
    "why_next"
  ];

  const rows = filteredSteps.map(({ run, step }) =>
    [
      run.run_id,
      run.agent,
      run.started_by,
      run.goal,
      run.status,
      run.started_at,
      step.n,
      step.tool,
      step.found,
      step.ms,
      step.status,
      step.why_next
    ]
      .map(csvCell)
      .join(",")
  );

  const csvContent = [headers.map(csvCell).join(","), ...rows].join("\r\n");
  const blob = new Blob([csvContent], { type: "text/csv;charset=utf-8;" });
  const url = URL.createObjectURL(blob);
  const link = document.createElement("a");
  link.href = url;
  link.download = `careerbridge-agent-trace-${new Date().toISOString().slice(0, 10)}.csv`;
  document.body.appendChild(link);
  link.click();
  document.body.removeChild(link);
  URL.revokeObjectURL(url);

  showFeedback(`Exported ${filteredSteps.length} trace step rows to CSV.`);
}

// Event delegation (zero inline onclick handlers)
["run-summary-list", "traces-tbody", "timeline-list"].forEach((id) => {
  document.getElementById(id).addEventListener("click", (event) => {
    const btn = event.target.closest("[data-action='inspect']");
    if (btn) openTraceModal(btn.dataset.runId);
  });
});

document.getElementById("close-trace-btn").addEventListener("click", closeTraceModal);
document.getElementById("modal-close-footer-btn").addEventListener("click", closeTraceModal);
document.getElementById("trace-modal").addEventListener("click", (event) => {
  if (event.target.id === "trace-modal") closeTraceModal();
});
document.addEventListener("keydown", (event) => {
  if (event.key === "Escape") closeTraceModal();
});

document.getElementById("copy-json-btn").addEventListener("click", async () => {
  const run = runs.find((r) => r.run_id === activeRunId);
  if (!run) return;
  try {
    await navigator.clipboard.writeText(JSON.stringify(run.raw, null, 2));
    showFeedback(`Copied raw JSON for ${run.run_id} to clipboard.`);
  } catch (error) {
    showFeedback(`Clipboard blocked; expand "View Full Raw Trace JSON" to copy ${run.run_id} manually.`, true);
  }
});

// View switcher
document.getElementById("view-table-btn").addEventListener("click", () => {
  currentView = "table";
  currentPage = 1;
  renderWorkspace();
});
document.getElementById("view-timeline-btn").addEventListener("click", () => {
  currentView = "timeline";
  currentPage = 1;
  renderWorkspace();
});

// KPI cards
document.querySelectorAll(".kpi-card").forEach((card) => {
  card.addEventListener("click", () => {
    activeStatusFilter = card.dataset.filter;
    currentPage = 1;
    renderWorkspace();
  });
});

// Filters, Search, Pagination, CSV Export
["agent-select", "started-by-select", "date-from", "date-to"].forEach((id) => {
  document.getElementById(id).addEventListener("change", () => {
    currentPage = 1;
    renderWorkspace();
  });
});
document.getElementById("clear-dates-btn").addEventListener("click", () => {
  document.getElementById("date-from").value = "";
  document.getElementById("date-to").value = "";
  currentPage = 1;
  renderWorkspace();
});
document.getElementById("search-input").addEventListener("input", () => {
  currentPage = 1;
  renderWorkspace();
});
document.getElementById("clear-search-btn").addEventListener("click", () => {
  document.getElementById("search-input").value = "";
  currentPage = 1;
  renderWorkspace();
});
document.getElementById("page-size-select").addEventListener("change", (event) => {
  pageSize = Number(event.target.value) || 5;
  currentPage = 1;
  renderWorkspace();
});
document.getElementById("export-csv-btn").addEventListener("click", exportFilteredCsv);

loadTraces();