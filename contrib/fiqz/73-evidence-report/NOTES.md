# Task #73 — Agent evidence report page

**What I made:**
- A page that grows from the applicant detail page (37) and shows the agent's evidence report for one applicant. It shows every field in `evidence-report.json`:
  - header: `candidate`, `job`, `application_id`, `status`
  - `match` as a number and a bar
  - each item in `skills`: `skill`, `required`, `evidence_level`, `proof`, `source`
  - `missing` as a list
  - `candidate_reply`: `question`, `answer`, `link`, `evidence_level`, `consent`
  - `note` at the bottom
- Evidence levels look different, not only in colour: verified = solid green, documented = green outline, self-reported = dashed orange, hypothetical = dotted grey. A legend sits under the table.
- Small summary cards are counted from the data (skills with proof, missing skills, reply received). Nothing is typed in by hand.
- The page does not have any approve/reject buttons. The note says the recruiter decides, so it only shows evidence.
- If `consent` is `false`, the answer and link are hidden. If a link is not a web link (`http`/`https`) it is shown but not clickable. All text is added with `textContent`, so text from the agent cannot inject HTML.

**What is not finished / I was unsure about:**
- The short meanings in the legend (for example "Verified = checked against an outside source") are my own words.
- I did not link the "missing" list to the candidate's answer, because the sample does not say which missing skill the question is about.
- I only had one sample, so I could not check a report with no skills or no reply against real agent output. I tested those cases with my own edited copies of the JSON.

**How to look at it:** open `index.html` in Chrome. The page reads `evidence-report.json`; when opened by double-click, Chrome cannot read that file, so it uses the same data from `data.js`. Cheah can swap `evidence-report.json` for real agent output and, when the page is served from a web server, it will show the new data. (`data.js` is only the backup copy.)