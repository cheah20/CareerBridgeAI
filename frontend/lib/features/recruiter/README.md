# Recruiter pages

What a company recruiter sees after logging in. Built from Fiqz's HTML pages in `contrib/fiqz/`, with synthetic data in debug preview only. Signed-in routes use `../jobs/recruiter_workspace.dart` and `../admin/account_controls.dart`.

| File | What it is |
|---|---|
| `recruiter_overview_page.dart` | The recruiter's home page |
| `company_profile_page.dart` | Company details, verification status and edit form |
| `job_posts_page.dart` | The company's jobs: edit, close, reopen, delete drafts |
| `job_form_page.dart` | Post a job or edit one |
| `applicants_page.dart` | Applicants for a job, oldest application first, with status and applicant-listed skill filters |
| `applicant_detail_page.dart` | One applicant: resume, required skill evidence and status history |
| `applicant_manage_page.dart` | Change an applicant's status or set an interview |
| `recruiter_support_page.dart` | Help and bug report form, with earlier reports |
| `recruiter_sample.dart` | Shared sample data for these pages |
| `recruiter_parts.dart` | Small table and form pieces used by these pages |

The Interviews navigation entry uses the company workspace with an initial interview status filter. It reads saved schedules and opens application review for manual scheduling. Saving a schedule does not send an invitation. Candidate contact uses the separate exact-draft approval flow.
