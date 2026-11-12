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

## Email

Application emails go out from the scheduled tick. Leave `MAIL_PROVIDER` empty to send nothing; the recruiter pages then say that email is not set up.

- `MAIL_PROVIDER`: `console` only logs that an email went out (for demos and tests), `smtp` sends it.
- `MAIL_FROM`, `MAIL_SMTP_HOST`, `MAIL_SMTP_PORT`, `MAIL_SMTP_USER`, `MAIL_SMTP_PASSWORD`: the SMTP account, used only with `smtp`.
- `APP_URL`: the public web address linked from every email.

A seeker gets a receipt when they apply. Emails about a status change or an interview go out only after the recruiter reads the exact text and clicks "Send this email"; the text is kept until it is sent and then cleared. Seekers can switch off the status emails in their settings; interview details are always sent.

The seeker settings page has three Job helper switches, all off by default. Apply `20261111150000_job_scout.sql` and replay `supabase/checks/job_scout_check.sql` before enabling the helper. The existing scheduled tick pages through publication events, prepares deterministic suggestions and groups notices after maintenance. It shares the reminder allowance and defers notices when that allowance is full. With the drafts switch on, the tick also prepares up to three private application drafts a day for the best matches (apply `20261112090000_helper_preparation.sql` and replay `helper_preparation_check.sql`). Apply `20261112100000_helper_digest.sql` and replay `helper_digest_check.sql` for Today, daily summaries and digest mail. The tick reads three publication events per pass. Digests run after 23:00 UTC, with delayed passes coalesced into one current-day summary; they share the notification allowance. The email switch is separate consent and needs Job helper on and an active account. Digest mail uses the same `MAIL_PROVIDER` and `APP_URL` settings, contains only a generic summary-ready message and the authenticated app link, and waits during 15:00 to 23:00 UTC. Leave `MAIL_PROVIDER` empty to send nothing. An unknown delivery is not retried for that digest. No new environment settings are required.

Apply `20261112120000_autonomy_polish.sql` and replay the three helper checks after the digest fix. Daytime helper notices reserve one notification slot for the daily summary when the allowance is at least two. With one slot, the summary replaces that day's helper notice. Catch-up summaries cover updates since the last summary, show at most 20 lines and count remaining items. Today always reads current content. Preparation overview shows summary emails with unknown outcomes older than one hour; do not resend them.
