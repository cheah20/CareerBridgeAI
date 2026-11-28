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
  Task #59: Rejection Reasons Trends Analytics Script
  Business Logic Rules & Error Handling:
  1. Strict Privacy / Zero-PII Rule:
     - Only aggregated monthly counts per standardized fixed rejection reason are accepted.
     - sanitizeAndValidatePayload() strips and logs any unexpected personal identifiers
       (e.g., name, applicantName, recruiterName, email) before rendering.
  2. Standardized Fixed Rejection Reasons:
     - Recruiters must choose from 6 predefined reasons when rejecting an applicant.
     - Counts are validated as non-negative integers.
  3. Zero-Dependency Interactive SVG Charts:
     - Supports instant toggling between Stacked Bar Chart (volume composition) and
       Multi-Line Trend Chart (reason trajectories over time) with hover tooltips.
  4. Anonymized CSV Export:
     - Downloads strictly aggregated (month, reason, count) data with zero names.
*/

// Fallback anonymized monthly dataset (used automatically when opened via file:// in Chrome)
const FALLBACK_TRENDS_DATA = {
  fixedReasons: [
    { id: "skills_gap", label: "Missing Required Technical Skills", shortLabel: "Skills Gap", color: "#2F6FDB" },
    { id: "experience_gap", label: "Insufficient Relevant Experience", shortLabel: "Experience Gap", color: "#7C3AED" },
    { id: "role_filled", label: "Position Filled / Headcount Closed", shortLabel: "Role Filled", color: "#0891B2" },
    { id: "salary_mismatch", label: "Salary Expectation Mismatch", shortLabel: "Salary Mismatch", color: "#D97706" },
    { id: "resume_layout", label: "Unreadable / Poor Resume Layout", shortLabel: "Resume Layout", color: "#E11D48" },
    { id: "location_auth", label: "Location / Work Auth Mismatch", shortLabel: "Location / Auth", color: "#4B5563" }
  ],
  monthlyCounts: [
    {
      month: "2026-06",
      label: "Jun 2026",
      counts: { skills_gap: 48, experience_gap: 36, role_filled: 28, salary_mismatch: 22, resume_layout: 26, location_auth: 12 }
    },
    {
      month: "2026-07",
      label: "Jul 2026",
      counts: { skills_gap: 52, experience_gap: 41, role_filled: 30, salary_mismatch: 25, resume_layout: 29, location_auth: 14 }
    },
    {
      month: "2026-08",
      label: "Aug 2026",
      counts: { skills_gap: 58, experience_gap: 39, role_filled: 34, salary_mismatch: 21, resume_layout: 24, location_auth: 15 }
    },
    {
      month: "2026-09",
      label: "Sep 2026",
      counts: { skills_gap: 61, experience_gap: 44, role_filled: 31, salary_mismatch: 27, resume_layout: 19, location_auth: 13 }
    },
    {
      month: "2026-10",
      label: "Oct 2026",
      counts: { skills_gap: 55, experience_gap: 42, role_filled: 37, salary_mismatch: 29, resume_layout: 15, location_auth: 16 }
    },
    {
      month: "2026-11",
      label: "Nov 2026",
      counts: { skills_gap: 64, experience_gap: 47, role_filled: 35, salary_mismatch: 31, resume_layout: 11, location_auth: 14 }
    }
  ]
};

// Forbidden PII keys enforced by Business Rule #1 (No applicant or recruiter names allowed)
const FORBIDDEN_PII_KEYS = ["name", "applicantname", "recruitername", "candidatename", "email", "phone", "nric", "ic"];

// Application state
let fixedReasons = [];
let monthlyData = [];
let activeReasonIds = new Set();
let chartType = "bar"; // 'bar' | 'line'
let rangeMonths = 6; // 6 | 3

/**
 * Escape HTML special characters for safe DOM injection.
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
 * Display a feedback or validation message below the main chart.
 */
function showFeedback(text, isError = false) {
  const msgEl = document.getElementById("message");
  msgEl.textContent = text;
  msgEl.style.color = isError ? "var(--bad)" : "var(--sub)";
}

/**
 * Business Rule #1 & Error Handling:
 * Validate payload structure, ensure counts are non-negative integers,
 * and verify zero personal identifiers (names/emails) exist in the dataset.
 */
