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
  Task #58: Bug Reports Management Script (Kanban Board + Table View)
  Business Logic Rules & Error Handling:
  1. Dual Layout Switcher: Defaults to a 3-column Jira-style Kanban Board (Open | In Progress | Resolved)
     to avoid visual monotony across Admin pages, with a 1-click toggle to a paginated Table View.
  2. Drag-and-Drop with Business Logic Enforcement:
     - Dragging an Open card to In Progress updates its status immediately.
     - Dragging ANY card into the Resolved column intercepts the drop and opens the mandatory
       Resolve Confirmation Modal (min 10-char fix note + verification checkbox + High-Priority warning).
     - Resolved cards are locked (non-draggable) to preserve the audit trail.
  3. Priority Sorting: Within every column and table page, High > Medium > Low priority bugs appear first.
  4. Instant Triage Inspection: Clicking "Start Fix" moves a bug to In Progress (purple) and opens its
     reproduction steps modal immediately.
  5. XSS Protection (escapeHTML) & Local file:// JSON fallback.
*/

const FALLBACK_BUGS = [
  {
    id: "BUG-301",
    title: "Two-column resume PDF causes skills section to merge into one line",
    module: "Resume X-Ray (#62)",
    reporterName: "Aina Sofea",
    reporterRole: "Job Seeker",
    priority: "High",
    status: "Open",
    submittedAt: "2026-11-26 11:05",
    environment: "Chrome 131 • Windows 11 • PDF (2-column Canva export)",
    steps: [
      "Log in as a Job Seeker and open Resume Profile (#36).",
      "Upload a two-column PDF resume generated from Canva.",
      "Click 'Run Resume X-Ray' to preview extracted skills."
    ],
    expected: "Left sidebar skills and right column work experience should be parsed separately, with a two-column layout warning.",
    actual: "Words from left and right columns are concatenated on the same line, causing 'Python' and '2024' to merge.",
    resolutionNote: ""
  },
  {
    id: "BUG-302",
    title: "Create Job form submits duplicate posting when clicking Publish twice",
    module: "Create Job (#35)",
    reporterName: "Farah Nabila",
    reporterRole: "Recruiter",
    priority: "High",
    status: "Open",
    submittedAt: "2026-11-26 09:40",
    environment: "Edge 130 • macOS Sonoma • Desktop 1440px",
    steps: [
      "Open Recruiter 'Create Job' page (#35) and fill all required fields.",
      "Double-click the 'Publish Job' button rapidly before the loading indicator finishes.",
      "Check 'My Job Posts' (#34) and Admin 'Job Review' (#55)."
    ],
    expected: "Publish button disables after the first click and only 1 job record is created.",
    actual: "Two identical job postings appear in the #55 Job Review queue.",
    resolutionNote: ""
  },
  {
    id: "BUG-303",
    title: "Company Profile PDF upload silently fails for files over 5 MB",
    module: "Company Profile (#33)",
    reporterName: "Ir. Razak Hamzah",
    reporterRole: "Recruiter",
    priority: "High",
    status: "In Progress",
    submittedAt: "2026-11-25 19:22",
    environment: "Chrome 131 • Windows 11 • Corporate-Profile.pdf (7.4 MB)",
    steps: [
      "Navigate to Company Profile (#33) as a new Recruiter.",
      "Select a 7.4 MB corporate profile PDF and click Save.",
      "Observe the page feedback area."
    ],
    expected: "Show a clear error banner: 'File exceeds maximum 5 MB limit. Please compress your PDF.'",
    actual: "Request returns 413 Payload Too Large in console, but UI stays stuck on 'Uploading...'.",
    resolutionNote: ""
  },
  {
    id: "BUG-304",
    title: "Rejection reason dropdown allows empty selection when rejecting applicant",
    module: "Applicant Detail (#37)",
    reporterName: "Syafiq Azman",
    reporterRole: "Recruiter",
    priority: "Medium",
    status: "Open",
    submittedAt: "2026-11-25 16:15",
    environment: "Firefox 132 • Ubuntu 24.04",
    steps: [
      "Open an applicant detail view (#37) and click Reject.",
      "Leave the fixed rejection reason dropdown on '-- Select reason --' and click Confirm."
    ],
    expected: "Form blocks submission because #59 Rejection Trends requires a valid fixed reason category.",
    actual: "Applicant is marked Rejected with an empty reason string.",
    resolutionNote: ""
  },
  {
    id: "BUG-305",
    title: "Interview time slot picker shows UTC instead of Malaysia Time (MYT +08)",
    module: "Interview Scheduler (#38)",
    reporterName: "Lim Wei Kang",
    reporterRole: "Recruiter",
    priority: "Medium",
    status: "In Progress",
    submittedAt: "2026-11-25 13:50",
    environment: "Safari 18 • iPhone 15 iOS 18",
    steps: [
      "Schedule an interview for 10:00 AM MYT on #38 Interview page.",
      "Refresh the page and view the saved interview card."
    ],
    expected: "Interview time displays as 10:00 AM MYT (+08:00).",
    actual: "Displays as 02:00 AM because timezone offset is stripped before formatting.",
    resolutionNote: ""
  },
  {
    id: "BUG-306",
    title: "Search input on Job Matches does not clear when pressing Escape",
    module: "Job Matches",
    reporterName: "Daniel Tan",
    reporterRole: "Job Seeker",
    priority: "Low",
    status: "Open",
    submittedAt: "2026-11-25 10:08",
    environment: "Chrome 131 • Android 14 (POCO F6)",
    steps: [
      "Type 'Data Analyst' in the Job Matches search bar.",
      "Tap the clear icon or press Escape."
    ],
    expected: "Search box clears and full job recommendations reload immediately.",
    actual: "Input clears visually, but the filtered list remains stuck until Enter is pressed.",
    resolutionNote: ""
  },
  {
    id: "BUG-307",
    title: "Contact Admin form loses typed message if attachment validation fails",
    module: "Contact Admin (#39)",
    reporterName: "Nurul Huda",
    reporterRole: "Recruiter",
    priority: "Medium",
    status: "Open",
    submittedAt: "2026-11-24 21:30",
    environment: "Chrome 131 • Windows 11",
    steps: [
      "Open Contact Admin (#39) and write a 3-paragraph support message.",
      "Attach a .zip file (unsupported type) and click Send."
    ],
    expected: "Show unsupported file type error while preserving the typed message text.",
    actual: "Entire form resets and erases the recruiter's typed message.",
    resolutionNote: ""
  },
  {
    id: "BUG-308",
    title: "Users & Roles pagination bar overflows horizontally on 768px tablet screens",
    module: "Users & Roles (#32)",
    reporterName: "Ong Wei Sean",
    reporterRole: "QA / Admin",
    priority: "Low",
    status: "Open",
    submittedAt: "2026-11-24 17:45",
    environment: "Chrome DevTools • iPad Mini 768px viewport",
    steps: [
      "Open Admin Users & Roles (#32) with 1,000 users loaded.",
      "Resize browser width to 768px and scroll to the pagination buttons."
    ],
    expected: "Pagination buttons wrap cleanly onto a second line without horizontal scroll.",
    actual: "Right-most page numbers extend past the card border.",
    resolutionNote: ""
  },
  {
    id: "BUG-309",
    title: "Admin Dashboard Warning Alerts pill turned green when count was 3",
    module: "Admin Dashboard (#31)",
    reporterName: "Ong Wei Sean",
    reporterRole: "QA / Admin",
    priority: "Medium",
    status: "Resolved",
    submittedAt: "2026-11-24 14:10",
    environment: "Chrome 131 • Windows 11",
    steps: [
      "Open Admin Dashboard (#31) with 3 warning alerts in dashboard-data.json.",
      "Check the color of the Warning Alerts status badge."
    ],
    expected: "Badge should render in amber (status warn) whenever warningAlerts > 0.",
    actual: "Threshold check used '> 5' instead of '> 0', showing green (status ok) for 3 alerts.",
    resolutionNote: "Fixed & verified in frontend — Updated threshold in 31-admin-dashboard/script.js so any warning count > 0 displays amber status warn."
  },
  {
    id: "BUG-310",
    title: "Unverified company job post could be approved without warning in #55",
    module: "Job Review (#55)",
    reporterName: "Cheah Chee Fong",
    reporterRole: "QA / Admin",
    priority: "High",
    status: "Resolved",
    submittedAt: "2026-11-23 20:05",
    environment: "Chrome 131 • Ubuntu 24.04",
    steps: [
      "Open Job Review (#55) and locate a low-risk job from an unverified employer.",
      "Click Approve directly."
    ],
    expected: "System warns admin that the company is still Waiting in #54 and requires an override note.",
    actual: "Job was published immediately without flagging the unverified employer.",
    resolutionNote: "Fixed & verified in frontend — Added Dual Approval Safeguard in 55-job-review/script.js requiring a >= 10 char justification for High-Risk or Unverified employers."
  },
  {
    id: "BUG-311",
    title: "Seeker Home greeting displays 'Hello, undefined' before profile finishes loading",
    module: "Seeker Home (#35)",
    reporterName: "Fathiyah",
    reporterRole: "QA / Admin",
    priority: "Low",
    status: "Resolved",
    submittedAt: "2026-11-23 11:20",
    environment: "Chrome 131 • Windows 11",
    steps: [
      "Throttle network to Slow 3G in Chrome DevTools.",
      "Reload Seeker Home page."
    ],
    expected: "Display 'Welcome back' placeholder until user name arrives.",
    actual: "Briefly flashes 'Hello, undefined' for 800ms.",
    resolutionNote: "Fixed & verified in frontend — Added null-coalescing fallback ('Welcome back') while profile JSON loads."
  },
  {
    id: "BUG-312",
    title: "CSV export broke on user names containing a comma suffix (e.g., 'Jr.')",
    module: "Users & Roles (#32)",
    reporterName: "Ong Wei Sean",
    reporterRole: "QA / Admin",
    priority: "Low",
    status: "Resolved",
    submittedAt: "2026-11-22 15:40",
    environment: "Excel / LibreOffice Calc • Windows 11",
    steps: [
      "Export filtered users CSV from #32 Users & Roles.",
      "Open exported CSV in Excel when a user name contains a comma."
    ],
    expected: "Name stays inside a single Name column.",
    actual: "Comma split the name across Name and Email columns.",
    resolutionNote: "Fixed & verified in frontend — Wrapped exported name fields in double quotes with escaped quotes in 32-users-and-roles/script.js."
  }
];

