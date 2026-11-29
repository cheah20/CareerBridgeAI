# Automatic checks for the backend

Run all of them with `python -m pytest` inside the `ai_backend` folder.
They use pretend data and never call the real database or the paid AI.

Agent acceptance against a local backend started with `TESTING_MODE=true`:

```sh
python -m tests_e2e.agent_acceptance --api http://127.0.0.1:8010 --report /tmp/agent-acceptance.md
python -m tests_e2e.agent_acceptance --dry --report /tmp/agent-acceptance-dry.md
```

Run from `ai_backend`. Live mode uses the real configured model, uploads synthetic
resumes, saves agent runs and missions, changes local reminder settings and ticks
simulated dates. Use a dedicated testing backend: ticks also process other saved
due missions and candidate requests. Dry mode uses temporary storage, scripted
model replies and a fake unreadable-image result; it checks the runner, not model
or OCR quality. Every result must be PASS for exit 0; SKIP and NOT BUILT return 1.
The report records unsupported features and failures without hiding them.
