# Task #__ — page name

**What I made:**
- Built the Admin Bug Reports page (`index.html`, `style.css`, `script.js`) using a **Jira-style 3-Column Kanban Board** (`Open` | `In Progress` | `Resolved`) as the default layout, plus a 1-click **View Switcher** to toggle to a paginated **Table View** (`‹ Prev | 1 | 2 | 3 | Next ›`) when browsing large lists.
- Added a compact Jira-style filter strip featuring a **🔥 High-Priority Open** quick-toggle pill, Priority filter, Reporter Role filter, and live search bar shared across both views.
- Implemented **Business Logic Rules & Error Handling**:
  1. **Drag-and-Drop with Validation Enforcement:** Admins can drag cards from `Open` to `In Progress`. Dragging any card into `Resolved` automatically intercepts the drop and opens the mandatory Resolution Confirmation Modal so validation rules cannot be bypassed. Resolved cards are audit-locked (non-draggable).
  2. **Instant Triage & Repro Inspector:** Clicking **Start Fix** moves a bug to `In Progress` (purple) and immediately opens the Bug Details Modal displaying Environment, numbered Steps to Reproduce, and Expected vs. Actual Behavior.
  3. **Resolution Safeguard:** Resolving a bug requires selecting a resolution outcome, writing >= 10 characters of fix verification notes, and ticking a confirmation checkbox (with an extra red safeguard warning for `High` priority bugs).
  4. **Security & Local Fallback:** Escaped all user-submitted text via `escapeHTML()` and added `file://` JSON fallback.
  
**What is not finished / I was unsure about:**
- Currently loads from `mock/bug-reports.json` (12 sample bug reports). Will connect to the FastAPI backend endpoints in Task #60.
**How to look at it:** open `index.html` in Chrome.