// Application state
let bugs = [];
let currentView = "board"; // 'board' | 'table'
let highOnlyActive = false;
let currentPage = 1;
let pageSize = 5;
let draggedBugId = null;
let activeDetailBugId = null;
let targetResolveBugId = null;

/**
 * Escape HTML special characters to prevent XSS injection from user-submitted bug text.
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
 * Display a feedback or error message in the top workspace feedback bar.
 */
function showFeedback(text, isError = false) {
  const msgEl = document.getElementById("message");
  msgEl.textContent = text;
  msgEl.style.color = isError ? "var(--bad)" : "var(--sub)";
}

/**
 * Load bug reports from mock/bug-reports.json (or future #60 FastAPI endpoint).
 * Falls back gracefully to FALLBACK_BUGS when opened via file:// in Chrome.
 */
async function loadBugReports() {
  try {
    const response = await fetch("mock/bug-reports.json");
    if (!response.ok) throw new Error(`HTTP ${response.status}`);
    const data = await response.json();
    if (!Array.isArray(data)) throw new Error("Invalid JSON array");
    bugs = data;
  } catch (error) {
    bugs = structuredClone(FALLBACK_BUGS);
  }
  renderWorkspace();
}

/**
 * Sort bug reports by Status (Open -> In Progress -> Resolved), Priority (High > Medium > Low), and newest date.
 */