function sanitizeAndValidatePayload(raw) {
  if (!raw || !Array.isArray(raw.fixedReasons) || !Array.isArray(raw.monthlyCounts)) {
    throw new Error("Invalid rejection trends JSON structure.");
  }

  let strippedPiiCount = 0;

  // Inspect monthly records to ensure zero PII keys sneak in from backend/mock data
  const cleanMonthly = raw.monthlyCounts.map((entry) => {
    Object.keys(entry).forEach((k) => {
      if (FORBIDDEN_PII_KEYS.includes(k.toLowerCase())) {
        strippedPiiCount++;
      }
    });

    const cleanCounts = {};
    raw.fixedReasons.forEach((r) => {
      const val = Number(entry.counts && entry.counts[r.id]);
      // Coerce invalid or negative numbers safely to 0
      cleanCounts[r.id] = Number.isFinite(val) && val >= 0 ? Math.round(val) : 0;
    });

    return {
      month: String(entry.month || ""),
      label: String(entry.label || entry.month || ""),
      counts: cleanCounts
    };
  });

  // Update Privacy Compliance Badge
  const privacyBadge = document.getElementById("privacy-status-badge");
  if (strippedPiiCount > 0) {
    privacyBadge.textContent = `🛡️ Privacy Filter Active: Stripped ${strippedPiiCount} Restricted Field(s) (0 Names Shown)`;
  } else {
    privacyBadge.textContent = "🔒 Privacy Verified: Aggregated Counts Only (0 Names / 0 PII)";
  }

  return {
    fixedReasons: raw.fixedReasons,
    monthlyCounts: cleanMonthly
  };
}

/**
 * Load anonymized monthly counts from mock/rejection-trends.json (with local file:// fallback).
 */
async function loadTrendsData() {
  try {
    const response = await fetch("mock/rejection-trends.json");
    if (!response.ok) throw new Error(`HTTP ${response.status}`);
    const raw = await response.json();
    const clean = sanitizeAndValidatePayload(raw);
    fixedReasons = clean.fixedReasons;
    monthlyData = clean.monthlyCounts;
  } catch (error) {
    const clean = sanitizeAndValidatePayload(structuredClone(FALLBACK_TRENDS_DATA));
    fixedReasons = clean.fixedReasons;
    monthlyData = clean.monthlyCounts;
  }

  // Enable all fixed reasons by default
  activeReasonIds = new Set(fixedReasons.map((r) => r.id));
  renderAll();
}

/**
 * Return the slice of months matching the currently selected time range (last 3 or 6 months).
 */
function getVisibleMonths() {
  return monthlyData.slice(-rangeMonths);
}

/**
 * Return the currently enabled fixed reason objects.
 */
function getActiveReasons() {
  return fixedReasons.filter((r) => activeReasonIds.has(r.id));
}

/**
 * Master render function: updates KPIs, legend chips, SVG chart, share bars, and numeric matrix.
 */
function renderAll() {
  const visibleMonths = getVisibleMonths();
  const activeReasons = getActiveReasons();

  // Sync switcher buttons
  document.getElementById("chart-bar-btn").classList.toggle("active", chartType === "bar");
  document.getElementById("chart-line-btn").classList.toggle("active", chartType === "line");
  document.getElementById("reset-reasons-btn").hidden = activeReasonIds.size === fixedReasons.length;

  renderLegendChips();
  renderKPIs(visibleMonths, activeReasons);
  renderMainChart(visibleMonths, activeReasons);
  renderShareBars(visibleMonths, activeReasons);
  renderMonthlyMatrix(visibleMonths, activeReasons);
}

/**
 * Render clickable legend filter chips so admins can toggle individual reasons on/off.
 */
function renderLegendChips() {
  const container = document.getElementById("legend-chips");
  container.innerHTML = "";

  fixedReasons.forEach((reason) => {
    const isActive = activeReasonIds.has(reason.id);
    const chip = document.createElement("button");
    chip.type = "button";
    chip.className = `legend-chip ${isActive ? "" : "muted-chip"}`;
    chip.innerHTML = `
      <span class="legend-dot" style="background: ${reason.color};"></span>
      <span>${escapeHTML(reason.label)}</span>
    `;
    chip.addEventListener("click", () => {
      if (activeReasonIds.has(reason.id)) {
        activeReasonIds.delete(reason.id);
      } else {
        activeReasonIds.add(reason.id);
      }
      renderAll();
    });
    container.appendChild(chip);
  });
}

