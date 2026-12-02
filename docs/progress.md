# CareerBridge AI: Project Plan & Progress Tracker

- **Timeline:** 10 weeks, 2026-10-15 → 2026-12-23
- **Developer:** cheah20 · **Reviewers:** team members (via Pull Requests)
- **Scope reference:** [requirements.md](requirements.md)
- **Review rhythm:** at the end of each week, one Pull Request with that week's work is opened for team review.

**Status:** `Todo` · `In Progress` · `Review` · `Done` · `Blocked`
**Priority:** `P1` must have for the core demo · `P2` required feature · `P3` if time permits

---

## Week overview

| Week | Dates | Phase | Goal / exit criteria | Status |
|---|---|---|---|---|
| 1 | Oct 15 – Oct 21 | 0 + 1 | Setup done; DB schema v1; sign-up / login works for all roles | Done |
| 2 | Oct 22 – Oct 28 | 1 | RLS + role permissions verified with test accounts; app shell per role | In Progress |
| 3 | Oct 29 – Nov 4 | 2 | Upload PDF/DOCX resume, extract text, show parsed result | Review |
| 4 | Nov 5 – Nov 11 | 2 | OCR for JPG/PNG; profile sync; dataset selected | Review |
| 5 | Nov 12 – Nov 18 | 3 | 4 ML models compared; rule-based match score shown | Review |
| 6 | Nov 19 – Nov 25 | 3 + 4 | LLM explanations/advice; job posting + Admin job review | Review |
| 7 | Nov 26 – Dec 2 | 4 + 5 | Apply / withdraw / status flow; Recruiter applicant management | In Progress |
| 8 | Dec 3 – Dec 9 | 5 | Admin dashboard, company verification, model versions | In Progress |
| 9 | Dec 10 – Dec 16 | 6 | Email, bug reports, monitoring, usage alerts; cloud deployment | In Progress |
| 10 | Dec 17 – Dec 23 | 7 | Full testing, documentation, demo preparation (buffer week) | In Progress |

---

## Progress reviews

| Review | When | What the supervisor expects to see |
|---|---|---|
| Progress 1 | Week of Oct 26 | Early stage: plan, database, login, and the core AI flow working |
| Progress 2 | Mid-project | Jobs and applications working; Recruiter and Admin pages started |
| Progress 3 | 1–2 weeks before the final presentation | Near pre-demo: all P1 features working on the hosted demo |

### Status on 2026-12-01

"Review" means the code and its tests are finished and the task waits for a check on the live system. No task has been checked there since login (1.6).

| Area | State |
|---|---|
| Resume and AI (phases 2 and 3) | Built; live check left |
| Jobs, applications, recruiter and Admin pages (phases 4 and 5) | Built, except supporting documents (4.3) and taking down a published job (5.5) |
| Emails, bug reports, logs, backup, account deletion (phase 6) | Partly built; what is left is in each row below |
| Deployment, test report on the live system, hosted demo (phases 6 and 7) | Not done |
| Android APK (7.4) | Not started |

Next: restore and back up the live database, apply the migrations, deploy, then check every role there.

### Progress 1 snapshot (2026-10-25)