function sortBugsByPriority(list) {
  const statusWeight = { Open: 1, "In Progress": 2, Resolved: 3 };
  const prioWeight = { High: 1, Medium: 2, Low: 3 };

  return [...list].sort((a, b) => {
    const swDiff = (statusWeight[a.status] || 9) - (statusWeight[b.status] || 9);
    if (swDiff !== 0) return swDiff;

    const pwDiff = (prioWeight[a.priority] || 9) - (prioWeight[b.priority] || 9);
    if (pwDiff !== 0) return pwDiff;

    return String(b.submittedAt).localeCompare(String(a.submittedAt));
  });
}

/**
 * Return CSS badge classes for Priority and Status labels.
 */
function getPriorityClass(priority) {
  if (priority === "High") return "bad";
  if (priority === "Medium") return "warn";
  return "info";
}

function getStatusClass(status) {
  if (status === "Resolved") return "ok";
  if (status === "In Progress") return "in-progress";
  return "warn";
}

/**
 * Compute filtered bug list shared by both Kanban Board and Table View.
 */
function getFilteredBugs() {
  const prioFilter = document.getElementById("priority-select").value;
  const roleFilter = document.getElementById("role-select").value;
  const searchQuery = document.getElementById("search-input").value.trim().toLowerCase();
  document.getElementById("clear-search-btn").hidden = !searchQuery;

  const sorted = sortBugsByPriority(bugs);
  return sorted.filter((bug) => {
    if (highOnlyActive && !(bug.priority === "High" && bug.status !== "Resolved")) {
      return false;
    }
    const matchesPrio = prioFilter === "all" || bug.priority === prioFilter;
    const matchesRole = roleFilter === "all" || bug.reporterRole === roleFilter;
    const matchesSearch =
      !searchQuery ||
      bug.id.toLowerCase().includes(searchQuery) ||
      bug.title.toLowerCase().includes(searchQuery) ||
      bug.module.toLowerCase().includes(searchQuery) ||
      bug.reporterName.toLowerCase().includes(searchQuery) ||
      bug.actual.toLowerCase().includes(searchQuery);

    return matchesPrio && matchesRole && matchesSearch;
  });
}

