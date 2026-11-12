import socket
import threading
from datetime import date
from types import SimpleNamespace
from uuid import uuid4

import httpx
import pytest
from fastapi import FastAPI, HTTPException
from fastapi.testclient import TestClient

from app.agents import scout, worker
from app.api import admin
from app.core import scope
from app.core.errors import register_error_handlers
from app.core.security import get_current_user
from app.db import supabase as db
from app.schemas.user import CurrentUser


TODAY = date(2026, 11, 11)
JOB = {"status": "published", "required_skills": [" Python "], "location": "Singapore", "work_mode": "on_site"}
PROFILE = {"skills": ["python"], "preferred_locations": []}


def test_single_skill_and_normalized_reason():
    result = scout.match(JOB, PROFILE, False, TODAY)
    assert result == {"suggested": True, "shared_skills": ["python"], "missing_skills": [], "coverage": 100,
                      "receipt": {"marker": "Prepared automatically", "rule_version": 1}}
    assert scout.match({**JOB, "required_skills": [" Python ", "PYTHON", "SQL", ""]}, PROFILE, False, TODAY)["coverage"] == 50


@pytest.mark.parametrize("job,profile,applied", [
    ({**JOB, "required_skills": ["python", "sql", "dart"]}, PROFILE, False),
    ({**JOB, "required_skills": []}, PROFILE, False),
    (JOB, {"skills": ["sql"]}, False),
    ({**JOB, "status": "closed"}, PROFILE, False),
    ({**JOB, "status": "draft"}, PROFILE, False),
    ({**JOB, "application_deadline": "2026-11-10"}, PROFILE, False),
    (JOB, PROFILE, True),
    (JOB, {**PROFILE, "preferred_locations": ["Tokyo"]}, False),
    ({**JOB, "location": None}, {**PROFILE, "preferred_locations": [""]}, False),
])
def test_matching_counterexamples(job, profile, applied):
    assert scout.match(job, profile, applied, TODAY)["suggested"] is False


def test_threshold_deadline_and_remote():
    job = {**JOB, "required_skills": ["python", "sql", "dart", "go", "rust"], "application_deadline": "2026-11-11"}
    assert scout.match(job, {"skills": ["python", "sql"]}, False, TODAY)["suggested"]
    assert scout.match({**JOB, "work_mode": "remote"}, {**PROFILE, "preferred_locations": ["Tokyo"]}, False, TODAY)["suggested"]
    assert scout.match(JOB, {**PROFILE, "preferred_locations": [" SINGAPORE "]}, False, TODAY)["suggested"]


def test_rounded_percentage_cannot_cross_the_threshold():
    required = [f"skill{n}" for n in range(20000)]
    result = scout.match({**JOB, "required_skills": required}, {"skills": required[:7999]}, False, TODAY)
    assert result["coverage"] == 40
    assert result["suggested"] is False


@pytest.fixture
def settings_api(monkeypatch):
    ids = {role: str(uuid4()) for role in ("job_seeker", "other", "admin", "recruiter", "disabled")}
    current = [None]
    stored = {}
    calls = []

    async def user():
        actor = current[0]
        if actor is None:
            raise HTTPException(401)
        if actor == "disabled":
            raise HTTPException(403)
        return CurrentUser(id=ids[actor], email=None, role="job_seeker" if actor == "other" else actor,
                           account_status="active", access_token="")

    def send(method, path, **kwargs):
        assert scope.current().user_id == ids[current[0]]
        calls.append((method, path, kwargs))
        if path == "/rest/v1/user_agent_settings":
            assert method == "GET"
            params = kwargs["params"]
            assert params == {"limit": "1", "user_id": db.eq(ids[current[0]]), "select": "job_helper,helper_drafts,digest_email"}
            return httpx.Response(200, json=[stored[ids[current[0]]]] if ids[current[0]] in stored else [])
        assert method == "POST" and path == "/rest/v1/rpc/set_job_helper_settings"
        body = kwargs["json"]
        assert set(body) == {"actor", "helper", "drafts", "digest_email"}
        assert body["actor"] == ids[current[0]]
        row = {"job_helper": body["helper"], "helper_drafts": body["drafts"], "digest_email": body["digest_email"]}
        stored[body["actor"]] = row
        return httpx.Response(200, json=row)

    def forbidden(*args, **kwargs):
        raise AssertionError("unexpected local or network access")

    monkeypatch.setattr(db, "_send", send)
    monkeypatch.setattr(socket.socket, "connect", forbidden)
    app = FastAPI()
    app.include_router(admin.router)
    register_error_handlers(app)
    app.dependency_overrides[get_current_user] = user
    with TestClient(app) as client:
        def request(method, actor="job_seeker", **kwargs):
            current[0] = actor
            return client.request(method, "/seeker/job-helper", **kwargs)
        yield SimpleNamespace(request=request, stored=stored, calls=calls, ids=ids)


DEFAULTS = {"job_helper": False, "helper_drafts": False, "digest_email": False}


def test_settings_default_save_and_owner_isolation(settings_api):
    api = settings_api
    assert api.request("GET").json() == DEFAULTS
    saved = {key: True for key in DEFAULTS}
    assert api.request("PUT", json=saved).json() == saved
    assert api.request("GET").json() == saved
    assert api.request("GET", "other").json() == DEFAULTS
    assert api.request("PUT", "other", json={**DEFAULTS, "actor": api.ids["job_seeker"]}).status_code == 422
    assert api.request("GET").json() == saved
    assert scope.current() is None


