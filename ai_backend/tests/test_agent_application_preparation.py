from datetime import UTC, datetime, timedelta

import pytest

from app.agents import events, orchestrator, recruitment, store
from app.llm.client import LLMUnavailable

from tests.agent_helpers import ENTRY, JOB, Script, call, local  # noqa: F401  keeps tests off real data


def report_chat():
    return Script([call("read_application")], [call("read_resume")], [call("extract_job_skills")],
                  [call("check_evidence", skills=["Python", "Excel", "SQL"])], [call("build_report", summary="Evidence checked.")])


def test_apply_waits_for_a_tick_without_calling_the_model():
    first = events.apply(ENTRY["id"], JOB, "tester", chat=Script())
    assert first["event"]["prep"]["tries"] == 0
    assert first["run"]["status"] == "preparing"
    assert not first["run"].get("turns")
    events.process(datetime.now(UTC) + timedelta(seconds=1), chat=report_chat(), expire=False)
    run = store.get_run(first["run"]["id"])
    assert run["context"]["report"]["skills"]
    assert run["receipt"]["model_used"] is True
    assert events.ready("tester")[0]["state"] == "ready"


def test_three_failed_preparations_use_tools_without_asking_the_candidate(monkeypatch):
    monkeypatch.setattr(orchestrator, "MODEL_RETRY_WAIT", 0)
    first = events.apply(ENTRY["id"], JOB, "tester")
    now = datetime.now(UTC) + timedelta(seconds=1)
    for n in range(3):
        events.process(now + timedelta(minutes=n),
                       chat=Script(LLMUnavailable("offline"), LLMUnavailable("offline")), expire=False)
    run = store.get_run(first["run"]["id"])
    assert run["status"] == "done"
    assert run["receipt"]["model_used"] is False
    assert [s["tool"] for s in run["steps"]][-5:] == [
        "read_application", "read_resume", "extract_job_skills", "check_evidence", "build_report"]
    assert not any(s["tool"] == "request_evidence" for s in run["steps"])
    assert {r["skill"] for r in run["context"]["report"]["skills"]} == {"Python", "Excel", "SQL"}


def test_a_slow_preparation_does_not_hold_the_events_lock():
    import threading
    from concurrent.futures import ThreadPoolExecutor

    entered, release = threading.Event(), threading.Event()
    chat = report_chat()

    def slow(*args, **kw):
        entered.set()
        assert release.wait(5)
        return chat(*args, **kw)

    events.apply(ENTRY["id"], JOB, "tester")
    with ThreadPoolExecutor(max_workers=2) as pool:
        tick = pool.submit(events.process, datetime.now(UTC) + timedelta(seconds=1), slow, False)
        assert entered.wait(2)
        try:
            applied = pool.submit(events.apply, ENTRY["id"], dict(JOB, title="Another analyst"), "tester")
            assert applied.result(timeout=1)["started"]
        finally:
            release.set()
        tick.result(timeout=5)


def test_ready_reports_follow_application_time_and_hide_resume_text():
    first = events.apply(ENTRY["id"], JOB, "tester")
    second = events.apply(ENTRY["id"], dict(JOB, title="Python analyst", description="Python is required.", skills=["Python"]), "tester")
    now = datetime.now(UTC) + timedelta(seconds=1)
    events.process(now, chat=Script(*report_chat().turns, [call("read_application")], [call("read_resume")],
                                  [call("extract_job_skills")], [call("check_evidence", skills=["Python"])],
                                  [call("build_report", summary="Python listed.")]), expire=False)
    rows = events.ready("tester")
    assert [r["run_id"] for r in rows] == [first["run"]["id"], second["run"]["id"]]
    assert all(set(r) == {"run_id", "job_title", "applied_at", "state", "receipt", "skills"} for r in rows)


def test_fallback_finishes_a_partly_completed_model_attempt(monkeypatch):
    monkeypatch.setattr(orchestrator, "MODEL_RETRY_WAIT", 0)
    first = events.apply(ENTRY["id"], JOB, "tester")
    now = datetime.now(UTC) + timedelta(seconds=1)
    chat = Script([call("read_application")], [call("read_resume")], [call("extract_job_skills")],
                  [call("check_evidence", skills=["Python", "Excel", "SQL"])],
                  LLMUnavailable("offline"), LLMUnavailable("offline"))
    events.process(now, chat=chat, expire=False)
    for n in (1, 2):
        events.process(now + timedelta(minutes=n),
                       chat=Script(LLMUnavailable("offline"), LLMUnavailable("offline")), expire=False)
    run = store.get_run(first["run"]["id"])
    assert run["status"] == "done" and run["context"]["report"]["skills"]
    assert any(t["ok"] for t in run["turns"])
    assert run["receipt"]["model_used"] is False


def test_pending_preparation_is_not_failed_or_stuck_in_the_patrol():
    from app.agents import patrol

    first = events.apply(ENTRY["id"], JOB, "tester")
    record = patrol.run(datetime.now(UTC) + timedelta(hours=1))
    assert not record or not any(f.get("target_id") == first["run"]["id"]
                                and f["duty"] in {"failed", "stuck"} for f in record["findings"])


