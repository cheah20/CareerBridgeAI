# Owner setup (Ubuntu / WSL)

For the project owner only. Teammates on Windows: use the main [README](../README.md).

```bash
# backend
conda activate careerbridge-ai
cd ai_backend
python -m pip install -r requirements.txt
cp .env.example .env
fastapi dev app/main.py

# website (second terminal)
cd frontend
flutter run -d web-server --web-hostname localhost --web-port 8080 --dart-define-from-file=config/dev.json

# checks
cd ai_backend && python -m pytest
cd frontend && flutter test
supabase db query --linked -f supabase/checks/rls_check.sql
```

## Scheduled checks

Configure these backend environment settings before enabling the scheduled workflow. Leave them empty to keep scheduled access disabled.

- `TICK_OIDC_AUDIENCE`: the exact audience used by the scheduled request.
- `TICK_OIDC_REPOSITORY`: the allowed GitHub owner and repository.
- `TICK_OIDC_WORKFLOW_REF`: the allowed workflow path including its Git reference.
- `TICK_OIDC_REF`: the allowed branch reference.

Set the repository variables `AGENT_TICK_URL` to the HTTPS `/internal/tick` endpoint and `AGENT_TICK_AUDIENCE` to the same audience. The job skips while the URL is empty. It uses a short-lived GitHub identity with only identity-token permission; no additional repository secrets are needed.
