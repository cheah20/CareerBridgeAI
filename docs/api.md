# API reference

This inventory comes from `app/api/` router decorators and the seeker mirror allowlists. `/docs` provides interactive request and response schemas and `/openapi.json` the machine-readable contract for the running configuration. Testing routes are registered only with testing mode enabled. Never expose that mode publicly.

Use `Authorization: Bearer` with a Supabase access token for signed-in routes. Active account status and role are checked on each request. Public routes are `/health` and published `/jobs` reads. `/internal/tick` accepts GitHub OIDC only. `/me`, bug reports and account deletion use the active caller. Seeker, recruiter and admin paths require their respective roles. Recruiter resource routes require the `company_id` query parameter and current company membership. UUID path values identify resources, not authorisation.

Bodies and query validation are defined in `app/schemas/jobs.py`, `app/api/admin.py`, and the handler signatures. Profile edits use PUT JSON; analysis task creation uses multipart input. Application creation requires job and owned completed resume IDs and explicit user action. Draft approval binds exact content and version; sharing requires its unexpired unused approval. Changing a draft invalidates approval. Preparing a coach plan does not save it until confirm.

Errors use HTTP 401 for missing or invalid authentication, 403 for refused roles, 404 for unavailable scoped resources, 409 for stale or blocked actions, 422 for invalid input and 503 for unavailable dependencies. Some database refusals use 400. Do not infer whether a foreign resource exists from a 404. Private file responses disable caching. Lists use bounded pagination where the router exposes it.