/**
 * Render whichever layout view is active (Kanban Board or Table View) and update top counters.
 */
function renderWorkspace() {
  const filtered = getFilteredBugs();

  // Update compact filter strip counters
  const highOpenCount = bugs.filter((b) => b.priority === "High" && b.status !== "Resolved").length;
  document.getElementById("summary-high-open").textContent = highOpenCount;
  document.getElementById("summary-total-shown").textContent = `Showing ${filtered.length} of ${bugs.length} bug reports`;
  document.getElementById("high-only-btn").classList.toggle("active", highOnlyActive);

  // Toggle layout visibility
  document.getElementById("kanban-section").hidden = currentView !== "board";
  document.getElementById("table-section").hidden = currentView !== "table";
  document.getElementById("view-board-btn").classList.toggle("active", currentView === "board");
  document.getElementById("view-table-btn").classList.toggle("active", currentView === "table");

  if (currentView === "board") {
    renderKanbanBoard(filtered);
  } else {
    renderBugsTable(filtered);
  }
}

/**
 * Render the 3-column Jira-style Kanban Board (Open | In Progress | Resolved).
 */
function renderKanbanBoard(filtered) {
  const openCol = document.getElementById("col-open");
  const progressCol = document.getElementById("col-progress");
  const resolvedCol = document.getElementById("col-resolved");

  openCol.innerHTML = "";
  progressCol.innerHTML = "";
  resolvedCol.innerHTML = "";

  const openBugs = filtered.filter((b) => b.status === "Open");
  const progressBugs = filtered.filter((b) => b.status === "In Progress");
  const resolvedBugs = filtered.filter((b) => b.status === "Resolved");

  document.getElementById("count-open").textContent = openBugs.length;
  document.getElementById("count-progress").textContent = progressBugs.length;
  document.getElementById("count-resolved").textContent = resolvedBugs.length;

  const populateColumn = (container, list, emptyMsg) => {
    if (list.length === 0) {
      container.innerHTML = `<div class="kanban-empty">${emptyMsg}</div>`;
      return;
    }
    list.forEach((bug) => container.appendChild(createKanbanCard(bug)));
  };

  populateColumn(openCol, openBugs, "No open bugs matching filters.");
  populateColumn(progressCol, progressBugs, "Drag an Open card here or click Start Fix.");
  populateColumn(resolvedCol, resolvedBugs, "No resolved bugs matching filters.");
}

