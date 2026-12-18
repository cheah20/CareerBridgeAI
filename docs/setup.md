# Setup guide

Use Python 3.14 and Flutter 3.47.7 for desktop web. From `ai_backend/`, run `python -m pip install -r requirements.txt`. From `frontend/`, run `flutter pub get`.

Copy the backend environment template to a private environment file and supply settings through the environment or that file. Empty template entries must be filled or removed to use typed defaults. Never commit credentials. Supply Supabase URL and publishable key. Local testing uses `TESTING_MODE=true`, `AGENT_HEARTBEAT_SECONDS=0` and `LLM_DAILY_REQUESTS_PER_USER=0`. Leave the monthly model limit at the owner's approved setting; do not raise it. Model advice needs a backend provider key. No key means advice is unavailable.

Frontend configuration contains only `SUPABASE_URL`, `SUPABASE_PUBLISHABLE_KEY`, and `API_BASE_URL`. Use a private `frontend/config/dev.json`. Allow the exact web origin in backend `CORS_ORIGINS` as a JSON array. Start and stop commands are in the root README. For Google sign-in on the System brain site, also allow `<API_BASE_URL>/brain` (for example `http://localhost:8000/brain`) as a Supabase redirect URL.

Signed-in use needs the additive migrations in filename order and private Storage buckets. Follow [database.md](database.md). Local analysis uses local files; signed-in analysis uses Supabase and must fail closed when storage is unavailable. Clean exports omit datasets, catalogs and model weights. Provision reviewed public catalogs and model artifacts separately before analysing resumes; this export is not a complete model distribution.

## Synthetic demonstration

Only use a freshly reset, isolated local Supabase instance. Export `DEMO_ENVIRONMENT=local-demo`, `SUPABASE_URL` with a loopback host, and `DEMO_SUPABASE_URL` with exactly the same URL. Supply backend Supabase credentials and unique passwords of at least twelve characters through `DEMO_SEEKER_PASSWORD`, `DEMO_RECRUITER_PASSWORD`, and `DEMO_ADMIN_PASSWORD`. Never put passwords in shell command arguments or logs.

From `ai_backend/`, explicitly run `python -m app.cli.seed_demo --confirm-demo`. It creates fictional seeker, recruiter and admin accounts with example.test emails, a pending company, membership, a draft job, seeker skills and a generated DOCX in private Storage. It does not publish a job, apply, contact candidates or enable standing rules. Review and publish manually through the signed-in journeys. The seed refuses remote hosts and unconfigured targets. It is intentionally not idempotent: after an interrupted run, reset the disposable local instance before retrying. No seed runs at import, server startup or container startup.
