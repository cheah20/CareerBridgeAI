import json
import socket
from types import SimpleNamespace
from uuid import uuid4

import httpx
import pytest
from fastapi import FastAPI, HTTPException
from fastapi.testclient import TestClient

from app.agents import admin_patrol, worker
from app.agents import brain as brain_data
from app.api import brain
from app.core.config import get_settings
from app.core.errors import register_error_handlers
from app.core.security import get_current_user
from app.db import supabase as db
from app.main import app as main_app
from app.schemas.user import CurrentUser, UserRole

RUN = str(uuid4())
TASK = str(uuid4())
SECRET = "Alice Tan alice@example.test resume says Python"
TABLES = {
    "agent_runs": [{
        "id": RUN, "agent": "career_coach", "status": "paused_for_approval", "goal": SECRET, "owner_id": str(uuid4()),
        "started_at": "2026-12-12T08:00:00+00:00", "updated_at": "2026-12-12T08:05:00+00:00", "finished_at": None,
        "model_calls": 3, "tokens": 420, "reply": SECRET,
        "steps": [
            {"n": 1, "tool": "read_resume", "status": "ok", "ms": 120, "created_at": "2026-12-12T08:00:01+00:00",
             "input_summary": SECRET, "result_summary": SECRET, "why_next": SECRET},
            {"n": 2, "tool": SECRET, "status": "weird", "ms": "x"},
            {"n": 3, "tool": "approval", "status": "waiting", "ms": 0},
        ]}],
    "agent_tasks": [{"id": TASK, "action": "scout", "state": "failed", "attempts": 3, "owner_id": str(uuid4()),
                     "created_at": "2026-12-12T07:00:00+00:00", "finished_at": "2026-12-12T07:01:00+00:00",
                     "safe_error_code": "exhausted", "output": {"draft": SECRET}}],
    "agent_checkpoints": [{"run_id": RUN, "waiting_for": SECRET}],
    "agent_approvals": [{"action": "build_report", "status": "pending", "level": 3, "reason": SECRET, "affects": SECRET,
                         "created_at": "2026-12-12T08:05:00+00:00", "decided_at": None}],
    "domain_events": [{"id": str(uuid4()), "type": "job_published", "occurred_at": "2026-12-12T06:00:00+00:00",
                       "processed_at": None, "payload": {"name": SECRET}}],
    "resume_analyses": [{"id": str(uuid4()), "state": "completed", "updated_at": "2026-12-12T05:00:00+00:00",
                         "result": {"text": SECRET}}],
    "applications": [{"id": str(uuid4()), "status": "applied", "updated_at": "2026-12-12T04:00:00+00:00",
                      "cover_note": SECRET}],
}


class Store:
    def __init__(self):
        self.calls = []

    def send(self, method, path, **kwargs):
        self.calls.append((method, path, kwargs))
        if path == "/rest/v1/rpc/admin_read":
            return httpx.Response(200, json=[])
        table = path.removeprefix("/rest/v1/")
        params = kwargs.get("params", {})
        rows = TABLES[table]
        since = params.get("updated_at", "")
        if since.startswith("gt."):
            rows = [r for r in rows if r["updated_at"] > since[3:]]
        if params.get("id", "").startswith("eq."):
            rows = [r for r in rows if r["id"] == params["id"][3:]]
        return httpx.Response(200, json=rows)


@pytest.fixture
def api(monkeypatch):
    store = Store()
    current = [None, False]

    async def user():
        if current[0] is None:
            raise HTTPException(401, "Login required.")
        return CurrentUser(id=uuid4(), email=None, role=current[0], account_status="active", access_token="",
                           is_super_admin=current[1])

    monkeypatch.setattr(socket.socket, "connect", lambda *a, **k: (_ for _ in ()).throw(AssertionError("network")))
    monkeypatch.setattr(db, "_send", store.send)
    monkeypatch.setattr(brain_data, "_cache", {"at": 0.0, "day": None, "rows": None})
    monkeypatch.setattr(admin_patrol, "_last", {"at": "2026-12-12T08:10:00+00:00", "incidents_created": 0,
                                                "needs_rule": 1, "findings": [{"source": RUN, "version": 1,
                                                                               "duty": "approval"}]})
    monkeypatch.setattr(worker, "last_tick", {"at": "2026-12-12T08:09:00+00:00", "ms": 40,
                                              "result": {"tasks": {"claimed": 1, "done": 1}, "emails": [SECRET]}})
    application = FastAPI()
    application.include_router(brain.router)
    register_error_handlers(application)
    application.dependency_overrides[get_current_user] = user
    with TestClient(application) as client:
        def request(path, role=None, super_admin=True):
            current[:] = [role, super_admin]
            return client.get(path)
        yield SimpleNamespace(request=request, store=store)


@pytest.mark.parametrize("path", ["/admin/brain", f"/admin/brain/runs/{RUN}"])
@pytest.mark.parametrize("role,super_admin,status", [
    (None, False, 401), (UserRole.JOB_SEEKER, False, 403), (UserRole.RECRUITER, False, 403), (UserRole.ADMIN, False, 403)])
def test_brain_data_is_super_admin_only(api, path, role, super_admin, status):
    assert api.request(path, role, super_admin).status_code == status
    assert api.store.calls == []


