# Local demo

This implementation is awaiting owner-run acceptance. Real Postgres replay, Flutter login lifecycle and all-page checks have not passed in this export. Do not use it with a hosted database.

Use a clean export. Do not copy settings files, private resumes or trained models into it. Install the backend dependencies from `ai_backend/requirements-demo.txt` in an environment with `initdb`, `pg_ctl`, `psql` and Flutter on PATH. The commands below use the owner's `pgtest` environment; it must also contain the backend dependencies. Run as an ordinary user, because Postgres refuses root startup.

From the repository root, start the database, shim and backend:

```sh
PYTHONPATH=ai_backend conda run -n pgtest python -B -m app.demo.run start --root .
```

In a second terminal, start Flutter separately:

```sh
(cd frontend && flutter run -d chrome --web-hostname=127.0.0.1 --web-port=8080 --dart-define-from-file=config/demo.json)
```

Open `http://127.0.0.1:8080`. Startup waits for the shim and backend before printing this address. The generated `frontend/config/demo.json` contains only public local configuration and the fictional login details. It is private on disk and ignored by Git. Never share it. The service credential stays in the private state directory and is excluded from frontend configuration.

On the login page, the Local demo banner has three account buttons. Each fills the email and password without submitting. Click the ordinary Log in button yourself.

| Account | What to explore |
| --- | --- |
| `seeker@example.test` | Open Resume profile for the fictional DOCX and synthetic analysis. Open Applications for six historical examples. Open Today and Missions for due steps, a helper draft and a digest. |
| `recruiter@example.test` | Open Company and Jobs, then Applications. Inspect a shared request and a private request. Edit and approve an exact draft yourself before sharing new contact. |
| `admin@example.test` | Open company and job reviews, bug reports and standing rules. Inspect an approved active rule and an expired rule. Enable, change or revoke rules only through explicit actions. The System brain site is not available here: this admin is not a super admin and the demo sign-in shim does not allow the backend origin. |

The reset creates 8 fictional companies, 6 recruiters, 30 seekers, 35 jobs and 90 applications across a month of activity. It includes company proofs, completed practice resumes and analyses, a due mission, helper drafts and a digest, review queues, standing rules, bug reports and historical preparation traces. The local model registry contains two small classifiers trained only on the synthetic role examples, with no evaluation claims. All fixture history is synthetic. Names and content repeat after reset; dates follow the reset day and credentials rotate. Login does not create applications, approve requests, contact applicants or save plans.

Management commands, from the repository root:

```sh
PYTHONPATH=ai_backend conda run -n pgtest python -B -m app.demo.run status --root .
PYTHONPATH=ai_backend conda run -n pgtest python -B -m app.demo.run credentials --root .
PYTHONPATH=ai_backend conda run -n pgtest python -B -m app.demo.run tick --root .
PYTHONPATH=ai_backend conda run -n pgtest python -B -m app.demo.run stop --root .
PYTHONPATH=ai_backend conda run -n pgtest python -B -m app.demo.run reset --root .
```

`credentials` lists account emails; account buttons fill passwords without displaying them. `tick` runs one existing worker pass with no cloud schedule. `stop` keeps data. `reset` stops the local services, removes only verified private demo state, rotates credentials, rebuilds and reseeds. Restart Flutter after reset so its generated configuration matches the new accounts. Signing keys rotate on every service restart, invalidating earlier access tokens.

State lives at `~/.cache/careerbridge-demo` with private permissions. Postgres listens only on a private Unix socket. The shim uses `127.0.0.1:54321`; the backend uses `127.0.0.1:8000`. Occupied ports cause startup refusal. Demo startup ignores inherited application credentials and does not read settings files. Flutter rejects altered or remote demo URLs before initializing its auth SDK.

There is no trained model, external model call, OCR download, SMTP delivery or cloud scheduler in this demo. Scanned images are unavailable; use the fictional DOCX. Deterministic preparation uses `Prepared automatically`. Existing application limits remain in force. Hiring, rejection, banning and live model changes remain manual. Fixture scores are visibly synthetic and do not order or hide applicants.

Run the isolated demo tests without importing the shared backend test setup:

```sh
PYTHONPATH=ai_backend python -m pytest -q -rs --confcutdir=ai_backend/demo_tests ai_backend/demo_tests
```

Missing Postgres executables produce explicit integration skips. If the executables exist, startup, migration and assertion errors fail the tests. The driver dependency must be installed. The shared backend suite, Flutter widget tests, Flutter analysis, page checks and SQL checks still need owner-run validation before acceptance.
