# Test report

Results from this clean export on 11 November 2026. External services and live database writes were not used.

| Command | Result |
|---|---|
| `cd ai_backend && python -m pytest -q tests/test_seed_demo.py` | 11 passed |
| `cd ai_backend && python -m pytest -q tests/test_seed_demo.py tests/test_fit.py tests/test_resume_markdown.py` | 42 passed |
| `cd ai_backend && python -m pytest tests --collect-only -vv` | 682 tests collected |
| `cd ai_backend && python -m pytest -q` | Stalled without a result; interrupted |
| `cd ai_backend && python -m pytest -q tests` | Stalled without a result; interrupted |
| `cd ai_backend && PYTHONUNBUFFERED=1 python -m pytest -q tests -o faulthandler_timeout=20` | Stalled entering the existing admin TestClient fixture; stack dump after twenty seconds; interrupted |
| `cd frontend && flutter analyze` | Exit 1 before analysis: installed SDK cache is read-only |
| `cd frontend && flutter test` | Exit 1 before tests: installed SDK cache is read-only |
| `cd frontend && flutter build web --release` | Exit 1 before build: installed SDK cache is read-only |
| `bash -n run.sh research/training/heat_guard.sh research/training/run_experiments.sh research/training/watch_progress.sh` | Passed |
| `python -m compileall -q ai_backend/app/cli/seed_demo.py ai_backend/tests/test_seed_demo.py` | Passed |

The full backend stack dump stopped in `starlette/testclient.py` entering the portal from `tests/test_admin_backend.py:138`, with the event loop waiting in a selector. This establishes a blocked test run, not a passing suite or a proven application defect. Rerun on the owner's machine. No test workaround was added.

Docker is not installed, so container build validation could not run. Postgres execution is unavailable by the relay constraints; no SQL checks were executed. No standalone page-check executable was found in this export. The owner must run the page check from their harness, every SQL check, complete backend tests, Flutter analysis and tests, the static build and the container build.

The new tests inspect seed requests at the backend HTTP boundary. They include a configured success case and refusal counterexamples for missing environment selection, mismatched target, remote target, missing keys, each missing password and absent confirmation. They inspect generated DOCX content, draft job state and lack of application writes, and verify error output omits exception payloads. There were no live seed, model, Supabase or deployment checks.