@pytest.mark.parametrize("method", ["GET", "PUT"])
@pytest.mark.parametrize("actor,status", [(None, 401), ("admin", 403), ("recruiter", 403), ("disabled", 403)])
def test_settings_reject_wrong_identity(settings_api, method, actor, status):
    kwargs = {"json": DEFAULTS} if method == "PUT" else {}
    assert settings_api.request(method, actor, **kwargs).status_code == status
    assert settings_api.calls == []


@pytest.mark.parametrize("value", [None, 1, "true"])
def test_settings_require_explicit_booleans(settings_api, value):
    assert settings_api.request("PUT", json={**DEFAULTS, "job_helper": value}).status_code == 422
    assert settings_api.calls == []


def test_settings_failure_has_no_local_fallback(settings_api, monkeypatch):
    def unavailable(*args, **kwargs):
        raise db.StoreUnavailable("unavailable")
    monkeypatch.setattr(db, "_send", unavailable)
    assert settings_api.request("GET").status_code == 503
    assert settings_api.request("PUT", json=DEFAULTS).status_code == 503
    assert settings_api.stored == {}


def test_worker_dispatch_and_concurrent_passes(monkeypatch):
    entered = threading.Event()
    release = threading.Event()
    actor, task_id, token = (str(uuid4()) for _ in range(3))
    task = {"id": task_id, "owner_id": actor, "action": "scout", "claim_token": token, "attempts": 1}
    calls = []
    result = []

    def send(method, path, **kwargs):
        calls.append((method, path, kwargs))
        if path == "/rest/v1/agent_tasks":
            assert kwargs["params"]["action"] == "in.(practice,scout,draft)"
            assert kwargs["params"]["limit"] == str(worker.BATCH)
            return httpx.Response(200, json=[{"id": task_id}] if kwargs["params"]["state"] == "eq.pending" else [])
        body = kwargs["json"]
        if path.endswith("claim_agent_task"):
            assert body == {"task": task_id}
            return httpx.Response(200, json=[task])
        if path.endswith("scout_task_source"):
            assert scope.current().user_id == actor
            assert body == {"task": task_id, "token": token, "actor": actor}
            entered.set()
            assert release.wait(5)
            return httpx.Response(200, json={"job": JOB, "profile": PROFILE, "applied": False, "today": TODAY.isoformat()})
        assert path.endswith("complete_agent_task")
        assert body == {"task": task_id, "token": token, "result": scout.match(JOB, PROFILE, False, TODAY)}
        return httpx.Response(200, json=True)

    monkeypatch.setattr(db, "_send", send)
    thread = threading.Thread(target=lambda: result.append(worker.run_due()))
    thread.start()
    try:
        assert entered.wait(5)
        before = len(calls)
        assert worker.run_due() == {"claimed": 0, "done": 0, "retry": 0}
        assert len(calls) == before
    finally:
        release.set()
        thread.join(5)
    assert result == [{"claimed": 1, "done": 1, "retry": 0}]
    assert scope.current() is None


def test_enqueue_cursor_and_grouped_delivery_boundary(monkeypatch):
    jobs = [str(uuid4()) for _ in range(3)]
    owners = [str(uuid4()) for _ in range(2)]
    ticks = []
    calls = []

    def send(method, path, **kwargs):
        calls.append((method, path))
        if path.endswith("domain_events"):
            assert kwargs["params"]["limit"] == "3" and kwargs["params"]["processed_at"] == "is.null"
            return httpx.Response(200, json=[{"entity_id": job} for job in jobs])
        if path.endswith("enqueue_job_scout"):
            assert kwargs["json"]["batch_size"] == 100 and kwargs["json"]["after_user"] is None
            assert kwargs["json"]["job"] in jobs
            return httpx.Response(200, json={"enqueued": 2})
        if path.endswith("pending_helper_notice_owners"):
            assert kwargs["json"] == {"batch_size": 100}
            return httpx.Response(200, json=[{"owner_id": owner} for owner in sorted(owners)])
        assert path.endswith("publish_helper_notice")
        ticks.append(kwargs["json"])
        return httpx.Response(200, json=kwargs["json"]["actor"] == owners[0])

    monkeypatch.setattr(db, "_send", send)
    assert scout.enqueue() == 6
    tick = str(uuid4())
    assert scout.deliver(tick) == 1
    assert sorted(ticks, key=lambda row: row["actor"]) == [{"actor": owner, "tick": tick} for owner in sorted(owners)]
    assert len(calls) == 7


def test_notice_recipients_are_selected_in_the_database_before_the_bounded_delivery(monkeypatch):
    later = str(uuid4())
    calls = []

    def send(method, path, **kwargs):
        calls.append(path)
        if path.endswith("pending_helper_notice_owners"):
            assert kwargs["json"] == {"batch_size": 100}
            return httpx.Response(200, json=[{"owner_id": later}])
        assert path.endswith("publish_helper_notice")
        assert kwargs["json"]["actor"] == later
        return httpx.Response(200, json=True)

    monkeypatch.setattr(db, "_send", send)
    assert scout.deliver() == 1
    assert len(calls) == 2