/**
 * Build a single draggable Kanban bug card element.
 */
function createKanbanCard(bug) {
  const card = document.createElement("article");
  card.className = "bug-card";
  card.dataset.bugId = bug.id;

  const isResolved = bug.status === "Resolved";
  const isInProgress = bug.status === "In Progress";

  // Business Rule: Resolved cards are audit-locked (non-draggable)
  card.draggable = !isResolved;

  if (!isResolved) {
    card.addEventListener("dragstart", (event) => {
      draggedBugId = bug.id;
      card.classList.add("dragging");
      event.dataTransfer.setData("text/plain", bug.id);
      event.dataTransfer.effectAllowed = "move";
    });

    card.addEventListener("dragend", () => {
      card.classList.remove("dragging");
      draggedBugId = null;
      document.querySelectorAll(".kanban-col").forEach((c) => c.classList.remove("drag-over"));
    });
  }

  const resolutionHtml =
    isResolved && bug.resolutionNote
      ? `<div class="resolution-inline"><strong>Fix:</strong> ${escapeHTML(bug.resolutionNote)}</div>`
      : "";

  // Footer actions tailored per Kanban column
  let footerActionsHtml = "";
  if (bug.status === "Open") {
    footerActionsHtml = `
      <button type="button" class="btn sm inv-btn" onclick="startBugFix('${escapeHTML(bug.id)}')">Start Fix →</button>
      <button type="button" class="btn sm ok-btn" onclick="openResolveModal('${escapeHTML(bug.id)}')">Resolve</button>
    `;
  } else if (isInProgress) {
    footerActionsHtml = `
      <button type="button" class="btn sm inv-active-btn" onclick="openBugDetailModal('${escapeHTML(bug.id)}')">🔧 Inspect</button>
      <button type="button" class="btn sm ok-btn" onclick="openResolveModal('${escapeHTML(bug.id)}')">Resolve →</button>
    `;
  } else {
    footerActionsHtml = `
      <button type="button" class="btn sm" onclick="openBugDetailModal('${escapeHTML(bug.id)}')">View Details</button>
      <span class="status ok" style="font-size:12px;">Resolved ✓</span>
    `;
  }

  card.innerHTML = `
    <div class="bug-card-top">
      <span class="code-pill">${escapeHTML(bug.id)}</span>
      <span class="status ${getPriorityClass(bug.priority)}">${escapeHTML(bug.priority)}</span>
    </div>
    <button type="button" class="bug-card-title" onclick="openBugDetailModal('${escapeHTML(bug.id)}')">
      ${escapeHTML(bug.title)}
    </button>
    <p class="bug-card-desc">${escapeHTML(bug.actual)}</p>
    <div class="bug-card-meta">
      <span class="module-tag">${escapeHTML(bug.module)}</span>
      <span>${escapeHTML(bug.reporterName)} (${escapeHTML(bug.reporterRole)})</span>
    </div>
    ${resolutionHtml}
    <div class="bug-card-footer">
      <span class="muted" style="font-size:11.5px;">${escapeHTML(bug.submittedAt.split(" ")[0])}</span>
      <div class="action-btns">${footerActionsHtml}</div>
    </div>
  `;
  return card;
}

/**
 * Configure Drag-and-Drop listeners on all 3 Kanban columns with Business Logic enforcement.
 */
