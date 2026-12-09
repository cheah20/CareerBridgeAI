# Task #74 — Evidence reply form

**What I made:**
- The page a job seeker sees when the recruiter's agent asks for proof of a skill. It shows every field in `evidence-reply.json`:
  - header: `company`, `job`, `request_id`, `status` (as a label)
  - the request: `skill`, `question`, and `why` in a box called "Why am I being asked?"
  - `reply_with` decides which boxes appear: `text` = answer box (up to 1000 characters), `file` = file chooser, `link` = web link box
  - `can_decline` decides whether a Decline button is shown. Decline asks "Are you sure?" first.
- Checks before sending: at least one reply is filled in, the link starts with http:// or https://, the file is not bigger than 5 MB, and the consent box is ticked.
- If `status` is not `open`, the form is switched off.
- After Send or Decline the page shows what happened, with a "Start over (demo)" button so it can be tried again.
- **Demo only:** nothing is sent or uploaded. All text is added with `textContent`, so text from the agent cannot inject HTML.

**What is not finished / I was unsure about:**
- **Consent tick box:** the sample reply file has no consent field, but the evidence report (#73) shows `consent`, so I added a required tick box ("I agree to share this reply with the recruiter for this job"). Please check this with Cheah.
- **Limits are my guesses:** 1000 characters, 5 MB, and the file types (PDF, image, Word, text). Cheah did not give any.
- **Decline wording:** the sample does not say what happens after a decline, so the message only says the assistant will not get an answer for this skill.
- I only know the status `open`. For other values (`answered`, `declined`) I made my own labels; any other value is shown as it is, with the form switched off.
- I tested other data (only a link, no decline, closed request) with my own edited copies of the JSON.

**How to look at it:** open `index.html` in Chrome. The page reads `evidence-reply.json`; when opened by double-click, Chrome cannot read that file, so it uses the same data from `data.js`. When the page is served from a web server and Cheah swaps `evidence-reply.json` for real agent output, it will show the new data. (`data.js` is only the backup copy.)