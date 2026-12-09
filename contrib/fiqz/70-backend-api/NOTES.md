# Task #70: backend API

A small FastAPI app that reads and saves `sample_data.json` (made-up data). Run it with `fastapi dev main.py`, then open http://127.0.0.1:8000/docs to try every endpoint.

**Endpoints I made:**

| Method and path | Page it is meant for | What it does |
|---|---|---|
| `GET /company` | 33 Company profile | Returns the company. |
| `PUT /company` | 33 Company profile | Changes the fields you send (name, industry, size, address, website). `verification_status` cannot be changed here. |
| `GET /jobs` | 34 My job posts, 66 Job list | Returns jobs sorted by match score. Optional filters: `location`, `min_salary`, `work_type`, `experience_level`, `industry`, `status`. |
| `GET /jobs/{id}` | 67 Job detail | Returns one job, or 404. |
| `POST /jobs` | 35 Create job | Adds a job as a draft. The match score is a fixed placeholder (80) until a real matching is connected. |
| `PATCH /jobs/{id}` | 34 My job posts | Changes the fields you send. |
| `GET /jobs/{id}/applicants` | 36 Applicants | Returns the applications for that job, best match first. |
| `GET /applications/{id}` | 37 Applicant detail | Returns one application with its `status_history`, or 404. |
| `PATCH /applications/{id}/status` | 38 Interview and status, 69 Rejection reason | Changes the status and adds a line to `status_history`. Statuses: Applied, Under Review, Shortlisted, Interview, Offer, Hired, Rejected, Withdrawn. **Rejected needs one of four reasons** (`Missing skill`, `Not enough experience`, `Missing certificate`, `Role filled`); a reason with any other status is refused. |
| `POST /interviews` | 38 Interview and status | Saves an interview (`application_id`, `interview_date` as YYYY-MM-DD, `interview_time` as HH:MM, `location_or_link`, `notes`) and moves the application to `Interview`. It does not send an email. |
| `POST /simulator/counts` | 68 Talent simulator | Real counts over the 400 made-up profiles (from task #72): how many fit the enabled requirements, and how many each requirement shuts out. |
| `POST /recruiter/talent-simulator` | 68 Talent simulator | Task #72: send the requirements, get back the total and the count for each requirement. |
| `POST /jobs/extract-skills` | 35 Create job | Task #71: send `{"text": "..."}`, get back `required` and `nice_to_have` skills. |
| `POST /ai/summary` | optional | One-sentence summary of a job description. Works without an API key (returns the first 120 characters). |
| `GET /health` | | Says the service is running. |

**Database table fields needed (for Supabase tables):**
- `companies`: `id`, `owner_id`, `name`, `industry`, `size`, `address`, `website`, `verification_status`
- `jobs`: `id`, `company_id`, `title`, `description`, `location`, `min_salary`, `max_salary`, `work_type`, `work_mode`, `experience_level`, `industry`, `required_skills`, `vacancy_count`, `closing_date`, `status`
- `applications`: `id`, `job_id`, `candidate_id`, `resume_id`, `match_score`, `matching_skills`, `missing_skills`, `status`, `rejection_reason`
- `application_status_history`: `id`, `application_id`, `from_status`, `to_status`, `changed_by`, `changed_at`
- `interviews`: `id`, `application_id`, `interview_date`, `interview_time`, `location_or_link`, `notes`

**What is not finished / I was unsure about:**
- The pages (33 to 39 and 66 to 69) are not connected to this API yet; they still show their own sample data.
- Data lives in `sample_data.json` only. There is no login, so anyone who can reach the API can change data.
- `POST /jobs` gives every new job a placeholder match score of 80. Real matching is not connected.
- A status change writes today's date from the server clock; there is no "changed by" yet.
- The names of the endpoints are my own. If Cheah's real back end uses other names, only the paths in the pages need to change.

**How to run it:** `fastapi dev main.py`, then open http://127.0.0.1:8000/docs