function setupKanbanDragAndDrop() {
  document.querySelectorAll(".kanban-col").forEach((col) => {
    col.addEventListener("dragover", (event) => {
      event.preventDefault();
      col.classList.add("drag-over");
    });

    col.addEventListener("dragleave", () => {
      col.classList.remove("drag-over");
    });

    col.addEventListener("drop", (event) => {
      event.preventDefault();
      col.classList.remove("drag-over");

      const bugId = event.dataTransfer.getData("text/plain") || draggedBugId;
      const targetStatus = col.dataset.dropStatus;
      const bug = bugs.find((b) => b.id === bugId);

      if (!bug || bug.status === targetStatus) return;

      // Business Rule: Cannot drag out of Resolved (Audit Trail Lock)
      if (bug.status === "Resolved") {
        showFeedback(`🔒 ${bug.id} is already Resolved and locked for audit integrity.`, true);
        return;
      }

      // Business Rule: Dragging into Resolved MUST open the Confirmation Modal (cannot bypass validation)
      if (targetStatus === "Resolved") {
        showFeedback(`ℹ️ Complete the verification checklist to finalize resolving ${bug.id}.`);
        openResolveModal(bug.id);
        return;
      }

      // Moving between Open <-> In Progress
      bug.status = targetStatus;
      showFeedback(
        targetStatus === "In Progress"
          ? `🔧 Moved ${bug.id} to In Progress.`
          : `↩ Returned ${bug.id} back to Open queue.`
      );
      renderWorkspace();
    });
  });
}

/**
 * Render paginated Table View (when user toggles to Table View).
 */
function renderBugsTable(filtered) {
  const tbody = document.getElementById("bugs-tbody");
  tbody.innerHTML = "";

  renderPagination(filtered.length);

  if (filtered.length === 0) {
    tbody.innerHTML = `
      <tr>
        <td colspan="6" class="muted" style="text-align:center; padding:28px;">
          No bug reports match the selected filter or search query.
        </td>
      </tr>
    `;
    return;
  }

  const startIndex = (currentPage - 1) * pageSize;
  const pageItems = filtered.slice(startIndex, startIndex + pageSize);

  pageItems.forEach((bug) => {
    const tr = document.createElement("tr");
    const isResolved = bug.status === "Resolved";
    const isInProgress = bug.status === "In Progress";

    const resolutionHtml =
      isResolved && bug.resolutionNote
        ? `<div class="resolution-inline" style="margin-top:6px;"><strong>Resolution:</strong> ${escapeHTML(bug.resolutionNote)}</div>`
        : "";

    const triageBtnHtml = isResolved
      ? `<button type="button" class="btn sm" onclick="openBugDetailModal('${escapeHTML(bug.id)}')">View Details</button>`
      : isInProgress
      ? `<button type="button" class="btn sm inv-active-btn" onclick="openBugDetailModal('${escapeHTML(bug.id)}')">🔧 In Progress</button>`
      : `<button type="button" class="btn sm inv-btn" onclick="startBugFix('${escapeHTML(bug.id)}')">Start Fix</button>`;

    tr.innerHTML = `
      <td>
        <div style="display:flex; align-items:center; gap:8px; flex-wrap:wrap;">
          <span class="code-pill">${escapeHTML(bug.id)}</span>
          <button type="button" class="bug-title-btn" onclick="openBugDetailModal('${escapeHTML(bug.id)}')">
            ${escapeHTML(bug.title)}
          </button>
        </div>
        <div class="bug-meta">${escapeHTML(bug.actual)}</div>
        ${resolutionHtml}
      </td>
      <td><span class="status ${getPriorityClass(bug.priority)}">${escapeHTML(bug.priority)}</span></td>
      <td>
        <div><strong>${escapeHTML(bug.reporterName)}</strong> <span class="muted" style="font-size:12px;">(${escapeHTML(bug.reporterRole)})</span></div>
        <span class="module-tag" style="margin-top:4px;">${escapeHTML(bug.module)}</span>
      </td>
      <td style="white-space:nowrap;">${escapeHTML(bug.submittedAt)}</td>
      <td><span class="status ${getStatusClass(bug.status)}">${escapeHTML(bug.status)}</span></td>
      <td>
        <div class="action-btns">
          ${triageBtnHtml}
          <button type="button" class="btn sm ok-btn" ${isResolved ? "disabled" : ""} onclick="openResolveModal('${escapeHTML(bug.id)}')">
            ${isResolved ? "Resolved ✓" : "Resolve"}
          </button>
        </div>
      </td>
    `;
    tbody.appendChild(tr);
  });
}

