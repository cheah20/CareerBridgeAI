# Task #74: Evidence reply form

Shows the job seeker what the recruiter's agent asked: the question, a box to reply with text, a file or a link, and a Decline button. It is a demo: nothing is sent.

| File | What it is |
|---|---|
| `index.html` | The page |
| `style.css` | Shared CareerBridge look, plus my styles at the bottom |
| `script.js` | Reads the request and runs the form |
| `evidence-reply.json` | Sample request from Cheah (`contrib/_samples/agent/`). Cheah swaps this for the real agent output |
| `data.js` | A copy of the JSON, used only when the page is opened by double-click |
| `NOTES.md` | What I made and what I was unsure about |

Open `index.html` in Chrome. If you change `evidence-reply.json`, also change `data.js` (or serve the folder with `python -m http.server`).