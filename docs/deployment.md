# Deployment guide

This is a build recipe, not a deployment receipt. No live service or database was changed.

Build from the repository root with `docker build -t careerbridge-backend .`. The allowlist copies backend source and dependencies only. Credentials, local data, weights, tests and test artifacts are excluded. Run one backend process and one replica. Supply settings through the host's private environment store. Set `TESTING_MODE=false`, `AGENT_HEARTBEAT_SECONDS=0`, `LLM_DAILY_REQUESTS_PER_USER=0`, exact `CORS_ORIGINS`, Supabase URL and publishable key, backend secret key and optional model provider settings. Preserve the approved monthly model limit and existing per-run bounds. Never put backend keys in Flutter, image layers, repository settings or workflow secrets.

Provision reviewed model and public catalog artifacts as separate read-only mounts at `/srv/models/` and `/srv/data/catalog/roles.json`, as expected by `app/ml/catalog.py` and `app/matching/roles.py`. Persist minimal operational usage records on a protected backend volume at `/srv/data/`. Do not package a developer data directory. Missing artifacts prevent complete analysis. Patrol findings remain disposable; the Admin page shows restart loss. Orphaned uploads still require manual reconciliation. Multiple replicas, automatic cleanup and automatic deployment are incomplete.

## Static desktop web

From `frontend/`, run `flutter pub get`, then `flutter build web --release --dart-define=SUPABASE_URL="$SUPABASE_URL" --dart-define=SUPABASE_PUBLISHABLE_KEY="$SUPABASE_PUBLISHABLE_KEY" --dart-define=API_BASE_URL="$API_BASE_URL"`. These three values are public. Do not supply a secret key. Host only `frontend/build/web/`, never the repository or config directory. Serve over HTTPS with fallback to `index.html` for app routes. Configure Supabase Auth site URL and allowed redirect URLs for the exact deployed origin. Configure API CORS for that origin. Check the built output for unexpected files before upload.

## Scheduled checks

The existing `.github/workflows/agent-tick.yml` runs at minutes 13 and 43. Set repository variables `AGENT_TICK_URL` to the HTTPS backend `/internal/tick` endpoint and `AGENT_TICK_AUDIENCE` to the chosen audience. Match backend `TICK_OIDC_AUDIENCE`, `TICK_OIDC_REPOSITORY` (owner/repository), `TICK_OIDC_WORKFLOW_REF` (owner/repository/.github/workflows/agent-tick.yml@refs/heads/branch) and `TICK_OIDC_REF` (refs/heads/branch). These are configuration, not secrets. The workflow obtains a short-lived GitHub OIDC token with id-token permission. The backend checks RS256 signature, issuer, audience, expiry, issue time, not-before, repository, workflow and branch. Mismatches fail closed. No service key belongs in Actions. Schedules are best effort; pending tasks wait for a later pass.

## Health and release checks

`GET /health` returns status, service and version. It is a process liveness check, not proof of database, model or provider readiness. The container polls it locally. Before opening traffic, check login, own-account isolation, private file download, a manual application and exact draft approval using synthetic data in staging. Replay every SQL check on a disposable database first. Check OIDC denial cases and a permitted bounded tick in staging. Keep the previous image and static bundle for rollback; database changes are additive and need separate review. Deployment, image build and live readiness remain unverified until the owner runs them.