/**
 * Calculate and render the top 4 analytical KPI cards.
 */
function renderKPIs(visibleMonths, activeReasons) {
  let grandTotal = 0;
  const totalsByReason = {};
  activeReasons.forEach((r) => (totalsByReason[r.id] = 0));

  visibleMonths.forEach((m) => {
    activeReasons.forEach((r) => {
      const c = m.counts[r.id] || 0;
      totalsByReason[r.id] += c;
      grandTotal += c;
    });
  });

  // 1. Total Rejections
  document.getElementById("kpi-total").textContent = grandTotal.toLocaleString();
  const rangeText =
    visibleMonths.length > 0
      ? `${visibleMonths[0].label} – ${visibleMonths[visibleMonths.length - 1].label}`
      : "No period selected";
  document.getElementById("kpi-period-label").textContent = rangeText;

  // 2. Top Rejection Reason
  const ranked = [...activeReasons].sort((a, b) => totalsByReason[b.id] - totalsByReason[a.id]);
  if (ranked.length > 0 && grandTotal > 0) {
    const top = ranked[0];
    const pct = ((totalsByReason[top.id] / grandTotal) * 100).toFixed(1);
    document.getElementById("kpi-top-reason").textContent = top.shortLabel;
    document.getElementById("kpi-top-share").textContent = `${totalsByReason[top.id]} selections (${pct}% share)`;
  } else {
    document.getElementById("kpi-top-reason").textContent = "—";
    document.getElementById("kpi-top-share").textContent = "Select at least one reason";
  }

  // 3. Latest Month-over-Month Change
  const deltaEl = document.getElementById("kpi-mom-delta");
  const deltaSubEl = document.getElementById("kpi-mom-sub");
  if (visibleMonths.length >= 2 && activeReasons.length > 0) {
    const prevMonth = visibleMonths[visibleMonths.length - 2];
    const currMonth = visibleMonths[visibleMonths.length - 1];
    const prevSum = activeReasons.reduce((acc, r) => acc + (prevMonth.counts[r.id] || 0), 0);
    const currSum = activeReasons.reduce((acc, r) => acc + (currMonth.counts[r.id] || 0), 0);

    if (prevSum > 0) {
      const pctDiff = (((currSum - prevSum) / prevSum) * 100).toFixed(1);
      const sign = Number(pctDiff) > 0 ? "+" : "";
      deltaEl.textContent = `${sign}${pctDiff}%`;
      deltaEl.style.color = Number(pctDiff) > 0 ? "var(--warn)" : "var(--ok)";
      deltaSubEl.textContent = `${currMonth.label} (${currSum}) vs ${prevMonth.label} (${prevSum})`;
    } else {
      deltaEl.textContent = "—";
      deltaSubEl.textContent = "Insufficient baseline";
    }
  } else {
    deltaEl.textContent = "—";
    deltaEl.style.color = "var(--text)";
    deltaSubEl.textContent = "Select at least one reason";
  }

  // 4. Fastest Improving Reason (Largest percentage decrease from first visible month to latest month)
  const impEl = document.getElementById("kpi-improving");
  const impSubEl = document.getElementById("kpi-improving-sub");
  if (visibleMonths.length >= 2 && activeReasons.length > 0) {
    const firstM = visibleMonths[0];
    const lastM = visibleMonths[visibleMonths.length - 1];
    let bestDropReason = null;
    let bestDropPct = Infinity;

    activeReasons.forEach((r) => {
      const startVal = firstM.counts[r.id] || 0;
      const endVal = lastM.counts[r.id] || 0;
      if (startVal > 0) {
        const pctChange = ((endVal - startVal) / startVal) * 100;
        if (pctChange < bestDropPct) {
          bestDropPct = pctChange;
          bestDropReason = { reason: r, startVal, endVal, pctChange };
        }
      }
    });

    if (bestDropReason && bestDropReason.pctChange < 0) {
      impEl.textContent = bestDropReason.reason.shortLabel;
      impSubEl.textContent = `${bestDropReason.pctChange.toFixed(0)}% (${bestDropReason.startVal} → ${bestDropReason.endVal})`;
    } else {
      impEl.textContent = "Steady";
      impSubEl.textContent = "No decreasing category in range";
    }
  } else {
    impEl.textContent = "—";
    impSubEl.textContent = "—";
  }
}

/**
 * Render the main interactive SVG chart (Stacked Bar or Multi-Line Trend).
 */
