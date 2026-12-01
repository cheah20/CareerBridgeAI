# Task #__: back end

**Endpoints I made:**

| Method and path | Used by which page | What it does |
|---|---|---|
| `GET /health` | System / Keep-alive | Returns API health status and server timestamp |
| `GET /admin/dashboard` | `#31 Admin Dashboard` | Aggregates live user counts by role, pending reviews, active AI model, and system health |
| `GET /admin/users` | `#32 Users & Roles` | Lists users with optional `role`, `status`, and `search` filters |
| `PATCH /admin/users/{user_id}` | `#32 Users & Roles` | Updates non-Admin user details/role/status; enforces email validation, duplicate email check, and Admin lock |
| `DELETE /admin/users/{user_id}` | `#32 Users & Roles` | Deletes a non-Admin user (blocks deleting Admin accounts with HTTP 403) |
| `GET /admin/companies` | `#54 Company Verification` | Lists company verification requests filtered by `status` or `search` |
| `POST /admin/companies/{company_id}/approve` | `#54 Company Verification` | Approves a company (requires `verified_checklist=true`) and syncs `companyVerified=true` to `#55` jobs |
| `POST /admin/companies/{company_id}/reject` | `#54 Company Verification` | Rejects a company with mandatory `category` and `details` (>= 10 chars) |
| `GET /admin/jobs` | `#55 Job Review` | Lists job postings strictly sorted descending by AI `riskScore` (highest risk first) |
| `POST /admin/jobs/{job_id}/approve` | `#55 Job Review` | Approves a job; enforces mandatory `override_reason` if `riskScore >= 70` or company is unverified |
| `POST /admin/jobs/{job_id}/reject` | `#55 Job Review` | Rejects a job posting with mandatory `category` and `details` (>= 10 chars) |
| `GET /admin/models` | `#56 AI Models & Datasets` | Lists AI model versions with accuracy, precision, recall, F1, and active production flag |
| `GET /admin/datasets` | `#56 AI Models & Datasets` | Lists curated and public datasets with license and record split details |
| `POST /admin/models/{model_id}/switch` | `#56 AI Models & Datasets` | Deploys or rolls back a model; guarantees 1 active model per pipeline and requires a reason on rollback/regression |
| `GET /admin/alerts` | `#57 Alerts & Errors` | Lists system alerts sorted by unresolved priority (`Critical > Warning > Info`) |
| `PATCH /admin/alerts/{alert_id}` | `#57 Alerts & Errors` | Marks an alert `Investigating` or `Resolved` (requires >= 10 char resolution note; locks once resolved) |
| `GET /admin/bugs` | `#58 Bug Reports` | Lists user bug reports sorted by unresolved status and priority (`High > Medium > Low`) |
| `PATCH /admin/bugs/{bug_id}` | `#58 Bug Reports` | Moves a bug across `Open`, `In Progress`, `Resolved` (requires >= 10 char fix note; locks once resolved) |
| `GET /admin/rejection-trends` | `#59 Rejection Trends` | Returns strictly anonymized monthly rejection counts per fixed reason (strips any PII/name fields) |
| `POST /admin/ai/explain-risk` | `#55 Job Review` (optional) | Calls OpenRouter via `llm.py` to explain job risk; falls back cleanly to rule-based sample text when no API key is set |

**Table fields I need** (Cheah creates the real tables):

| Table | Fields |
|---|---|
|---|---|
| `users` | `id`, `name`, `email` (unique), `role` (`Job Seeker` / `Recruiter` / `Admin`), `status` (`Active` / `Disabled`), `created_at` |
| `companies` | `id`, `name`, `reg_no`, `industry`, `size`, `location`, `address`, `website`, `description`, `contact_name`, `contact_email`, `documents_json`, `status` (`Waiting` / `Approved` / `Rejected`), `rejection_reason`, `submitted_at` |
| `job_reviews` | `id`, `company_id`, `title`, `salary`, `location`, `description`, `risk_score` (0–100), `ai_reasons_json`, `trigger_keywords_json`, `status` (`Waiting` / `Approved` / `Rejected`), `decision_note`, `submitted_at` |
| `ai_models` | `id`, `version`, `name`, `pipeline`, `accuracy`, `precision`, `recall`, `f1`, `trained_date`, `dataset_name`, `is_active`, `deploy_note` |
| `ai_datasets` | `id`, `name`, `pipeline`, `records_summary`, `split`, `license`, `source_url`, `updated_at` |
| `system_alerts` | `id`, `code`, `title`, `service`, `severity` (`Critical` / `Warning` / `Info`), `status` (`Open` / `Investigating` / `Resolved`), `description`, `stack_trace`, `resolution_note`, `occurred_at` |
| `bug_reports` | `id`, `title`, `module`, `reporter_name`, `reporter_role`, `priority` (`High` / `Medium` / `Low`), `status` (`Open` / `In Progress` / `Resolved`), `environment`, `steps_json`, `expected`, `actual`, `resolution_note`, `submitted_at` |
| `application_rejections` | `id`, `month` (`YYYY-MM`), `reason_code` (fixed enum: `skills_gap`, `experience_gap`, `role_filled`, `salary_mismatch`, `resume_layout`, `location_auth`), `created_at` — **no applicant/recruiter names returned in admin analytics** |

**What is not finished / I was unsure about:**
- Uses `sample_data.json` via `store.py` (no Supabase connection yet).
- Role-based JWT authentication middleware (blocking non-Admin tokens from `/admin/*`) will be wired during final integration and tested in Task #65.

**How to run it:** `fastapi dev main.py`, then open http://127.0.0.1:8000/docs