| Method | Path | Handler source |
|---|---|---|
| DELETE | `/account/deletion-request` | `admin.cancel_deletion` |
| POST | `/account/deletion-request` | `admin.request_deletion` |
| GET | `/admin/agent-traces` | `admin.agent_traces` |
| GET | `/admin/agent-traces/{run}` | `admin.agent_trace` |
| POST | `/admin/agents/tick` | `seeker.tick` |
| GET | `/admin/audit` | `admin.audit` |
| GET | `/admin/bug-reports` | `admin.bug_reports` |
| POST | `/admin/bug-reports/{report}/triage` | `admin.triage` |
| GET | `/admin/companies` | `jobs.review_companies` |
| POST | `/admin/companies/{company_id}/review` | `jobs.review_company` |
| GET | `/admin/dashboard` | `admin.dashboard` |
| GET | `/admin/deletion-requests` | `admin.deletions` |
| GET | `/admin/home` | `home.admin_home` |
| GET | `/admin/jobs` | `jobs.review_jobs` |
| POST | `/admin/jobs/{job_id}/review` | `jobs.review_job` |
| GET | `/admin/models` | `admin.models` |
| POST | `/admin/models/rollback` | `admin.rollback_model` |
| POST | `/admin/models/{version}/deploy` | `admin.deploy_model` |
| GET | `/admin/patrol` | `admin.patrol_status` |
| POST | `/admin/patrol/run` | `admin.patrol_run` |
| GET | `/admin/rejection-trends` | `jobs.rejection_trends` |
| GET | `/admin/reviews` | `admin.reviews` |
| GET | `/admin/standing-rules` | `admin.rules` |
| PUT | `/admin/standing-rules/{rule}` | `admin.edit_rule` |
| GET | `/admin/system-check` | `admin.system_check` |
| GET | `/admin/users` | `admin.users` |
| POST | `/admin/users/{target}/change` | `admin.change_user` |
| GET | `/bug-reports` | `admin.my_bugs` |
| POST | `/bug-reports` | `admin.report_bug` |
| GET | `/health` | `health.health` |
| POST | `/internal/tick` | `internal.tick` |
| GET | `/jobs` | `jobs.published` |
| GET | `/jobs/{job_id}` | `jobs.published_detail` |
| GET | `/me` | `users.read_me` |
| GET | `/recruiter/applications/{application_id}` | `jobs.applicant` |
| GET | `/recruiter/applications/{application_id}/email` | `jobs.email_draft` |
| POST | `/recruiter/applications/{application_id}/email` | `jobs.send_email` |
| PUT | `/recruiter/applications/{application_id}/interview` | `jobs.interview` |
| POST | `/recruiter/applications/{application_id}/report` | `jobs.prepare_report` |
| GET | `/recruiter/applications/{application_id}/report/{run_id}` | `jobs.report` |
| POST | `/recruiter/applications/{application_id}/report/{run_id}/continue` | `jobs.continue_report` |
| POST | `/recruiter/applications/{application_id}/report/{run_id}/request` | `jobs.report_request` |
| GET | `/recruiter/applications/{application_id}/requests` | `jobs.recruiter_requests` |
| POST | `/recruiter/applications/{application_id}/requests` | `jobs.draft_request` |
| PUT | `/recruiter/applications/{application_id}/requests/{request_id}` | `jobs.revise_request` |
| POST | `/recruiter/applications/{application_id}/requests/{request_id}/approve` | `jobs.approve_request` |
| POST | `/recruiter/applications/{application_id}/requests/{request_id}/share` | `jobs.share_request` |
| GET | `/recruiter/applications/{application_id}/resume` | `jobs.resume` |
| GET | `/recruiter/applications/{application_id}/resume/text` | `jobs.resume_text` |
| PUT | `/recruiter/applications/{application_id}/status` | `jobs.change_status` |
| GET | `/recruiter/company` | `jobs.company` |
| GET | `/recruiter/company/auto-reports` | `jobs.auto_reports` |
| PUT | `/recruiter/company/auto-reports` | `jobs.set_auto_reports` |
| PUT | `/recruiter/company` | `jobs.save_company` |
| GET | `/recruiter/home` | `home.recruiter_home` |
| GET | `/recruiter/jobs` | `jobs.company_jobs` |
| POST | `/recruiter/jobs` | `jobs.create_job` |
| DELETE | `/recruiter/jobs/{job_id}` | `jobs.delete_job` |
| GET | `/recruiter/jobs/{job_id}` | `jobs.company_job` |
| PUT | `/recruiter/jobs/{job_id}` | `jobs.save_job` |
| GET | `/recruiter/jobs/{job_id}/applicant-match` | `jobs.applicant_match` |
| GET | `/recruiter/jobs/{job_id}/applicants` | `jobs.applicants` |
| POST | `/recruiter/jobs/{job_id}/check` | `jobs.check_job` |
| POST | `/recruiter/jobs/{job_id}/close` | `jobs.close_job` |
| POST | `/recruiter/jobs/{job_id}/reopen` | `jobs.reopen_job` |
| POST | `/recruiter/jobs/{job_id}/submit` | `jobs.submit_job` |
| GET | `/recruiter/notifications` | `admin.recruiter_notifications` |
| POST | `/recruiter/notifications/{notification}/read` | `admin.recruiter_mark_read` |
| POST | `/seeker/agents/coach` | `seeker.start_coach` |
| GET | `/seeker/agents/entries/{entry_id}/coach` | `seeker.restore_coach` |
| POST | `/seeker/agents/entries/{entry_id}/draft` | `seeker.writing_draft` |
| GET | `/seeker/agents/missions/{mission_id}/practice` | `seeker.practice_pack` |
| POST | `/seeker/agents/missions/{mission_id}/practice/{skill:path}/done` | `seeker.practice_done` |
| GET | `/seeker/agents/runs/{run_id}` | `seeker.run` |
| POST | `/seeker/agents/runs/{run_id}/confirm` | `seeker.confirm` |
| POST | `/seeker/agents/runs/{run_id}/reply` | `seeker.reply` |
| POST | `/seeker/agents/runs/{run_id}/revise` | `seeker.revise` |
| GET | `/seeker/applications` | `jobs.applications` |
| POST | `/seeker/applications` | `jobs.apply` |
| GET | `/seeker/applications/{application_id}` | `jobs.application` |
| GET | `/seeker/applications/{application_id}/history` | `jobs.history` |
| GET | `/seeker/applications/{application_id}/requests` | `jobs.candidate_requests` |
| POST | `/seeker/applications/{application_id}/requests/{request_id}/reply` | `jobs.candidate_reply` |
| POST | `/seeker/applications/{application_id}/withdraw` | `jobs.withdraw` |
| GET | `/seeker/catalog` | `seeker.catalog` |
| GET | `/seeker/home` | `home.seeker_home` |
| GET | `/seeker/jobs/recommended` | `jobs.recommended` |
| GET | `/seeker/logbook` | `seeker.logbook_list` |
| GET | `/seeker/logbook/{entry_id}` | `seeker.logbook_entry` |
| POST | `/seeker/logbook/{entry_id}/advice` | `seeker.advice` |
| POST | `/seeker/logbook/{entry_id}/feedback` | `seeker.feedback` |
| PUT | `/seeker/logbook/{entry_id}/profile` | `seeker.edit_profile` |
| POST | `/seeker/logbook/{entry_id}/whatif` | `seeker.whatif` |
| GET | `/seeker/logbook/{entry_id}/xray` | `seeker.xray` |
| GET | `/seeker/missions` | `seeker.missions` |
| POST | `/seeker/missions/{mission_id}/steps/{n}/done` | `seeker.step_done` |
| GET | `/seeker/drafts` | `admin.helper_drafts` |
| POST | `/seeker/drafts/{draft}/dismiss` | `admin.dismiss_draft` |
| GET | `/seeker/emails` | `admin.email_settings` |
| PUT | `/seeker/emails` | `admin.set_emails` |
| GET | `/seeker/notifications` | `admin.notifications` |
| POST | `/seeker/notifications/{notification}/read` | `admin.mark_read` |
| GET | `/seeker/profile` | `seeker.profile` |
| PUT | `/seeker/profile` | `seeker.save_profile` |
| GET | `/seeker/profile/diff` | `seeker.profile_diff` |
| GET | `/seeker/job-helper` | `admin.job_helper_settings` |
| PUT | `/seeker/job-helper` | `admin.set_job_helper` |
| GET | `/seeker/reminders` | `admin.reminder_settings` |
| PUT | `/seeker/reminders` | `admin.reminders` |
| GET | `/seeker/resumes` | `seeker.resumes` |
| DELETE | `/seeker/resumes/{resume_id}` | `seeker.delete_resume` |
| POST | `/seeker/tasks` | `seeker.start_analysis` |
| GET | `/seeker/tasks/{task_id}` | `seeker.task_status` |
| GET | `/seeker/usage` | `seeker.usage` |
| POST | `/testing/agents/coach` | `agents.start_coach` |
| GET | `/testing/agents/demo` | `agents_demo.demo` |
| GET | `/testing/agents/digest` | `agents.away_digest` |
| POST | `/testing/agents/digest/read` | `agents.read_digest` |
| POST | `/testing/agents/entries/{entry_id}/draft` | `agents.writing_draft` |
| POST | `/testing/agents/events/apply` | `agents.apply` |
| POST | `/testing/agents/events/tick` | `agents.tick` |
| GET | `/testing/agents/heartbeat` | `agents.heartbeat_status` |
| PUT | `/testing/agents/heartbeat` | `agents.heartbeat_switch` |
| POST | `/testing/agents/jobs/check` | `agents.check_job` |
| POST | `/testing/agents/jobs/publish` | `agents.publish_job` |
| GET | `/testing/agents/missions/{mission_id}/practice` | `agents.practice_pack` |
| POST | `/testing/agents/missions/{mission_id}/practice/{skill:path}/done` | `agents.practice_done` |
| GET | `/testing/agents/notifications` | `agents.notifications` |
| GET | `/testing/agents/patrol` | `agents_demo.patrol_status` |
| GET | `/testing/agents/patrol/inbox` | `agents_demo.patrol_inbox` |
| POST | `/testing/agents/patrol/records/{record_id}/review` | `agents_demo.patrol_review` |
| GET | `/testing/agents/patrol/rules` | `agents_demo.patrol_rules` |
| PUT | `/testing/agents/patrol/rules` | `agents_demo.patrol_edit_rule` |
| POST | `/testing/agents/patrol/rules/{rule_id}/revoke` | `agents_demo.patrol_revoke_rule` |
| POST | `/testing/agents/recruitment` | `agents.start_recruitment` |
| GET | `/testing/agents/recruitment/ready` | `agents.ready` |
| GET | `/testing/agents/runs` | `agents.runs` |
| GET | `/testing/agents/runs/{run_id}` | `agents.run` |
| POST | `/testing/agents/runs/{run_id}/approve` | `agents.approve` |
| POST | `/testing/agents/runs/{run_id}/candidate` | `agents.candidate` |
| POST | `/testing/agents/runs/{run_id}/confirm` | `agents.confirm` |
| POST | `/testing/agents/runs/{run_id}/expire` | `agents.expire` |
| POST | `/testing/agents/runs/{run_id}/reply` | `agents.reply` |
| POST | `/testing/agents/runs/{run_id}/revise` | `agents.revise` |
| PUT | `/testing/agents/settings` | `agents.settings` |
| GET | `/testing/agents/system` | `agents_demo.system` |
| GET | `/testing/agents/trace/{request_id}` | `agents_demo.trace` |
| GET | `/testing/agents/trail` | `agents_demo.trail` |
| POST | `/testing/analyse` | `testing.analyse` |
| GET | `/testing/catalog` | `testing.catalog` |
| GET | `/testing/logbook` | `testing.logbook_list` |
| GET | `/testing/logbook/{entry_id}` | `testing.logbook_entry` |
| POST | `/testing/logbook/{entry_id}/advice` | `testing.advice` |
| POST | `/testing/logbook/{entry_id}/feedback` | `testing.feedback` |
| PUT | `/testing/logbook/{entry_id}/profile` | `testing.edit_profile` |
| POST | `/testing/logbook/{entry_id}/whatif` | `testing.whatif` |
| POST | `/testing/tasks` | `testing.start_analysis` |
| GET | `/testing/tasks/{task_id}` | `testing.task_status` |
| GET | `/testing/usage` | `testing.usage` |