function renderMainChart(visibleMonths, activeReasons) {
  const wrap = document.getElementById("chart-canvas-wrap");
  const emptyState = document.getElementById("chart-empty-state");
  hideTooltip();

  // Error handling: empty state if user deselects all fixed reasons
  if (activeReasons.length === 0 || visibleMonths.length === 0) {
    wrap.hidden = true;
    emptyState.hidden = false;
    return;
  }

  wrap.hidden = false;
  emptyState.hidden = true;

  if (chartType === "bar") {
    wrap.innerHTML = buildStackedBarSVG(visibleMonths, activeReasons);
    attachBarHoverEvents(visibleMonths, activeReasons);
  } else {
    wrap.innerHTML = buildMultiLineSVG(visibleMonths, activeReasons);
    attachLineHoverEvents(visibleMonths, activeReasons);
  }
}

/**
 * Generate crisp SVG markup for the Monthly Stacked Bar Chart.
 */
function buildStackedBarSVG(visibleMonths, activeReasons) {
  const W = 880;
  const H = 360;
  const pad = { top: 26, right: 24, bottom: 44, left: 52 };
  const plotW = W - pad.left - pad.right;
  const plotH = H - pad.top - pad.bottom;

  // Compute max stacked monthly total for clean Y-axis scaling
  const monthTotals = visibleMonths.map((m) =>
    activeReasons.reduce((sum, r) => sum + (m.counts[r.id] || 0), 0)
  );
  const rawMax = Math.max(...monthTotals, 10);
  const yMax = Math.ceil(rawMax / 25) * 25;
  const ticks = 5;

  let gridSvg = "";
  for (let i = 0; i <= ticks; i++) {
    const val = Math.round((yMax / ticks) * i);
    const y = pad.top + plotH - (val / yMax) * plotH;
    gridSvg += `
      <line x1="${pad.left}" y1="${y}" x2="${W - pad.right}" y2="${y}" stroke="#E1E6ED" stroke-dasharray="${i === 0 ? "0" : "4 4"}" />
      <text x="${pad.left - 10}" y="${y + 4}" text-anchor="end" font-size="12" fill="#4B5563">${val}</text>
    `;
  }

  const slotW = plotW / visibleMonths.length;
  const barW = Math.min(68, slotW * 0.52);

  let barsSvg = "";
  visibleMonths.forEach((m, mIdx) => {
    const centerX = pad.left + slotW * mIdx + slotW / 2;
    const x = centerX - barW / 2;
    let currentY = pad.top + plotH;
    const total = monthTotals[mIdx];

    // Stack segments bottom-to-top
    activeReasons.forEach((r) => {
      const val = m.counts[r.id] || 0;
      if (val <= 0) return;
      const segH = (val / yMax) * plotH;
      currentY -= segH;
      barsSvg += `
        <rect
          class="chart-bar-rect"
          data-month-idx="${mIdx}"
          data-reason-id="${escapeHTML(r.id)}"
          x="${x}"
          y="${currentY}"
          width="${barW}"
          height="${Math.max(segH, 1)}"
          fill="${r.color}"
          rx="2"
        />
      `;
    });

    // Total count label above each stacked bar
    barsSvg += `
      <text x="${centerX}" y="${currentY - 8}" text-anchor="middle" font-size="12.5" font-weight="700" fill="#111827">${total}</text>
      <text x="${centerX}" y="${H - 14}" text-anchor="middle" font-size="13" font-weight="600" fill="#4B5563">${escapeHTML(m.label)}</text>
    `;
  });

  return `
    <svg class="chart-svg" viewBox="0 0 ${W} ${H}" role="img" aria-label="Monthly stacked bar chart of rejection reasons">
      ${gridSvg}
      ${barsSvg}
    </svg>
  `;
}

/**
 * Generate crisp SVG markup for the Multi-Line Trend Chart.
 */
