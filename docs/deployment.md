# Deployment guide

This is a build recipe, not a deployment receipt. No live service or database was changed.

Build from the repository root with `docker build -t careerbridge-backend .`. The `.dockerignore` allowlist copies only the backend code, its packages and the public role catalogue. Credentials, local data, career models and tests stay out. The OCR models that come with RapidOCR are part of the image. Run one backend process and one replica. Supply settings through the host's private environment store. Set `TESTING_MODE=false`, `AGENT_HEARTBEAT_SECONDS=0`, `LLM_DAILY_REQUESTS_PER_USER=0`, exact `CORS_ORIGINS`, Supabase URL and publishable key, backend secret key and optional model provider settings. Preserve the approved monthly model limit and existing per-run bounds. Never put backend keys in Flutter, image layers, repository settings or workflow secrets.

The catalogue is already in the image at `/srv/data/catalog/roles.json`. Put the career model folder for the deployed version under `/srv/models/` with `registry.json`. Keep `/srv/models` writable if admins will deploy or roll back from the app. The backend writes AI usage records and its cache to `/srv/data/llm`. Keep that on storage that survives a restart, or the daily and monthly limits start again from zero. If you mount the whole of `/srv/data`, copy `catalog/roles.json` into it first, because the mount hides the copy in the image. Do not package a developer data directory. Missing artifacts prevent complete analysis. Patrol findings remain disposable; the Admin page shows restart loss. Orphaned uploads still require manual reconciliation. Multiple replicas, automatic cleanup and automatic deployment are incomplete.

## Static desktop web

From `frontend/`, run `flutter pub get`, then `flutter build web --release --dart-define=SUPABASE_URL="$SUPABASE_URL" --dart-define=SUPABASE_PUBLISHABLE_KEY="$SUPABASE_PUBLISHABLE_KEY" --dart-define=API_BASE_URL="$API_BASE_URL"`. These three values are public. Do not supply a secret key. Host only `frontend/build/web/`, never the repository or config directory. Serve over HTTPS with fallback to `index.html` for app routes. Configure Supabase Auth site URL and allowed redirect URLs for the exact deployed origin. Configure API CORS for that origin. Check the built output for unexpected files before upload.

## Scheduled checks

The existing `.github/workflows/agent-tick.yml` runs at minutes 13 and 43. Set repository variables `AGENT_TICK_URL` to the HTTPS backend `/internal/tick` endpoint and `AGENT_TICK_AUDIENCE` to the chosen audience. Match backend `TICK_OIDC_AUDIENCE`, `TICK_OIDC_REPOSITORY` (owner/repository), `TICK_OIDC_WORKFLOW_REF` (owner/repository/.github/workflows/agent-tick.yml@refs/heads/branch) and `TICK_OIDC_REF` (refs/heads/branch). These are configuration, not secrets. The workflow obtains a short-lived GitHub OIDC token with id-token permission. The backend checks RS256 signature, issuer, audience, expiry, issue time, not-before, repository, workflow and branch. Mismatches fail closed. No service key belongs in Actions. Schedules are best effort; pending tasks wait for a later pass.

## Outside job listings

Set `JOOBLE_API_KEY` in the backend's private environment store to show Jooble listings on the seeker Job matches page; leave it empty to turn the feed off. Request a key at https://jooble.org/api/about. Apply the `external_jobs` migration first. The tick fetches once a day, about 20 calls for popular catalogue titles in Malaysia, well under the 100 calls a day a key allows. A refused or failed call stops the fetch until the next day. Listings not seen for 14 days are deleted and at most 2000 are kept. They are recommend-only: seekers open them on Jooble and cannot apply in the app.

## Health and release checks

`GET /health` returns status, service and version. It is a process liveness check, not proof of database, model or provider readiness. The container polls it locally. Before opening traffic, check login, own-account isolation, private file download, a manual application and exact draft approval using synthetic data in staging. Replay every SQL check on a disposable database first. Check OIDC denial cases and a permitted bounded tick in staging. Keep the previous image and static bundle for rollback; database changes are additive and need separate review. Deployment, image build and live readiness remain unverified until the owner runs them.
