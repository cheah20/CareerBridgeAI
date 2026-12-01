# Local demo acceptance checklist

All checks below are pending. An integration skip does not satisfy acceptance.

For every route, verify load, the available manual action, the empty state and a refused or failed request using the real local session. For read-only pages, record that no mutation is offered. For dynamic paths, select a fictional job or application from the seeded data.

| Route | Load | Manual action | Empty state | Refusal or error |
| --- | --- | --- | --- | --- |
| `/loading` | pending | pending | pending | pending |
| `/login` | pending | pending | pending | pending |
| `/` | pending | pending | pending | pending |
| `/jobs` | pending | pending | pending | pending |
| `/signup` | pending | pending | pending | pending |
| `/seeker/scan` | pending | pending | pending | pending |
| `/recruiter/jobs/new` | pending | pending | pending | pending |
| `/recruiter/jobs/:id/edit` | pending | pending | pending | pending |
| `/recruiter/applicants/:id` | pending | pending | pending | pending |
| `/recruiter/applicants/:id/manage` | pending | pending | pending | pending |
| `/seeker/analyse` | pending | pending | pending | pending |
| `/seeker/settings` | pending | pending | pending | pending |
| `/seeker/notifications` | pending | pending | pending | pending |
| `/seeker` | pending | pending | pending | pending |
| `/seeker/resume` | pending | pending | pending | pending |
| `/seeker/jobs` | pending | pending | pending | pending |
| `/seeker/applications` | pending | pending | pending | pending |
| `/seeker/interview` | pending | pending | pending | pending |
| `/seeker/roadmap` | pending | pending | pending | pending |
| `/seeker/support` | pending | pending | pending | pending |
| `/seeker/logbook` | pending | pending | pending | pending |
| `/recruiter/notifications` | pending | pending | pending | pending |
| `/recruiter/settings` | pending | pending | pending | pending |
| `/recruiter` | pending | pending | pending | pending |
| `/recruiter/company` | pending | pending | pending | pending |
| `/recruiter/jobs` | pending | pending | pending | pending |
| `/recruiter/applicants` | pending | pending | pending | pending |
| `/recruiter/interviews` | pending | pending | pending | pending |
| `/recruiter/support` | pending | pending | pending | pending |
| `/admin/standing-rules` | pending | pending | pending | pending |
| `/admin/reviews` | pending | pending | pending | pending |
| `/admin/trace` | pending | pending | pending | pending |
| `/admin` | pending | pending | pending | pending |
| `/admin/users` | pending | pending | pending | pending |
| `/admin/companies` | pending | pending | pending | pending |
| `/admin/jobs` | pending | pending | pending | pending |
| `/admin/models` | pending | pending | pending | pending |
| `/admin/monitoring` | pending | pending | pending | pending |
| `/admin/bug-reports` | pending | pending | pending | pending |

Auth lifecycle checks are also pending: password login for all three roles, wrong password, seeker and recruiter signup, attempted admin signup, refresh, reload, logout, restart and reset invalidation. Capture only structural outcomes, never tokens, passwords or auth payloads.

Run all existing SQL checks against the disposable migrated cluster. Confirm exact recruiter approval, expired and changed approvals, revoked and absent standing rules, task claim concurrency and immutable history. Run backend role and company isolation tests without a settings-file read. Confirm that no applicant ordering uses a model score and that no external email, model or OCR request occurs.
