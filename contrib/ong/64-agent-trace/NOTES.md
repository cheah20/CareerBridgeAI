# Task #64 — Agent Trace and Audit Page

**What I made:**
- Built the Admin Agent Trace and Audit page (`index.html`, `style.css`, `script.js`, `mock/traces.json`) showing every step taken by AI agents, including the tool invoked, findings, internal reasoning, time taken (duration), token usage, estimated API costs, and final result.
- Added a **Dual View Switcher** (`Audit Table` and `Timeline View` with proportional mini latency bars), inspired by Task #58.
- Added **4 Interactive KPI Status Filter Cards** (`Total Agent Runs`, `Succeeded`, `Fallback / Warning`, `Failed / Blocked`) whose counts update live with active **Agent**, **Trigger Source**, **Date range (`From` – `To`)**, and **Keyword Search** (matches trace ID, tool, finding, timestamp, or linked record ID) filters, plus numbered pagination (`5 / 10 / 20` per page) and a live-computed **Telemetry Strip** (`Avg Latency`, `Total Steps`, `Total Tokens`, `Est. API Cost`).
- Built a **Step-by-Step Trace Inspector Modal** displaying:
  - Core metadata (`agent`, `trigger`, `model`, `status`, `durationMs`, `tokens`, `costUsd`, `timestamp`)
  - Cross-page `linkedIds` pills connecting directly to `#54`–`#58` and `#63` (`APR-701`–`APR-708`, `JOB-501`, `ALT-901`–`ALT-907`, `MDL-61-V12`, `BUG-301`, etc.)
  - PII-safe `inputParams` JSON summary
  - Execution waterfall with proportional duration bars, internal `reasoning`, `finding`, and expandable tool `input` / `output` JSON blocks
  - Expandable raw trace JSON viewer + **Copy Trace JSON** button
- Implemented **Safe CSV Export** (handles comma-quoting and prefixes formula characters `=`, `+`, `-`, `@` to prevent CSV injection).
- Followed **XSS Safety (#65 aligned)**: escapes all rendered values with `escapeHTML()`, restricts dynamic CSS status tokens via an allowlist, and uses `data-action` / `data-id` event delegation with zero inline `onclick` handlers.
- Added `file://` JSON fallback so Chrome opens the page directly without needing a local server.
- Kept the **Dual View Switcher** (`Audit Table` showing the run summary bar + step-by-step rows, and `Timeline View` with proportional mini duration bars), **KPI Status Cards** (`Total Steps`, `OK (ok)`, `Retry / Waiting`, `Failed / Blocked`), filters by **`agent`**, **`started_by`**, **`date` range (`started_at`)**, and keyword search, numbered pagination, safe **CSV export** (all 12 official columns with formula-injection protection), **`escapeHTML()` XSS safety**, raw JSON viewer/copy, and a `file://` fallback matching `run_1042`.


**What is not finished / I was unsure about:**
- The current sample file (`agent-trace.json`) contains a single run object (`run_1042`), so the page automatically supports both a single JSON object and an array of run objects once live agent traces are wired in (`#60`).
- Confirm whether future live traces will add extra status values beyond `waiting_for_user`, `ok`, and `retry` — unknown statuses currently display with a neutral `info` badge without breaking the layout.

**How to look at it:** open `index.html` in Chrome.
