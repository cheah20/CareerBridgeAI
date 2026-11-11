# Teammate pages

This inventory covers the nine submitted HTML pages in `contrib/fiqz/` and `contrib/ong/`. Starter templates and sample response files are not submitted pages. `contrib/fathiyah/` contains only its task README, with no HTML submission. Planned cards in teammate READMEs are not completed submissions.

Paths below are relative to `frontend/lib/features/`. Signed-in pages use the current access token. Recruiter reads also name the selected company; the backend checks membership. Failed requests do not fall back to preview records.

| Page | Teammate | Flutter file | Route | Back end used | What is still sample data |
|---|---|---|---|---|---|
| 31 Admin dashboard | Ong | `admin/admin_workspace.dart` (`admin_overview_page.dart` in preview) | `/admin` | `GET /admin/dashboard` | Debug preview totals only; signed-in totals come from the backend |
| 32 Users and roles | Ong | `admin/admin_workspace.dart` (`admin_users_page.dart` in preview) | `/admin/users` | `GET /admin/users`, `POST /admin/users/{id}/change` | Debug preview users only |
| 33 Company profile | Fiqz | `jobs/recruiter_workspace.dart` (`recruiter/company_profile_page.dart` in preview) | `/recruiter/company` | `GET`, `PUT /recruiter/company` | Debug preview company only |
| 34 My job posts | Fiqz | `jobs/recruiter_workspace.dart` (`recruiter/job_posts_page.dart` in preview) | `/recruiter/jobs` | `/recruiter/jobs`, job submit, close, reopen and delete routes | Debug preview jobs only |
| 35 Create or edit job | Fiqz | `jobs/recruiter_workspace.dart` (`recruiter/job_form_page.dart` in preview) | `/recruiter/jobs/new`, `/recruiter/jobs/{id}/edit` | `POST /recruiter/jobs`, `GET`, `PUT /recruiter/jobs/{id}`, draft check and submit routes | Debug preview drafts only |
| 36 Applicants | Fiqz | `jobs/recruiter_workspace.dart` (`recruiter/applicants_page.dart` in preview) | `/recruiter/applicants?job={id}` | `GET /recruiter/jobs/{id}/applicants`, application evidence route | Debug preview applicants only; signed-in arrival order and status filters, no score ranking |
| 37 Applicant detail | Fiqz | `jobs/recruiter_workspace.dart` (`recruiter/applicant_detail_page.dart` in preview) | `/recruiter/applicants/{id}` | Application detail, resume download, report and evidence request routes | Debug preview evidence only; signed-in preparation uses returned markers |
| 38 Status and interview | Fiqz | `jobs/recruiter_workspace.dart` (`recruiter/applicant_manage_page.dart` in preview) | `/recruiter/applicants/{id}/manage`, `/recruiter/interviews` | Application status and interview updates; company jobs, status-filtered applicants and application details for saved schedules | Debug preview management records only; Interviews preview asks for sign-in |
| 39 Contact admin | Fiqz | `admin/account_controls.dart` (`recruiter/recruiter_support_page.dart` is the earlier preview page) | `/recruiter/support` | `GET`, `POST /bug-reports` | No sample records on the routed page; preview does not persist reports |

All nine pages already had Flutter counterparts before this round. This round connects the remaining Interviews navigation placeholder to the existing company workspace. Its initial status filter is `interview`; people can choose another status to open an application and schedule it. Lists retain arrival order and existing pagination. Saved interview time, mode, place and link are read from application details. Saving a schedule does not send an invitation. Candidate contact still needs approval of the exact evidence request draft. Hiring and rejection remain manual actions.

No additional backend or database change is needed for the submitted pages. Unsubmitted digital twin, talent simulator, model management and other planned cards are outside this inventory. Recommendations already use `/seeker/jobs/recommended`; this round adds no model output, rankings or invented counts.

Widget coverage is in `recruiter_pages_test.dart` for all seven recruiter submissions, `admin_users_test.dart` and `app_flow_test.dart` for Ong's pages, and `jobs_pages_test.dart` and `admin_workspace_test.dart` for signed-in behavior. Added cases cover the dashboard backend totals, Interviews route, company selection, scoped status reads and refused-access counterexamples. Existing backend tests in `test_jobs_api.py` exercise wrong roles, foreign companies, foreign resource IDs, local-file refusal and manual interview updates.