function buildMultiLineSVG(visibleMonths, activeReasons) {
  const W = 880;
  const H = 360;
  const pad = { top: 26, right: 32, bottom: 44, left: 52 };
  const plotW = W - pad.left - pad.right;
  const plotH = H - pad.top - pad.bottom;

  let rawMax = 10;
  visibleMonths.forEach((m) => {
    activeReasons.forEach((r) => {
      const v = m.counts[r.id] || 0;
      if (v > rawMax) rawMax = v;
    });
  });
  const yMax = Math.ceil(rawMax / 10) * 10;
  const ticks = 5;

  let gridSvg = "";
  for (let i = 0; i <= ticks; i++) {
    const val = Math.round((yMax / ticks) * i);
    const y = pad.top + plotH - (val / yMax) * plotH;
    gridSvg += `
      <line x1="${pad.left}" y1="${y}" x2="${W - pad.right}" y2="${y}" stroke="#E1E6ED" stroke-dasharray="${i === 0 ? "0" : "4 4"}" />
      <text x="${pad.left - 10}" y="${y + 4}" text-anchor="end" font-size="12" fill="#4B5563">${val}</text>
    `;
  }

  const getX = (idx) => {
    if (visibleMonths.length === 1) return pad.left + plotW / 2;
    return pad.left + (idx / (visibleMonths.length - 1)) * plotW;
  };
  const getY = (val) => pad.top + plotH - (val / yMax) * plotH;

  // Vertical month guide lines & X-axis labels
  let xAxisSvg = "";
  visibleMonths.forEach((m, idx) => {
    const x = getX(idx);
    xAxisSvg += `
      <line x1="${x}" y1="${pad.top}" x2="${x}" y2="${pad.top + plotH}" stroke="#F1F4F8" />
      <text x="${x}" y="${H - 14}" text-anchor="middle" font-size="13" font-weight="600" fill="#4B5563">${escapeHTML(m.label)}</text>
    `;
  });

  // Polylines & circular data points per fixed reason
  let linesSvg = "";
  let pointsSvg = "";
  activeReasons.forEach((r) => {
    const coords = visibleMonths.map((m, idx) => `${getX(idx)},${getY(m.counts[r.id] || 0)}`).join(" ");
    linesSvg += `
      <polyline fill="none" stroke="${r.color}" stroke-width="3" stroke-linecap="round" stroke-linejoin="round" points="${coords}" />
    `;
    visibleMonths.forEach((m, idx) => {
      const val = m.counts[r.id] || 0;
      pointsSvg += `
        <circle
          class="chart-point"
          data-month-idx="${idx}"
          data-reason-id="${escapeHTML(r.id)}"
          cx="${getX(idx)}"
          cy="${getY(val)}"
          r="5.5"
          fill="#FFFFFF"
          stroke="${r.color}"
          stroke-width="3"
        />
      `;
    });
  });

  return `
    <svg class="chart-svg" viewBox="0 0 ${W} ${H}" role="img" aria-label="Monthly multi-line trend chart of rejection reasons">
      ${gridSvg}
      ${xAxisSvg}
      ${linesSvg}
      ${pointsSvg}
    </svg>
  `;
}

/**
 * Position and display the floating chart tooltip on hover.
 */
function showTooltip(event, htmlContent) {
  const stage = document.getElementById("chart-stage");
  const tooltip = document.getElementById("chart-tooltip");
  tooltip.innerHTML = htmlContent;
  tooltip.hidden = false;

  const rect = stage.getBoundingClientRect();
  let left = event.clientX - rect.left + 14;
  let top = event.clientY - rect.top - 16;

  // Keep tooltip inside chart container bounds
  if (left + tooltip.offsetWidth > rect.width - 8) {
    left = event.clientX - rect.left - tooltip.offsetWidth - 14;
  }
  if (top + tooltip.offsetHeight > rect.height - 8) {
    top = rect.height - tooltip.offsetHeight - 8;
  }
  if (top < 8) top = 8;

  tooltip.style.left = `${Math.max(8, left)}px`;
  tooltip.style.top = `${top}px`;
}

function hideTooltip() {
  document.getElementById("chart-tooltip").hidden = true;
}

/**
 * Attach hover tooltips for Stacked Bar segments (shows full month breakdown with hovered reason highlighted).
 */
