# Teammate pages

This inventory covers submitted HTML pages in `contrib/fiqz/`, `contrib/ong/` and `contrib/fathiyah/`. Starter templates and sample response files are not submitted pages. Planned cards in teammate READMEs are not completed submissions.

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

The nine Fiqz and Ong pages already had Flutter counterparts. Their integration connects the remaining Interviews navigation placeholder to the existing company workspace. Its initial status filter is `interview`; people can choose another status to open an application and schedule it. Lists retain arrival order and existing pagination. Saved interview time, mode, place and link are read from application details. Saving a schedule does not send an invitation. Candidate contact still needs approval of the exact evidence request draft. Hiring and rejection remain manual actions.

The earlier Fiqz and Ong page integration needed no additional backend or database change. Unsubmitted digital twin, talent simulator, model management and other planned cards are outside this inventory. Recommendations already use `/seeker/jobs/recommended`; this round adds no model output, rankings or invented counts.

Widget coverage is in `recruiter_pages_test.dart` for all seven recruiter submissions, `admin_users_test.dart` and `app_flow_test.dart` for Ong's pages, and `jobs_pages_test.dart` and `admin_workspace_test.dart` for signed-in behavior. Added cases cover the dashboard backend totals, Interviews route, company selection, scoped status reads and refused-access counterexamples. Existing backend tests in `test_jobs_api.py` exercise wrong roles, foreign companies, foreign resource IDs, local-file refusal and manual interview updates.

| Page | Teammate | Flutter file | Route | Back end used | What is still sample data |
|---|---|---|---|---|---|
| 35 Seeker home | Fathiyah | `seeker/seeker_overview_page.dart` | `/seeker` | `GET /seeker/logbook`, `/seeker/applications`, `/seeker/jobs/recommended`, `/seeker/resumes`, `/seeker/missions`; upload opens `/seeker/analyse` using `POST /seeker/tasks` | None in signed-in mode |
| 36 Resume profile | Fathiyah | `seeker/seeker_pages.dart` | `/seeker/resume` | `GET`, `PUT /seeker/profile`, `GET /seeker/profile/diff`, `GET /seeker/resumes`, `DELETE /seeker/resumes/{id}` | None in signed-in mode |

The seeker home combines Fathiyah's welcome, analysis summary, application count, resume upload entry and recommended jobs with the existing saved plan summary. Application counts read every available page and report an error if the endpoint's pagination ceiling is reached. The existing resume profile retains education, experience and skill editing plus comparison of extracted and saved values. Only the seeker can confirm selected changes. Languages are outside the existing saved profile contract.

Company proof uses `POST /recruiter/company/proof?company_id={id}` and `GET /admin/companies/{id}/proof`. Files are limited to 10 MB and detected PDF, PNG, JPEG or WebP content with matching content type. The backend chooses the private storage path and replaces the company pointer through a membership-checked function. Admin views return no-store and require an immutable minimal view event before bytes are returned. Browser storage access is denied, including Admin access.

| Page | Teammate | Flutter file | Route | Back end used | What is still sample data |
|---|---|---|---|---|---|
| 54 Company verification | Ong | `admin/admin_workspace.dart` | `/admin/companies` | Admin company list, review and protected proof viewer | None when signed in |
| 55 Job review | Ong | `admin/admin_workspace.dart` | `/admin/jobs` | Admin job list with deterministic check findings and explicit review | None when signed in |

Ong's company summary cards, tabs, search and queue layout use stored submissions. Rejection categories are included in the existing reason text with a mandatory note. Submitted dates use stored creation times. Contact fields and salary are omitted because the records do not provide them. Job findings show the automatic preparation marker, never a model score. Arrival order is the default; an explicit findings sort has an arrival order reset. Approved today counts stored publication timestamps on the Admin's local calendar date. Complete lists are loaded before totals are shown; a pagination ceiling produces an error instead of partial totals.

- Ong's suspicious job detection research (#61) used EMSCAD via Kaggle (CC0). The job check uses deterministic wording and contact signals from that work.
- Ong's resume layout research (#62) used synthetic PDFs. Resume X-ray uses her table, selectable text and wide gap rules.