def test_graph_shape_and_counts(api):
    response = api.request("/admin/brain", UserRole.ADMIN)
    assert response.status_code == 200
    body = response.json()
    assert {r["id"] for r in body["roles"]} == {"job_seeker", "recruiter", "admin", "shared"}
    runs = {r["id"]: r for r in body["runs"]}
    coach = runs[RUN]
    assert coach["role"] == "job_seeker" and coach["lane"] == "coach" and coach["short"] == RUN[:8]
    assert [s["tool"] for s in coach["steps"]] == ["read_resume", "preparation_step", "approval"]
    assert [s["status"] for s in coach["steps"]] == ["ok", "failed", "waiting"]
    assert coach["waiting_for"] == "person" and coach["model_calls"] == 3 and coach["tokens"] == 420
    assert runs[TASK]["error"] == "exhausted" and runs[TASK]["steps"][0]["status"] == "failed"
    assert runs["patrol"]["steps"][0] == {"n": 1, "tool": "approval", "status": "blocked", "ms": 0, "tries": 1,
                                          "at": "2026-12-12T08:10:00+00:00", "summary": "1 to check"}
    assert runs["tick"]["steps"][0]["summary"] == "claimed 1 · done 1"
    assert {e["kind"] for e in body["events"]} == {"event", "analysis", "application"}
    assert {r["reason"] for r in body["needs_review"]} >= {"approval", "exhausted"}
    assert body["stats"]["waiting"] == 1 and body["stats"]["runs_today"] == 1
    assert body["online"] is True and body["now"]


def test_no_personal_fields_leak(api):
    for path in ("/admin/brain", f"/admin/brain/runs/{RUN}"):
        text = api.request(path, UserRole.ADMIN).text
        for word in ("Alice", "alice@", "resume says", "goal", "owner_id", "input_summary", "result_summary",
                     "why_next", "reply", "cover_note", "payload", "reason\": \"Alice"):
            assert word not in text, (path, word)
    selects = [c[2]["params"].get("select", "") for c in api.store.calls if "params" in c[2]]
    assert not any(field in s for s in selects for field in ("goal", "owner_id", "reply", "cover_note", "payload", "result,"))


def test_since_asks_only_for_newer_rows(api):
    body = api.request("/admin/brain?since=2026-12-12T08:06:00Z", UserRole.ADMIN).json()
    assert body["since"] == "2026-12-12T08:06:00+00:00"
    run_query = next(c[2]["params"] for c in api.store.calls if c[1] == "/rest/v1/agent_runs")
    assert run_query["updated_at"] == "gt.2026-12-12T08:06:00+00:00"
    assert RUN not in {r["id"] for r in body["runs"]}
    assert {r["id"] for r in body["runs"]} >= {"patrol", "tick"}
    assert api.request("/admin/brain?since=nonsense", UserRole.ADMIN).status_code == 422


def test_run_detail_has_steps_and_safe_approvals(api):
    body = api.request(f"/admin/brain/runs/{RUN}", UserRole.ADMIN).json()
    assert body["id"] == RUN and len(body["steps"]) == 3
    assert body["approvals"] == [{"action": "build_report", "status": "pending", "level": 3,
                                  "at": "2026-12-12T08:05:00+00:00", "decided_at": None}]
    assert api.request(f"/admin/brain/runs/{TASK}", UserRole.ADMIN).json()["kind"] == "task"
    assert api.request("/admin/brain/runs/not-a-uuid", UserRole.ADMIN).status_code == 422


def test_brain_page_is_public_html_without_secrets(monkeypatch):
    monkeypatch.setenv("SUPABASE_SECRET_KEY", "sb_secret_never_shown")
    get_settings.cache_clear()
    try:
        response = TestClient(main_app).get("/brain")
    finally:
        get_settings.cache_clear()
    assert response.status_code == 200 and response.headers["content-type"].startswith("text/html")
    assert "sb_secret_never_shown" not in response.text
    assert "sb_publishable_test" in response.text and "__NONCE__" not in response.text
    policy = response.headers["content-security-policy"]
    assert "default-src 'none'" in policy and "frame-ancestors 'none'" in policy and "unsafe-inline" not in policy
    supabase = get_settings().supabase_url.rstrip("/")
    assert f"connect-src 'self' {supabase};" in policy
    assert response.headers["cache-control"] == "no-store"
    config = json.loads(response.text.split('type="application/json">')[1].split("</script>")[0])
    assert set(config) == {"supabase", "key"}
    assert TestClient(main_app).get("/admin/brain").status_code == 401


def test_daily_counts_are_shared_for_a_few_seconds(api):
    def daily(calls):
        marks = ("started_at", "applied_at", "created_at")
        return [c for c in calls if any(k in c[2].get("params", {}) for k in marks)
                or c[2].get("params", {}).get("state") == "eq.failed"]
    api.request("/admin/brain", UserRole.ADMIN)
    first = len(api.store.calls)
    assert len(daily(api.store.calls)) >= 3
    api.request("/admin/brain?since=2026-12-12T08:06:00Z", UserRole.ADMIN)
    later = api.store.calls[first:]
    # The second poll reuses the daily counts.
    assert later and daily(later) == []


def test_graph_caps_steps_but_keeps_the_count_and_failure():
    steps = [{"n": i, "tool": "read_resume", "status": "ok"} for i in range(1, 40)]
    steps.append({"n": 40, "tool": "language_model", "status": "failed"})
    row = {"id": RUN, "agent": "career_coach", "status": "failed", "steps": steps}
    capped = brain_data.run(row, cap=brain_data.STEP_CAP)
    assert len(capped["steps"]) == brain_data.STEP_CAP and capped["step_count"] == 40
    assert capped["failed_step"]["n"] == 40 and capped["error"] == "model_failed"
    assert len(brain_data.run(row)["steps"]) == 40
