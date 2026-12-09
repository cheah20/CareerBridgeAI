# Task #73: Agent evidence report page

Shows the recruiter's evidence report for one applicant: each required skill with the resume line that proves it, what is missing, and the candidate's answer to the agent's question.

| File | What it is |
|---|---|
| `index.html` | The page |
| `style.css` | Shared CareerBridge look, plus my styles at the bottom |
| `script.js` | Reads the report and draws the page |
| `evidence-report.json` | Sample report from Cheah (`contrib/_samples/agent/`). Cheah swaps this for the real agent output |
| `data.js` | A copy of the JSON, used only when the page is opened by double-click |
| `NOTES.md` | What I made and what I was unsure about |

Open `index.html` in Chrome. If you change `evidence-report.json`, also change `data.js` (or serve the folder with `python -m http.server`).