Testing and demo handlers do not grant access to signed-in private files. There is no automatic application, external outreach transport, AI applicant ranking, automatic hiring or model switching endpoint.

`GET /seeker/job-helper` returns `job_helper`, `helper_drafts` and `digest_email` as booleans, all false before an explicit edit. `PUT` requires all three booleans and rejects extra fields. Both routes require an active seeker and use the signed-in owner scope. Draft and digest email consent are stored for the following helper rounds.

### Today and preparation oversight

- `GET /seeker/today`: signed-in seeker only; their latest prepared summary, suggestion reasons, draft counts, steps due and application updates. Before the first summary, it returns current preparation. Recent rejection advice uses the existing fixed advice text and is returned once per rejected application. The response includes the current preference version.
- `POST /seeker/helper-preferences`: requires `skill`, `expected_version` and an explicit boolean `confirmed: true`. It acknowledges a skill gap on the caller's own profile. A preview or cancellation makes no request. Jobs remain visible.
- `POST /seeker/helper-preferences/{edit}/undo`: restores the caller's exact previous preference if no newer profile change intervened. Foreign or replayed edits return 404; changed profiles return 409.
- `GET /admin/helper-oversight`: active admins only; queued task counts by action, failed tasks and prepared drafts and digests in the last day, unknown digest mails older than one hour, plus monthly request and token counts. Usage availability is explicit.

