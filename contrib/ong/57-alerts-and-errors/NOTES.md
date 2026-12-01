# Task #__ — page name

**What I made:**
- Built the Admin Alerts and Errors monitoring page (`index.html`, `style.css`, `script.js`) displaying system exceptions, AI pipeline warnings, and security alerts with distinct color-coded statuses (`Open` = amber, `Investigating` = purple, `Resolved` = green).
- Added **Interactive KPI Filter Cards** (`All Alerts & Errors`, `Active Critical`, `Open / Investigating`, `Resolved`) with `Viewing` badges, Severity & Service dropdown filters, search bar, and numbered pagination (`‹ Prev | 1 | 2 | 3 | Next ›`).
- Implemented **Business Logic Rules & Error Handling**:
  1. **Priority Sorting:** Unresolved alerts (`Open` / `Investigating`) always appear above `Resolved` logs, ordered by Severity (`Critical > Warning > Info`) and newest timestamp.
  2. **Instant Diagnostic Log Inspection:** Clicking **Investigate** transitions the alert to `Investigating` (purple badge/button) and immediately opens the stack trace modal; clicking **🔎 Investigating** reopens the log anytime.
  3. **Resolution Safeguard:** Marking an alert as `Resolved` opens a confirmation modal requiring a resolution category, a detailed explanation (min 10 chars), and a verification checkbox (with an extra red warning for `Critical` faults).
  4. **State Lock & Local Fallback:** Disabled redundant Resolve actions once closed, escaped all rendered strings (`escapeHTML`), and added `file://` JSON fallback.

**What is not finished / I was unsure about:**
- Currently reads from `mock/alerts.json` (12 sample alerts). Will connect to the FastAPI backend endpoints in Task #60.

**How to look at it:** open `index.html` in Chrome.
