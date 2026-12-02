# Website (Flutter)

Everything the user sees in the browser.

| Folder | What is inside |
|---|---|
| `lib/features/` | The pages, one folder per user type (seeker, recruiter, admin…) |
| `lib/app/` | Colours and fonts (`theme/`), the list of pages (`router.dart`), settings |
| `lib/core/` | Small building blocks used on many pages: cards, lists, page headers |
| `lib/mobile_ui/` | Phone layout, paused until the desktop website is finished |
| `test/` | Automatic checks for the pages |
| `assets/fonts/` | The Inter font |
| `config/` | Settings file template (copy `dev.example.json` to `dev.json`) |
| `web/` | The browser shell (icon, page title) |

Run: see the main [README](../README.md).

## Inside each folder

### Look and page list (`lib/app/`)

| File | What it is |
|---|---|
| `theme/glass_tokens.dart` | **All colours** in one place (light page `paper` is the default) |
| `theme/app_theme.dart` | Fonts, buttons and boxes built from those colours |
| `router.dart` | The list of pages and their web addresses, and who may open them |
| `app.dart` | Starts the website |
| `config.dart` | Reads the settings file (`config/dev.json`) |

To change a colour everywhere, change it in `glass_tokens.dart`.

### Shared building blocks (`lib/core/`)

Pieces used on many pages, so every page looks the same.

| File | What it is |
|---|---|
| `widgets/glass.dart` | Cards, the page frame and small labels |
| `widgets/page_parts.dart` | Page titles, number strips, card headers |
| `widgets/list_parts.dart` | Rows in lists, progress bars |
| `layout/breakpoints.dart` | When the layout switches between wide and narrow screens |

### Pages before login (`lib/features/public/`)

What visitors see before they log in.

| File | What it is |
|---|---|
| `landing_page.dart` | The first page (home page) |
| `public_jobs_page.dart` | Public job list |
| `public_frame.dart` | The frame around these pages |

### Login and sign-up (`lib/features/auth/`)

Everything about accounts.

| File | What it is |
|---|---|
| `login_page.dart` | The login page |
| `signup_page.dart` | The sign-up page |
| `session.dart` | Remembers who is logged in and their role |
| `auth_backend.dart` | Talks to Supabase to log in and out |
| `auth_widgets.dart` | Shared boxes and buttons for these pages |
| `loading_page.dart` | Shown while checking the login |

### Menu and page frame (`lib/features/shell/`)

The frame around every page after login.

| File | What it is |
|---|---|
| `app_shell.dart` | The frame: side menu, top bar, page area |
| `nav_items.dart` | The menu items for each user type |
| `server_status.dart` | The small badge that shows if the backend is running |

### Job seeker pages (`lib/features/seeker/`)

Signed-in pages use the seeker API with the current access token. Preview sessions show a sign-in message and do not use local resume files.

| File | Purpose |
|---|---|
| `seeker_api.dart` | Authenticated requests and saved-data providers |
| `seeker_overview_page.dart` | Resume, plan, step and practice counts |
| `seeker_pages.dart` | Resume profile |
| `mission_page.dart` | Learning roadmap and interview preparation |

Resume analysis and coaching reuse the widgets in `lib/features/testing/` with the signed-in API prefix. Profile comparisons read the latest completed analysis by default. Only checked fields are saved when the person confirms them.

Step completion sends `steps_version` as the request body's `version`. It advances progress without changing the source version used by pending practice preparation.

### Recruiter pages (`lib/features/recruiter/`)

What a company recruiter sees after logging in. Built from Fiqz's HTML pages in `contrib/fiqz/`, with synthetic data in debug preview only. Signed-in routes use `lib/features/jobs/recruiter_workspace.dart` and `lib/features/admin/account_controls.dart`.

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

### Admin pages (`lib/features/admin/`)

What the system admin sees after logging in.

| File | What it is |
|---|---|
| `admin_overview_page.dart` | The admin's home page |
| `admin_users_page.dart` | Users and roles: search, filter, change role, disable or enable |

### Resume analysis (testing mode) (`lib/features/testing/`)

Upload a resume and see the fit score, skills and tips. Works without login, only on the developer's computer.

| File | What it is |
|---|---|
| `resume_analysis_page.dart` | The upload form |
| `assessment_view.dart` | The result page: score, tabs, skills, jobs, details |
| `analysis_result_view.dart` | Picks the right result layout (also shows older results) |
| `logbook_page.dart` | List of past test results |
| `testing_api.dart` | Talks to the backend |

Results are kept in `ai_backend/data/logbook/` on the developer's computer, not in the database.