Percent done for each GitHub task card (#1–#36), judged from the code and documents.

| # | Task | Done | # | Task | Done |
|---|---|---|---|---|---|
| 1 | 1.6 End-to-end check | 80% | 19 | 5.5 User & role management | 5% |
| 2 | 2.1 Storage + upload | 40% | 20 | 5.6 Model management | 60% |
| 3 | 2.2 PDF / DOCX reading | 90% | 21 | 6.1 Emails | 15% |
| 4 | 2.3 Resume details + edit page | 80% | 22 | 6.2 Bug reports | 0% |
| 5 | 2.4 OCR | 80% | 23 | 6.3 Logs and audit | 10% |
| 6 | 2.5 Profile sync | 0% | 24 | 6.4 Backup | 0% |
| 7 | 2.6 Task status | 80% | 25 | 6.5 Account deletion | 0% |
| 8 | 3.3 Match score | 85% | 26 | 6.6 Cloud deployment | 0% |
| 9 | 3.5 AI advice | 75% | 27 | 7.1 Test plan | 30% |
| 10 | 3.6 AI limits | 90% | 28 | 7.2 Documentation | 55% |
| 11 | 4.1 Job posting + review | 5% | 29 | 7.3 Demo accounts | 10% |
| 12 | 4.2 Job search | 5% | 30 | 7.4 Android APK | 0% |
| 13 | 4.3 Apply / withdraw | 5% | 31 | Ong: Admin dashboard page | 0% |
| 14 | 4.4 Status tracking | 5% | 32 | Ong: Users and roles page | 0% |
| 15 | 5.1 Company verification | 5% | 33 | Fiqz: Company profile page | 0% |
| 16 | 5.2 Applicant management | 5% | 34 | Fiqz: My job posts page | 0% |
| 17 | 5.3 Interviews | 0% | 35 | Fathiyah: Job Seeker home page | 0% |
| 18 | 5.4 Admin dashboard | 10% | 36 | Fathiyah: Resume profile page | 0% |

5% = only the database tables and permissions exist. Teammate pages (#31–#36) are due Oct 31.

| Measure | Done |
|---|---|
| Owner tasks #1–#30 (average) | about 31% |
| All cards #1–#36 (average) | about 26% |
| Whole plan (42 tasks, including the 12 finished before the cards were made) | about 51% |
| Time used at Progress 1 (week 3 of 10) | about 25% |

The AI core (datasets, model comparison, fit score, AI advice) was built early, so the project is slightly
ahead overall. Behind plan: 1.6 (manual check) and 2.1 (saving files to the bucket).

The figures for Progress Report I are done and kept in [Methodology/diagrams/](../Methodology/diagrams/): methodology,
analysis of the current job search, platform comparison, system and process flowcharts, structure chart, AI technique,
block diagram, ERD, low-fidelity wireframes, Gantt chart and work allocation.

---

## Task list

### Phase 0: Preparation

| ID | Task | Priority | Due | Depends on | Status |
|---|---|---|---|---|---|
| 0.1 | Save requirements to `docs/requirements.md` | P1 | Oct 15 | - | Done |
| 0.2 | Git identity, first commit, private GitHub repo | P1 | Oct 15 | - | Done |
| 0.3 | Supabase free project (Singapore) + local `.env` | P1 | Oct 15 | - | Done |
| 0.4 | Project plan & progress tracker (this file) | P1 | Oct 15 | - | Done |

### Phase 1: Foundation (auth, roles, database, RLS)

| ID | Task | Priority | Due | Depends on | Status |
|---|---|---|---|---|---|
| 1.1 | Database schema v1 (profiles, roles, companies, jobs, applications, resumes) | P1 | Oct 19 | 0.3 | Done |
| 1.2 | RLS policies + permission tests per role (43/43 pass, `supabase/checks/`) | P1 | Oct 24 | 1.1 | Done |
| 1.3 | FastAPI skeleton: `/health`, Supabase JWT check, role check (15 tests pass) | P1 | Oct 21 | 0.3 | Done |
| 1.4 | Flutter skeleton: routing + role guards, glass theme, role shells, public pages (9 tests pass) | P1 | Oct 21 | - | Done |
| 1.5 | Sign-up / login (Job Seeker, Recruiter); Admin created by system (20 frontend tests pass) | P1 | Oct 23 | 1.1, 1.4 | Done |
| 1.6 | End-to-end check: login → correct role home; Flutter ↔ FastAPI (automated 30/30 pass; manual browser checklist left) | P1 | Oct 28 | 1.2–1.5 | In Progress |

### Phase 2: Resume upload & parsing

| ID | Task | Priority | Due | Depends on | Status |
|---|---|---|---|---|---|
| 2.1 | Private storage bucket + upload via FastAPI (type/size validation, 10 MB) (live upload not checked yet) | P1 | Nov 1 | 1.6 | Review |
| 2.2 | PDF / DOCX text extraction → normalized Markdown (extraction module + CLI done, 12 tests) | P1 | Nov 3 | 2.1 | Review |
| 2.3 | Structured field extraction + Resume Profile page (view / correct) (saved to the profile; live check left) | P1 | Nov 6 | 2.2 | Review |
| 2.4 | OCR for JPG / PNG (RapidOCR, also scanned PDF pages) | P2 | Nov 8 | 2.2 | Review |
| 2.5 | Profile sync: show differences, user confirms updates | P2 | Nov 10 | 2.3 | Review |
| 2.6 | Background task status (Pending / Processing / Completed / Failed) (works for signed-in accounts; live check left) | P2 | Nov 11 | 2.2 | Review |

### Phase 3: AI core

| ID | Task | Priority | Due | Depends on | Status |
|---|---|---|---|---|---|
| 3.1 | Select public dataset (check licence): ResumeAtlas (MIT) + Kaggle Resume (CC0), O*NET, ESCO, job-posting sets | P1 | Nov 11 | - | Done |
| 3.2 | Train & compare LR / KNN / RF / SVM (Accuracy, Precision, Recall, F1); fine-tuned Transformer, see [research/](../research/README.md) | P1 | Nov 16 | 3.1 | Done |
| 3.3 | Rule-based match score + match levels (e.g. "84%, Strong Match"); thresholds provisional | P1 | Nov 18 | 2.3 | Review |
| 3.4 | Choose LLM provider; backend-only key; usage logging | P1 | Nov 20 | - | Done |
| 3.5 | LLM explanations, skill gaps, resume advice, interview questions, roadmap | P1 | Nov 25 | 3.3, 3.4 | Review |
| 3.6 | Per-user rate limit + usage alerts (80% / 100%) + no-key mock mode (counts each signed-in user; live check left) | P2 | Nov 25 | 3.4 | Review |

### Phase 4: Jobs & applications

| ID | Task | Priority | Due | Depends on | Status |
|---|---|---|---|---|---|
| 4.1 | Job posting form + Admin review for new jobs | P1 | Nov 25 | 1.6 | Review |
| 4.2 | Job search, filters, recommendations sorted by match | P1 | Nov 28 | 3.3, 4.1 | Review |
| 4.3 | Apply with resume / supporting documents; withdraw (resume and withdraw done; supporting documents left) | P1 | Nov 30 | 4.1, 2.1 | In Progress |
| 4.4 | Application status tracking (8 statuses + history) | P1 | Dec 2 | 4.3 | Review |

### Phase 5: Recruiter & Admin features

| ID | Task | Priority | Due | Depends on | Status |
|---|---|---|---|---|---|
| 5.1 | Company profile + Admin company verification | P1 | Dec 1 | 1.6 | Review |
| 5.2 | Applicant management, filters, authorized document viewer | P1 | Dec 4 | 4.3 | Review |
| 5.3 | Interview arrangement | P2 | Dec 5 | 4.4 | Review |
| 5.4 | Admin dashboard (stats, pending reviews, model, errors, API usage) (real data; live check left) | P1 | Dec 8 | 4.4 | Review |
| 5.5 | User & role management; job/content governance (saving changes done; taking down a published job left) | P2 | Dec 8 | 1.2 | In Progress |
| 5.6 | Model & dataset management: versions, evaluation, deploy, rollback (Admin page done; live check left) | P1 | Dec 9 | 3.2 | Review |

### Phase 6: Notifications, monitoring, operations

| ID | Task | Priority | Due | Depends on | Status |
|---|---|---|---|---|---|
| 6.1 | Choose email provider; application / status / interview emails (status and interview emails need approval; the application receipt and the opt-in summary notice are automatic; no live mail sent yet, forgot-password left) | P2 | Dec 12 | 4.4 | In Progress |
| 6.2 | Bug reports (statuses, severity) + Admin email (reports and triage done; Admin email left) | P2 | Dec 13 | 6.1 | In Progress |
| 6.3 | Error logging, alerts, audit logs (90-day retention) (alerts and audit done; 90-day retention left) | P2 | Dec 14 | - | In Progress |
| 6.4 | Backup & recovery approach (check Supabase plan limits) (count check and guide done; live backup and restore left) | P2 | Dec 14 | - | In Progress |
| 6.5 | Account deletion with 30-day grace period (30-day wait disables the account; stored data is not erased) | P3 | Dec 15 | 1.2 | In Progress |
| 6.6 | Cloud deployment (frontend + FastAPI) + health checks (guide written; Dockerfile and deployment left) | P1 | Dec 16 | all P1 | In Progress |

### Phase 7: Testing, documentation, demo

| ID | Task | Priority | Due | Depends on | Status |
|---|---|---|---|---|---|
| 7.1 | Test plan + test report (roles, upload, AI, workflows, failures) (draft plan: [testing/test-plan.md](testing/test-plan.md)) | P1 | Dec 20 | 6.6 | In Progress |
| 7.2 | Documentation: README, setup, API, DB structure, AI model report (README, setup, [api.md](api.md), [database.md](database.md), AI report done; final pass left) | P1 | Dec 21 | - | In Progress |
| 7.3 | Demo test accounts, sample data, backup plan (local demo accounts and data done; hosted demo left) | P1 | Dec 22 | 6.6 | In Progress |
| 7.4 | Android APK build | P3 | Dec 23 | 6.6 | Todo |

---

## Decisions log

| Date | Decision |
|---|---|
| 2026-10-15 | Architecture B (hybrid): Flutter uses Supabase directly for auth and simple RLS-protected reads; FastAPI handles AI, business rules, permission-sensitive writes, uploads, and all secret keys. |
| 2026-10-15 | Python 3.14 (conda env `careerbridge-ai`); Flutter 3.47 stable; Web first, APK only if time permits. |
| 2026-10-15 | Supabase free plan, region Southeast Asia (Singapore); automatic RLS on, new tables not auto-exposed. |
| 2026-10-15 | Schema v1 applied via Supabase CLI migrations (not the GitHub integration). Admin accounts are created by the developer only. One recruiter may manage several companies. Guests may browse published jobs; every other feature requires an account. |
| 2026-10-15 | Storage plan: keep original files (required for recruiter viewer), store parsed Markdown in the database, OCR images at full quality then compress for storage, max 5 resumes per user. |
| 2026-10-16 | UI style: visionOS-like "Vision Smoke" glass (dark smoke glass, white text) over a blurred office scene; "Vision Ice" light glass as optional mode. Inter font, Material 3 customised, Riverpod, go_router. All design values live in `frontend/lib/app/theme/glass_tokens.dart`. |
| 2026-10-16 | Web first: the desktop web app is built and demoed first. Phone layouts (requirements §21) and the APK are scheduled after the web demo; parked mobile UI lives in `frontend/lib/mobile_ui/`. |
| 2026-10-17 | Email: a dedicated team Gmail account is the Supabase custom SMTP sender and the Admin's official inbox. Email confirmation is on. Forgot-password is built in Phase 6. |
| 2026-10-17 | Login flow: Supabase Auth in the Flutter app; the role always comes from the backend (`GET /me`). Sign-up offers Job Seeker or Recruiter only; Admin accounts are granted by the developer. Test accounts use Gmail "+" addresses; their passwords stay on the developer's computer. |
| 2026-10-17 | AI core built first, in the terminal, ahead of the UI phases; it is wired into the app in phases 2–3. Datasets, the role catalogue and trained models stay on the developer's machine (not Supabase, not Git); LinkedIn / JobStreet are not scraped. |
| 2026-10-17 | Resume text: PyMuPDF (PDF), python-docx, RapidOCR for images and scanned pages. PyMuPDF is AGPL; it can be swapped for pypdfium2 if the licence matters for deployment. |
| 2026-10-17 | Role catalogue: 17 fields, 158 roles with Malaysia / Singapore job titles and skills per experience level (entry → lead), built from O*NET 31.0 (CC BY 4.0), ESCO v1.2.1 and public job-posting sets; skills for roles with few postings are drafted by the LLM and marked pending human review. |
| 2026-10-18 | LLM: DeepSeek (`deepseek-flash`, OpenAI-compatible API). Personal details are removed before sending; replies are cached; every call is logged; a monthly usage limit raises alerts at 80% and 100%. The fit score is never presented as a hiring probability. |
| 2026-10-18 | Career-direction model: v2 (linear SVM, TF-IDF) deployed at 81.5% test accuracy. A DeBERTa-v3-small fine-tuned on the local GPU (v5, ONNX fp32) reaches 88.2% on the same test set and is a deployment candidate; int8 export was rejected for losing accuracy. Full report: [research/README.md](../research/README.md). |
| 2026-10-18 | v5 was found to rely on a formatting shortcut (the two public datasets use different text formats); from v6 on, all text is normalised to one form. All models are now tested on 58 real Malaysian CVs. After an audit, v2, v6, v7 and v8 are statistically tied on real CVs (91–95%); v5 is clearly worse. v2 (SVM, 65 MB) stays deployed. Report: [research/README.md](../research/README.md). |
| 2026-10-18 | Test labels for model comparison must come from someone other than the person who labels the training data, to avoid shared-convention bias. Large synthetic data generation is on hold until a broader real-CV test set exists. |
| 2026-10-18 | Synthetic training resumes are generated from random profiles in code and written up by the LLM in layouts modelled on real Malaysian CVs and the JobStreet template, then typeset and read back with the app's extractor. Real CVs are kept for testing only. |
| 2026-10-18 | No public Malaysian resume dataset exists; a small consented set of local resumes is planned for testing only. |
| 2026-10-27 | UI refresh after user feedback: the all-glass Vision Smoke look was hard to read, so the app moves to a light paper style (navy text, green for skills you have, amber for points to add, all text 4.5:1 or more) with glass kept for the top bar, the side menu and the public pages over a Kuala Lumpur skyline photo. Dark glass stays as dark mode. Font changed from Inter to Atkinson Hyperlegible; all-caps labels removed; the side menu shows icons and opens on hover, with a pin. |
| 2026-10-15 | Secret keys (Supabase secret key, LLM key) live only in backend environment variables, never in Git or the frontend. Team members review code on GitHub and try the system on the hosted demo. |

## Backlog (after the confirmed core features)

New feature ideas, assessed under requirements §29 before they are added.

| Idea | Summary | Depends on |
|---|---|---|
| Role skill assessment | Timed multiple-choice test per job title and experience level, generated from the role's essential skills (DeepSeek, reviewed question bank). Server-side timing, random question/option order, copy blocking, tab-switch logging, attempt limits. Scores per skill shown to recruiters with the resume match before interviews; jobs recommended after the test. | Role catalogue, LLM integration |
| Portfolio links | Job Seekers add GitHub / portfolio / app links. Links are validated (https only, no private addresses), checked against Google Safe Browsing, opened in a new tab with an external-site notice, and visible to recruiters only after the Job Seeker applies. Optional later: verify public GitHub repositories via the GitHub API. | Profile, applications |

## Open decisions (TBD: decided when the related phase starts)

| Item | Needed by |
|---|---|
| Match-level thresholds (provisional: Strong ≥ 80, Good ≥ 65, Partial ≥ 45) | Task 3.3 |
| Deploy v5 Transformer or keep v2 SVM | Task 3.2 |
| Hosting provider and domain | Task 6.6 |

## Risks

| Risk | Impact | Mitigation |
|---|---|---|
| Large scope for one developer in 10 weeks | High | Build P1 first; week 10 is a buffer; flag delays early in weekly review |
| Supabase free plan limits (backups, project pause after inactivity) | Medium | Check limits in task 6.4; open the project before the demo |
| LLM overuse or misuse | Medium | Backend-only key, per-user rate limit, usage alerts, provider usage cap |
| Python 3.14 package compatibility | Low | Check each dependency before installing; separate env if needed |
| OCR quality on image resumes | Medium | Allow manual correction and re-upload (requirement §15) |