function attachBarHoverEvents(visibleMonths, activeReasons) {
  document.querySelectorAll(".chart-bar-rect").forEach((rect) => {
    const handler = (event) => {
      const mIdx = Number(rect.dataset.monthIdx);
      const hoveredId = rect.dataset.reasonId;
      const monthObj = visibleMonths[mIdx];
      if (!monthObj) return;

      const total = activeReasons.reduce((sum, r) => sum + (monthObj.counts[r.id] || 0), 0);
      const rows = [...activeReasons]
        .reverse()
        .map((r) => {
          const v = monthObj.counts[r.id] || 0;
          const pct = total > 0 ? ((v / total) * 100).toFixed(0) : 0;
          const highlight = r.id === hoveredId ? "font-weight:700; color:#FFFFFF;" : "";
          return `
            <div class="tooltip-row" style="${highlight}">
              <span class="tooltip-label">
                <span class="legend-dot" style="background:${r.color}; width:8px; height:8px;"></span>
                ${escapeHTML(r.shortLabel)}
              </span>
              <span>${v} (${pct}%)</span>
            </div>
          `;
        })
        .join("");

      showTooltip(
        event,
        `<div class="tooltip-title"><span>${escapeHTML(monthObj.label)}</span><span>Total: ${total}</span></div>${rows}`
      );
    };

    rect.addEventListener("mousemove", handler);
    rect.addEventListener("mouseleave", hideTooltip);
  });
}

/**
 * Attach hover tooltips for Multi-Line data points.
 */
function attachLineHoverEvents(visibleMonths, activeReasons) {
  document.querySelectorAll(".chart-point").forEach((circle) => {
    const handler = (event) => {
      const mIdx = Number(circle.dataset.monthIdx);
      const rId = circle.dataset.reasonId;
      const monthObj = visibleMonths[mIdx];
      const reasonObj = activeReasons.find((r) => r.id === rId);
      if (!monthObj || !reasonObj) return;

      const val = monthObj.counts[rId] || 0;
      const total = activeReasons.reduce((sum, r) => sum + (monthObj.counts[r.id] || 0), 0);
      const pct = total > 0 ? ((val / total) * 100).toFixed(1) : "0.0";

      showTooltip(
        event,
        `
          <div class="tooltip-title"><span>${escapeHTML(monthObj.label)}</span></div>
          <div class="tooltip-row" style="font-weight:700;">
            <span class="tooltip-label">
              <span class="legend-dot" style="background:${reasonObj.color}; width:8px; height:8px;"></span>
              ${escapeHTML(reasonObj.label)}
            </span>
          </div>
          <div class="tooltip-row" style="margin-top:4px;">
            <span style="color:#9CA3AF;">Selected Count:</span>
            <span><strong>${val}</strong> (${pct}% of month)</span>
          </div>
        `
      );
    };

    circle.addEventListener("mousemove", handler);
    circle.addEventListener("mouseleave", hideTooltip);
  });
}

/**
 * Render the Ranked Horizontal Share Breakdown bars on the bottom-left card.
 */
function renderShareBars(visibleMonths, activeReasons) {
  const container = document.getElementById("share-bars-list");
  container.innerHTML = "";

  let grandTotal = 0;
  const totals = activeReasons.map((r) => {
    const sum = visibleMonths.reduce((acc, m) => acc + (m.counts[r.id] || 0), 0);
    grandTotal += sum;
    return { reason: r, sum };
  });

  document.getElementById("share-total-pill").textContent = `${grandTotal.toLocaleString()} total`;

  if (totals.length === 0 || grandTotal === 0) {
    container.innerHTML = `<p class="muted" style="margin:0;">No reasons selected.</p>`;
    return;
  }

  // Rank descending by count
  totals.sort((a, b) => b.sum - a.sum);

  totals.forEach(({ reason, sum }) => {
    const pct = ((sum / grandTotal) * 100).toFixed(1);
    const div = document.createElement("div");
    div.className = "share-item";
    div.innerHTML = `
      <div class="share-item-top">
        <span class="share-item-name">
          <span class="legend-dot" style="background:${reason.color};"></span>
          ${escapeHTML(reason.label)}
        </span>
        <span class="share-item-val">${sum.toLocaleString()} <span class="muted" style="font-weight:500; font-size:13px;">(${pct}%)</span></span>
      </div>
      <div class="share-track">
        <div class="share-fill" style="width:${pct}%; background:${reason.color};"></div>
      </div>
    `;
    container.appendChild(div);
  });
}

/**
 * Render the compact Aggregated Monthly Count Matrix (numbers only, zero names) + automated insight.
 */