/**
 * Render numbered pagination buttons for Table View (Prev, 1, 2, 3..., Next).
 */
function renderPagination(totalItems) {
  const summaryEl = document.getElementById("pagination-summary");
  const controlsEl = document.getElementById("pagination-controls");
  controlsEl.innerHTML = "";

  if (totalItems === 0) {
    summaryEl.textContent = "Showing 0 of 0 bug reports";
    return;
  }

  const totalPages = Math.ceil(totalItems / pageSize);
  if (currentPage > totalPages) currentPage = totalPages;
  if (currentPage < 1) currentPage = 1;

  const startIdx = (currentPage - 1) * pageSize + 1;
  const endIdx = Math.min(currentPage * pageSize, totalItems);
  summaryEl.textContent = `Showing ${startIdx}–${endIdx} of ${totalItems} bug reports`;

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

/**
 * Mark an Open bug as In Progress (purple) and immediately open the reproduction details modal.
 */
window.startBugFix = function (bugId) {
  const bug = bugs.find((b) => b.id === bugId);
  if (!bug) {
    showFeedback(`Error: Bug report "${bugId}" not found.`, true);
    return;
  }
  if (bug.status === "Resolved") {
    showFeedback(`Bug "${bugId}" is already resolved.`, true);
    return;
  }

  bug.status = "In Progress";
  showFeedback(`🔧 Moved ${bug.id} to In Progress and opened reproduction details.`);
  renderWorkspace();
  openBugDetailModal(bugId);
};

/**
 * Open the Bug Report Details & Reproduction Steps Modal.
 */
window.openBugDetailModal = function (bugId) {
  const bug = bugs.find((b) => b.id === bugId);
  if (!bug) return;

  activeDetailBugId = bugId;
  document.getElementById("det-title").textContent = bug.title;
  document.getElementById("det-sub").textContent = `Bug ID: ${bug.id}`;
  document.getElementById("det-reporter").textContent = `${bug.reporterName} (${bug.reporterRole})`;
  document.getElementById("det-module").textContent = bug.module;
  document.getElementById("det-priority").innerHTML = `<span class="status ${getPriorityClass(bug.priority)}">${escapeHTML(bug.priority)}</span>`;
  document.getElementById("det-status").innerHTML = `<span class="status ${getStatusClass(bug.status)}">${escapeHTML(bug.status)}</span>`;
  document.getElementById("det-env").textContent = bug.environment;

  const stepsList = document.getElementById("det-steps");
  stepsList.innerHTML = (bug.steps || []).map((s) => `<li>${escapeHTML(s)}</li>`).join("");

  document.getElementById("det-expected").textContent = bug.expected;
  document.getElementById("det-actual").textContent = bug.actual;
  document.getElementById("det-submitted").textContent = `Submitted: ${bug.submittedAt}`;

  const resWrap = document.getElementById("det-resolution-wrap");
  if (bug.resolutionNote) {
    document.getElementById("det-resolution-text").textContent = bug.resolutionNote;
    resWrap.hidden = false;
  } else {
    resWrap.hidden = true;
  }

  const startBtn = document.getElementById("det-start-btn");
  if (bug.status === "Open") {
    startBtn.disabled = false;
    startBtn.textContent = "Start Fix";
  } else if (bug.status === "In Progress") {
    startBtn.disabled = true;
    startBtn.textContent = "🔧 In Progress";
  } else {
    startBtn.disabled = true;
    startBtn.textContent = "Fixed ✓";
  }

  document.getElementById("det-resolve-btn").disabled = bug.status === "Resolved";
  document.getElementById("bug-detail-modal").hidden = false;
};

document.getElementById("close-detail-btn").addEventListener("click", () => {
  document.getElementById("bug-detail-modal").hidden = true;
  activeDetailBugId = null;
});

document.getElementById("det-start-btn").addEventListener("click", () => {
  if (!activeDetailBugId) return;
  startBugFix(activeDetailBugId);
});

document.getElementById("det-resolve-btn").addEventListener("click", () => {
  if (!activeDetailBugId) return;
  const id = activeDetailBugId;
  document.getElementById("bug-detail-modal").hidden = true;
  openResolveModal(id);
});

/**
 * Open Resolve Bug Confirmation Modal with mandatory fix notes and High-Priority safeguard.
 */
window.openResolveModal = function (bugId) {
  const bug = bugs.find((b) => b.id === bugId);
  if (!bug || bug.status === "Resolved") return;

  targetResolveBugId = bugId;
  document.getElementById("resolve-modal-sub").textContent = `${bug.id} (${bug.module}) — ${bug.title}`;
  document.getElementById("high-priority-warning").hidden = bug.priority !== "High";
  document.getElementById("resolve-note-input").value = "";
  document.getElementById("resolve-confirm-check").checked = false;
  document.getElementById("resolve-error").hidden = true;
  document.getElementById("resolve-modal").hidden = false;
  document.getElementById("resolve-note-input").focus();
};

document.getElementById("cancel-resolve-btn").addEventListener("click", () => {
  document.getElementById("resolve-modal").hidden = true;
  targetResolveBugId = null;
});

document.getElementById("confirm-resolve-btn").addEventListener("click", () => {
  const bug = bugs.find((b) => b.id === targetResolveBugId);
  if (!bug) return;

  const category = document.getElementById("resolve-category").value;
  const details = document.getElementById("resolve-note-input").value.trim();
  const isChecked = document.getElementById("resolve-confirm-check").checked;
  const errorEl = document.getElementById("resolve-error");

  // Error handling: enforce meaningful fix explanation (>= 10 characters)
  if (details.length < 10) {
    errorEl.textContent = "Please enter a clear fix summary / verification note (at least 10 characters).";
    errorEl.hidden = false;
    document.getElementById("resolve-note-input").focus();
    return;
  }

  if (!isChecked) {
    errorEl.textContent = "Please tick the confirmation checkbox before marking this bug as Resolved.";
    errorEl.hidden = false;
    return;
  }

  bug.status = "Resolved";
  bug.resolutionNote = `${category} — ${details}`;
  showFeedback(`✅ Resolved ${bug.id} (${bug.module}). Moved card to Resolved column.`);

  document.getElementById("resolve-modal").hidden = true;
  targetResolveBugId = null;
  renderWorkspace();
});

// Close modals on Escape key
document.addEventListener("keydown", (event) => {
  if (event.key === "Escape") {
    document.getElementById("bug-detail-modal").hidden = true;
    document.getElementById("resolve-modal").hidden = true;
  }
});

// Bind View Switcher (Kanban Board <-> Table View)
document.getElementById("view-board-btn").addEventListener("click", () => {
  currentView = "board";
  renderWorkspace();
});

document.getElementById("view-table-btn").addEventListener("click", () => {
  currentView = "table";
  renderWorkspace();
});

// Bind High-Priority Quick Toggle
document.getElementById("high-only-btn").addEventListener("click", () => {
  highOnlyActive = !highOnlyActive;
  currentPage = 1;
  renderWorkspace();
});

// Bind filters, search, clear button, and page size selector
document.getElementById("priority-select").addEventListener("change", () => {
  currentPage = 1;
  renderWorkspace();
});

document.getElementById("role-select").addEventListener("change", () => {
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

// Initialize Drag-and-Drop and load bug reports
setupKanbanDragAndDrop();
loadBugReports();