def test_a_preparation_retry_waits_until_due_and_a_cycle_takes_at_most_two(monkeypatch):
    monkeypatch.setattr(orchestrator, "MODEL_RETRY_WAIT", 0)
    for n in range(3):
        events.apply(ENTRY["id"], dict(JOB, title=f"Analyst {n}"), "tester")
    now = datetime.now(UTC) + timedelta(seconds=1)
    offline = lambda *a, **kw: (_ for _ in ()).throw(LLMUnavailable("offline"))
    assert events.process(now, chat=offline, expire=False)["prepared"] == 2
    assert events.process(now, chat=offline, expire=False)["prepared"] == 1
    assert events.process(now, chat=Script(), expire=False)["prepared"] == 0


def test_the_ready_endpoint_uses_the_testing_guard_and_returns_preparing_rows():
    from fastapi import FastAPI
    from fastapi.testclient import TestClient
    from app.api import agents
    from app.api.testing import TESTER_ID

    first = events.apply(ENTRY["id"], JOB, TESTER_ID)
    app = FastAPI()
    app.include_router(agents.router)
    guarded = []
    app.dependency_overrides[agents.local_only] = lambda: guarded.append(True)
    with TestClient(app) as client:
        response = client.get("/testing/agents/recruitment/ready")
    assert response.status_code == 200 and guarded
    assert response.json()[0]["run_id"] == first["run"]["id"]
    assert response.json()[0]["state"] == "preparing"


def test_a_broken_report_stops_after_five_tries(monkeypatch):
    monkeypatch.setattr(orchestrator, "MODEL_RETRY_WAIT", 0)
    monkeypatch.setattr(recruitment, "_rules_report", lambda run: 1 / 0)
    first = events.apply(ENTRY["id"], JOB, "tester")
    now = datetime.now(UTC) + timedelta(seconds=1)
    offline = lambda *a, **kw: (_ for _ in ()).throw(LLMUnavailable("offline"))
    for n in range(2):
        events.process(now + timedelta(minutes=n), chat=offline, expire=False)
    # The third try uses the rules report, which fails here.
    for n in (2, 3, 4):
        with pytest.raises(ZeroDivisionError):
            events.process(now + timedelta(minutes=n), chat=offline, expire=False)
    # After giving up, the run is not picked again.
    assert events.process(now + timedelta(minutes=10), chat=offline, expire=False)["prepared"] == 0
    assert store.get_run(first["run"]["id"])["status"] == "failed"
    assert events.ready("tester")[0]["state"] == "could not prepare"


def test_a_run_waiting_for_approval_says_so_in_the_ready_list():
    first = events.apply(ENTRY["id"], JOB, "tester")
    run = store.get_run(first["run"]["id"])
    run.update(status="paused_for_approval")
    run["checkpoint"]["waiting_for"] = "approval"
    store.save_run(run)
    assert events.ready("tester")[0]["state"] == "needs your approval"


def test_the_fallback_uses_the_typed_skills_when_the_text_names_none(monkeypatch):
    monkeypatch.setattr(orchestrator, "MODEL_RETRY_WAIT", 0)
    first = events.apply(ENTRY["id"], dict(JOB, description="Weekly reports for the team.", skills=["SQL"]), "tester")
    now = datetime.now(UTC) + timedelta(seconds=1)
    offline = lambda *a, **kw: (_ for _ in ()).throw(LLMUnavailable("offline"))
    for n in range(3):
        events.process(now + timedelta(minutes=n), chat=offline, expire=False)
    run = store.get_run(first["run"]["id"])
    assert run["status"] == "done"
    assert [r["skill"] for r in run["context"]["report"]["skills"]] == ["SQL"]


def test_one_broken_preparation_does_not_hold_up_the_next(monkeypatch):
    first = events.apply(ENTRY["id"], JOB, "tester")
    second = events.apply(ENTRY["id"], dict(JOB, title="Second analyst"), "tester")
    real = recruitment.prepare

    def flaky(run, event, **kw):
        if run["id"] == first["run"]["id"]:
            raise OSError("disk")
        return real(run, event, **kw)
    monkeypatch.setattr(recruitment, "prepare", flaky)
    with pytest.raises(OSError):
        events.process(datetime.now(UTC) + timedelta(seconds=1), chat=report_chat(), expire=False)
    assert store.get_run(second["run"]["id"])["context"]["report"]
    assert store.get_run(first["run"]["id"])["status"] == "preparing"


def test_giving_up_marks_the_run_before_the_event(monkeypatch):
    first = events.apply(ENTRY["id"], JOB, "tester")
    monkeypatch.setattr(recruitment, "prepare", lambda run, event, **kw: 1 / 0)
    monkeypatch.setattr(events, "GIVE_UP_AFTER", 1)
    real = events._save

    def no_failed_event(data):
        if any((e.get("prep") or {}).get("state") == "failed" for e in data["domain_events"]):
            raise OSError("disk")
        real(data)
    monkeypatch.setattr(events, "_save", no_failed_event)
    with pytest.raises(OSError):
        events.process(datetime.now(UTC) + timedelta(seconds=1), expire=False)
    assert store.get_run(first["run"]["id"])["status"] == "failed"