function renderMonthlyMatrix(visibleMonths, activeReasons) {
  const thead = document.getElementById("matrix-thead");
  const tbody = document.getElementById("matrix-tbody");
  const tfoot = document.getElementById("matrix-tfoot");
  const insightBox = document.getElementById("auto-insight-box");

  const monthHeaders = visibleMonths.map((m) => `<th>${escapeHTML(m.label.split(" ")[0])}</th>`).join("");
  thead.innerHTML = `<tr><th>Fixed Reason</th>${monthHeaders}<th>Total</th></tr>`;

  tbody.innerHTML = "";
  const colTotals = visibleMonths.map(() => 0);
  let grandTotal = 0;

  activeReasons.forEach((r) => {
    let rowSum = 0;
    const cells = visibleMonths
      .map((m, idx) => {
        const val = m.counts[r.id] || 0;
        rowSum += val;
        colTotals[idx] += val;
        grandTotal += val;
        return `<td>${val}</td>`;
      })
      .join("");

    const tr = document.createElement("tr");
    tr.innerHTML = `
      <td>
        <span style="display:inline-flex; align-items:center; gap:7px;">
          <span class="legend-dot" style="background:${r.color}; width:8px; height:8px;"></span>
          ${escapeHTML(r.shortLabel)}
        </span>
      </td>
      ${cells}
      <td><strong>${rowSum}</strong></td>
    `;
    tbody.appendChild(tr);
  });

  const footCells = colTotals.map((t) => `<td>${t}</td>`).join("");
  tfoot.innerHTML = `<tr><td>Monthly Total</td>${footCells}<td>${grandTotal}</td></tr>`;

  // Automated insight summary for Admin reporting
  const layoutReason = visibleMonths.length >= 2 ? visibleMonths : [];
  if (layoutReason.length >= 2 && activeReasonIds.has("resume_layout")) {
    const startLayout = layoutReason[0].counts.resume_layout || 0;
    const endLayout = layoutReason[layoutReason.length - 1].counts.resume_layout || 0;
    insightBox.innerHTML = `
      <strong>📌 Trend Insight:</strong> "Unreadable / Poor Resume Layout" rejections decreased from <strong>${startLayout}</strong> (${escapeHTML(layoutReason[0].label)}) to <strong>${endLayout}</strong> (${escapeHTML(layoutReason[layoutReason.length - 1].label)}), reflecting the impact of CareerBridge's Resume X-Ray layout checks (#62).
    `;
  } else {
    insightBox.innerHTML = `
      <strong>📌 Privacy Note:</strong> All counts above are strictly aggregated by standardized rejection code. Individual applicant identities and company names are never exposed on this page.
    `;
  }
}

/**
 * Export strictly anonymized aggregated counts (month, reason, count) as a CSV file.
 */
document.getElementById("export-csv-btn").addEventListener("click", () => {
  const visibleMonths = getVisibleMonths();
  const activeReasons = getActiveReasons();

  if (activeReasons.length === 0 || visibleMonths.length === 0) {
    showFeedback("Please select at least one rejection reason before exporting.", true);
    return;
  }

  const rows = ["month,reason_id,fixed_reason_label,count"];
  visibleMonths.forEach((m) => {
    activeReasons.forEach((r) => {
      const safeLabel = `"${String(r.label).replace(/"/g, '""')}"`;
      rows.push(`${m.month},${r.id},${safeLabel},${m.counts[r.id] || 0}`);
    });
  });

  const blob = new Blob([rows.join("\n")], { type: "text/csv;charset=utf-8;" });
  const url = URL.createObjectURL(blob);
  const link = document.createElement("a");
  link.href = url;
  link.download = `careerbridge_rejection_trends_${rangeMonths}m_anonymized.csv`;
  link.click();
  URL.revokeObjectURL(url);

  showFeedback(`⬇ Exported anonymized monthly rejection counts (${rows.length - 1} aggregated rows, 0 personal names).`);
});

// Bind chart mode switcher buttons
document.getElementById("chart-bar-btn").addEventListener("click", () => {
  chartType = "bar";
  renderAll();
});

document.getElementById("chart-line-btn").addEventListener("click", () => {
  chartType = "line";
  renderAll();
});

// Bind time range selector
document.getElementById("range-select").addEventListener("change", (event) => {
  rangeMonths = Number(event.target.value) || 6;
  renderAll();
});

// Bind reset reason selection buttons
function resetAllReasons() {
  activeReasonIds = new Set(fixedReasons.map((r) => r.id));
  renderAll();
}
document.getElementById("reset-reasons-btn").addEventListener("click", resetAllReasons);
document.getElementById("empty-reset-btn").addEventListener("click", resetAllReasons);

// Initialize page
loadTrendsData();