Helper digest mail contains only the summary-ready message and the signed-in app link. Delivery rechecks active status, helper and email switches, and a stored address. Between 15:00 UTC inclusive and 23:00 UTC exclusive it waits. A delivery claim records an unknown outcome before the send; only confirmed success becomes sent. Unknown outcomes are never retried for that digest. Switching off helper or digest email cancels queued mail. Preparation patrols act only after 45 minutes and still recheck the exact active standing-rule version in the database mutation.

Today is assembled from current ready drafts, due steps, still-published useful suggestions and recent application updates. Digest history does not supply this response. Job helper off returns empty content. Announced suggestions remain visible while useful. Draft completion carries the worker's analysis id, analysis version and job version; a changed source is refused as `stale_source`. Model drafts with unsupported wording fall back to deterministic preparation with the automatic marker.

### Recruiter company discovery and review labels

`GET /recruiter/companies` requires a recruiter session. It returns only the caller's memberships as `id`, `name` and `verification_status`, ordered by name and then id. No memberships returns an empty list. Company reads and actions still require membership for the supplied `company_id`.

`GET /seeker/applications` and `GET /seeker/applications/{id}` include `job_title` and `company_name` from the owned application's related records. Missing related records retain the application with `Job unavailable` or `Company unavailable`. Closed jobs retain their names. These labels are business display fields and are excluded from structural telemetry.

`GET /admin/reviews` keeps its `companies`, `jobs` and `incidents` groups and pagination. Company rows include `company_name`; job rows include `job_title` and `company_name`. Missing company relations retain the job row. Incident fields remain structural.
