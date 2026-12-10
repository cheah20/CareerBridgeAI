# CareerBridge AI

CareerBridge AI compares a resume with the job someone wants and shows, skill by skill, what the resume already shows and what is missing. Job seekers use it to plan what to learn and to apply for jobs. Recruiters post jobs and go through applications. Admins review companies and jobs.

This is a Workshop II project at UTeM, made for desktop browsers. It is not online yet, so for now you run it on your own computer.

- [What works today](#what-works-today)
- [What each person can do](#what-each-person-can-do)
- [Where AI is used](#where-ai-is-used)
- [How the parts fit together](#how-the-parts-fit-together)
- [Set up your computer](#set-up-your-computer)
- [Start and stop](#start-and-stop)
- [Try it with made-up data](#try-it-with-made-up-data)
- [Settings](#settings)
- [Finding your way around](#finding-your-way-around)
- [API](#api)
- [Database](#database)
- [Tests](#tests)
- [When something goes wrong](#when-something-goes-wrong)
- [Working on the project](#working-on-the-project)

## What works today

"Built" means the code is there and its automated tests pass. Login and role checks passed against the real Supabase in October. The rest has not been checked there yet.

| Part | State |
|---|---|
| Accounts and roles | Built; the manual browser check is not finished |
| Resume upload, text and photo reading, profile | Built |
| Fit score, skill gap, advice, roadmap, interview practice | Built |
| Job posts, applications, interviews | Built |
| Company and job review, users, models, alerts | Built |
| Job helper, career coach, recruiter evidence reports | Built |
| Emails | Built; we have never sent a real one |
| [Phone upload page and its QR code command](docs/scan-and-snap.md) | Built; not tried on a real phone |
| Account deletion | Can be cancelled for 30 days, then the account is disabled; stored data is not erased |
| Backup | Guide and count check only; no live restore yet |
| Supporting documents with an application | Not built |
| Admin taking down a published job | Not built; recruiters can close their own |
| Forgot password | Not built |
| Bug report emails to the Admin | Not built |
| Deleting logs after 90 days | Not built |
| Deployment | Not done; the Dockerfile is written but nothing is online yet |
| Phone layouts and Android app | Later, after the desktop website |

[docs/progress.md](docs/progress.md) has the state of every task.

## What each person can do

**Job seeker**

- Upload a PDF, DOCX, JPG, PNG or WebP resume of up to 10 MB.
- Pick one of 158 job titles in 17 fields and see the score, the gap and the next steps.
- Check what the system read, correct it, and choose what goes into the profile.
- Open Resume X-ray to see the resume the way the system reads it.
- After a full analysis, preview the score at another level or with extra skills.
- Plan a roadmap, practise interview questions, and compare skills with a target job.
- Apply for a job and follow the status. Withdraw while the application is still open.
- Turn on the job helper for suggestions and a daily summary. Private application drafts and a "summary is ready" email have their own switches. All of these are off until the job seeker turns them on.

**Recruiter**

- Fill in the company details and upload registration proof.
- Write a job post, run the rule check on it, and submit it for review.
- Read applications in the order they came in, with evidence for each required skill.
- Change a status, arrange an interview, or ask for evidence. The recruiter reads and approves the exact text of a request, a status email or an interview email first. The receipt after applying goes out by itself, and job seekers can turn it off.
- Turn on automatic evidence reports. These follow fixed rules.

**Admin**

- Verify companies, and review every job before it is published.
- Change roles, and enable or disable accounts.
- Deploy a model version, or roll back when there is an earlier one.
- Work through alerts and bug reports, and see who asked for their account to be deleted.
- Read agent traces, rejection trends and the audit log.

Sign-up only offers Job Seeker and Recruiter. The project owner gives out Admin accounts.

## Where AI is used

- **Reading the resume and writing advice:** DeepSeek, called from the backend. We remove names, contact details and other personal details we can detect before the text leaves. Detection is not perfect.
- **Photos and scanned pages:** RapidOCR, on the backend.
- **Career direction:** a text classifier we trained on public resume datasets. The notes and results are in [research/README.md](research/README.md).
- **Fit score:** rules we wrote ourselves. It is not the chance of getting hired.
- **Career coach and recruitment workflow:** agents that can only call a fixed set of tools. There is no hire or reject tool.

The job catalogue comes from O*NET, ESCO and public job ads (LinkedIn 2023 to 2024, and data and AI postings from 2024). The ads are not only from Malaysia. For 44 of the 158 job titles there were too few ads, so DeepSeek drafted the skills. Nobody has reviewed them yet, and their files say "AI-drafted, pending human review".

On screen, "AI-assisted preparation" means a model answered. "Prepared automatically" means rules or a template did the work.

## How the parts fit together

```mermaid
flowchart LR
    Web[Flutter website] -->|login| Auth[Supabase Auth]
    Web -->|access token| API[FastAPI backend]
    API --> DB[(PostgreSQL)]
    API --> Files[(Private files)]
    API -->|redacted text| LLM[DeepSeek]
```

The website logs in with Supabase and sends its token to the backend. The backend checks the token, looks up the role and makes sure the account is still active. Secret keys stay on the backend, so they must never go into the frontend settings.

## Set up your computer

You need:

- Python 3.14, from Miniconda or Anaconda
- [Flutter](https://docs.flutter.dev/get-started/install) 3.47.7
- Git or GitHub Desktop, or just the ZIP from GitHub

The steps are for Windows.

### Backend

Open Anaconda Prompt. Change the path below to your copy. A ZIP from GitHub is called `CareerBridgeAI-main`.

```bat
cd /d "D:\path\to\CareerBridgeAI\ai_backend"
conda create -n careerbridge-ai python=3.14
conda activate careerbridge-ai
python -m pip install -r requirements.txt
copy .env.example .env
```

Open `.env` and fill in `SUPABASE_URL` and `SUPABASE_PUBLISHABLE_KEY`. Ask the project owner for them. Then delete the other lines you left empty. An empty `CORS_ORIGINS=`, for example, stops the backend from starting.

To analyse a resume without an account, set `TESTING_MODE=true` and press **Testing mode** on the home page. The results are saved on your computer. Never switch it on for a server other people can reach.

The job list and the signed-in pages also need `SUPABASE_SECRET_KEY`. This key gets past the database rules, so the owner keeps it. If you need those pages, use the made-up data below or your own Supabase project. Your own project starts empty: apply every file in `supabase/migrations/` in filename order first. Never do that to the team project.

### Frontend

In PowerShell, from the project folder:

```powershell
cd frontend
flutter pub get
Copy-Item config/dev.example.json config/dev.json
```

Put the same Supabase URL and publishable key in `dev.json`.

## Start and stop

Use one terminal for each part, and activate `careerbridge-ai` in the backend one.

| Part | Folder | Start | Stop |
|---|---|---|---|
| Backend | `ai_backend/` | `fastapi dev app/main.py` | `Ctrl + C` |
| Frontend | `frontend/` | `flutter run -d web-server --web-port 8080 --dart-define-from-file=config/dev.json` | `q` |

Open `http://localhost:8080`. Use `localhost` and not `127.0.0.1`, because the backend only accepts that address by default. The backend answers at `http://localhost:8000/health`.

Settings are read at startup. After changing one, stop that part and start it again.

## Try it with made-up data

The local demo brings its own database, a job seeker, a recruiter and an Admin, plus a month of fictional activity. It does not touch Supabase, send email or call DeepSeek.

The demo database cannot run in Windows directly. It needs WSL (Ubuntu), with Python 3.14, Flutter and PostgreSQL installed inside it. In a WSL terminal, from the project folder:

```sh
python -m pip install -r ai_backend/requirements-demo.txt
PYTHONPATH=ai_backend python -B -m app.demo.run start --root .
```

[docs/local-demo.md](docs/local-demo.md) continues from here: starting the website, logging in, stopping and resetting. Where it says `pgtest`, use the name of your own environment. Its automated tests pass, but the page-by-page checklist in [docs/local-demo-acceptance.md](docs/local-demo-acceptance.md) is still empty.

## Settings

`ai_backend/.env` and `frontend/config/dev.json` stay on your computer. Git ignores both. All backend names are in [ai_backend/.env.example](ai_backend/.env.example). These are the ones you are likely to touch:

| Name | What it does |
|---|---|
| `SUPABASE_URL`, `SUPABASE_PUBLISHABLE_KEY` | Required |
| `SUPABASE_SECRET_KEY` | Needed by the job list and the signed-in pages |
| `TESTING_MODE` | Analysis without login, on your own computer only |
| `CORS_ORIGINS` | Website addresses allowed to call the backend, as a JSON list |
| `DEEPSEEK_API_KEY` | Turns on resume reading and advice |
| `LLM_MONTHLY_BUDGET_USD` | Monthly AI limit. It starts at 0, and 0 blocks every new request, so set it together with the key. |
| `MAIL_PROVIDER` | Leave it out and no email is sent |
| `JOOBLE_API_KEY` | Turns on the daily outside job listings from Jooble |

Anyone can read the frontend settings in the browser. Keep secrets out of them.

## Finding your way around

```text
CareerBridgeAI/
├── ai_backend/
│   ├── app/             backend code: routes, agents, scoring, OCR, models
│   ├── data/catalog/    job titles and skills
│   ├── tests/           backend tests
│   ├── demo_tests/      tests for the local demo
│   └── tests_e2e/       checks against a running system
├── frontend/
│   ├── lib/features/    pages, grouped by role and area
│   ├── lib/core/        shared widgets
│   ├── lib/app/         theme and routes
│   └── test/
├── supabase/
│   ├── migrations/      database changes, in order
│   └── checks/          SQL checks
├── contrib/             pages and research handed in by team members
├── research/            model training and results
├── Methodology/         diagrams for the report
└── docs/
```

The [backend](ai_backend/README.md), [frontend](frontend/README.md) and [database](supabase/README.md) folders have their own guides.

## API

With the backend running, `http://localhost:8000/docs` lists the routes.

| Starts with | Who may call it |
|---|---|
| `/health`, `/jobs` | Anyone; only published jobs are shown |
| `/me`, `/bug-reports`, `/account` | Any active account |
| `/seeker` | Job seekers, for their own data |
| `/recruiter` | Recruiters, for their own companies |
| `/admin` | Admins |
| `/internal/tick` | The scheduled GitHub job |

[docs/api.md](docs/api.md) explains the rules behind them.

## Database

PostgreSQL on Supabase. A change is always a new file in `supabase/migrations/`; files that have been applied are never edited. Merging a pull request does not change the live database. The owner applies migrations by hand, after a backup.

Row level security limits what a logged-in account can read. The backend's secret key gets past those rules, so its queries and database functions check the owner or the company themselves. See [docs/database.md](docs/database.md).

## Tests

| What | Folder | Command |
|---|---|---|
| Backend | `ai_backend/` | `python -m pytest tests` |
| Frontend | `frontend/` | `flutter test` |
| Frontend code check | `frontend/` | `flutter analyze` |

The QR code test needs the `libqrencode` library and fails without it. Other tests are not affected. GitHub runs these on every pull request. Our last results are in [docs/testing/test-report.md](docs/testing/test-report.md), and the SQL checks are described in [supabase/checks/README.md](supabase/checks/README.md).

## When something goes wrong

**The backend stops as soon as it starts.** Read the setting named in the error. It is usually a missing Supabase value or an empty line left in `.env`. Check that the file is in `ai_backend/`.

**"Login is not configured."** The frontend was started without `dev.json`. Start it again with the whole command, including `--dart-define-from-file`.

**The page opens but shows no data.** Open `http://localhost:8000/health`. No answer means the backend is not running. If it answers, check that the website is on `localhost:8080`, and that the secret key is set for the job list and the signed-in pages.

**A score but no advice.** DeepSeek needs both a key and a monthly limit above 0. Without it you get a basic score from the rules, and the resume details are not filled in for you.

**No career directions.** The trained models are not in Git. Ask the owner for them and put them in `ai_backend/models/`.

## Working on the project

Open a pull request for changes to the application. The owner reviews it and merges it once the checks pass. Commit titles look like `fix(jobs): keep the saved filter`.

Team members hand in pages and research in their own `contrib/` folder, and the owner moves them into the application. No Git commands are needed; [docs/CONTRIBUTING.md](docs/CONTRIBUTING.md) shows how to do it in the browser. [docs/teammate-pages.md](docs/teammate-pages.md) lists whose pages went where.

Please never commit `.env`, `dev.json`, passwords, keys, real resumes or personal details, datasets or model files. Accounts and resumes in the demo and the automated tests are made up.
