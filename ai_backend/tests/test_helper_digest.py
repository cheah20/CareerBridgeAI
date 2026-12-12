import json
import socket
from datetime import UTC, date, datetime
from pathlib import Path
from types import SimpleNamespace
from uuid import uuid4

import httpx
import pytest
from fastapi import FastAPI, HTTPException
from fastapi.testclient import TestClient

from app.agents import admin_patrol, helper_digest, recruit_tools, scout
from app.api import admin
from app.core import scope
from app.core.errors import register_error_handlers
from app.core.security import get_current_user
from app.db import admin_store
from app.db import supabase as db
from app.schemas.user import CurrentUser
from app.services import mail
from app.services.rejection import ADVICE


def test_identical_scout_fixtures_used_by_python_and_sql():
    check = Path(__file__).resolve().parents[2] / "supabase/checks/helper_digest_check.sql"
    text = check.read_text(encoding="utf-8")
    fixtures = json.loads(text.split("$fixtures$")[1])
    assert len(fixtures) >= 15
    assert "private.scout_result(a,job.id) = f->'expected'" in text
    for fixture in fixtures:
        job, profile = fixture["job"], fixture["profile"]
        if "required_count" in fixture:
            job["required_skills"] = [f"skill{n}" for n in range(fixture["required_count"])]
            profile["skills"] = job["required_skills"][:fixture["shared_count"]]
            fixture["expected"]["shared_skills"] = sorted(profile["skills"])
            fixture["expected"]["missing_skills"] = sorted(job["required_skills"][fixture["shared_count"]:])
        assert scout.match(job, profile, fixture["applied"], date.fromisoformat(fixture["today"])) == fixture["expected"]


@pytest.fixture
def api(monkeypatch):
    ids = {role: str(uuid4()) for role in ("job_seeker", "other", "admin", "recruiter", "disabled")}
    current = [None]
    calls = []

    async def user():
        if current[0] is None:
            raise HTTPException(401)
        if current[0] == "disabled":
            raise HTTPException(403)
        return CurrentUser(id=ids[current[0]], email=None,
                           role="job_seeker" if current[0] == "other" else current[0],
                           account_status="active", access_token="",
                           is_super_admin=current[0] == "admin")

    latest = {
        "id": str(uuid4()), "role": "Synthetic analyst",
        "skills": [{"name": "SQL", "core": True, "found": None, "gain": 6}],
    }

    job = str(uuid4())

    def send(method, path, **kwargs):
        if method == "GET" and path == "/rest/v1/jobs":
            assert current[0] == "job_seeker"
            assert kwargs["params"] == {"id": f"in.({job})", "status": "eq.published", "select": "id,companies(name)"}
            return httpx.Response(200, json=[{"id": job, "companies": {"name": "Fictional Studio"}}])
        if method == "GET":
            assert path == "/rest/v1/resume_analyses"
            assert kwargs["params"] == {
                "owner_id": db.eq(ids[current[0]]), "state": "eq.completed",
                "order": "created_at.desc,id.desc", "limit": "1",
                "select": "id,result",
            }
            assert scope.current().user_id == ids[current[0]]
            row = {
                "id": latest["id"],
                "result": {
                    "role": {"title": latest["role"]},
                    "assessment": {
                        "skills_detail": [{**latest["skills"][0], "evidence": {"text": "private proof"}}],
                    },
                },
            }
            return httpx.Response(200, json=[row] if current[0] == "job_seeker" else [])
        assert method == "POST"
        body = kwargs["json"]
        assert body["actor"] == ids[current[0]]
        calls.append((path, body))
        if path.endswith("read_helper_today"):
            assert scope.current().user_id == ids[current[0]]
            return httpx.Response(200, json={
                "suggestions": [{"job_id": job, "reason": {"shared_skills": ["sql"], "missing_skills": ["power bi"]}}]
                if current[0] == "job_seeker" else [],
                "advice": [{"id": str(uuid4()), "reason": "skills"}] if current[0] == "job_seeker" else [],
            })
        if path.endswith("edit_helper_preference"):
            assert body["confirmed"] is True
            return httpx.Response(200, json={"id": str(uuid4()), "version": 2})
        if path.endswith("undo_helper_preference"):
            if current[0] == "other":
                raise db.Refused("edit_missing")
            return httpx.Response(200, json={"version": 3, "ignored_skill_gaps": []})
        assert path.endswith("helper_oversight") and current[0] == "admin"
        return httpx.Response(200, json={"queued": {"scout": 2}, "failed": 1, "drafts": 2, "digests": 3})

    def forbidden(*args, **kwargs):
        raise AssertionError("unexpected local or external access")

    monkeypatch.setattr(recruit_tools, "_skills", lambda: ["SQL", "Power BI", "Python"])
    monkeypatch.setattr(db, "_send", send)
    monkeypatch.setattr(socket.socket, "connect", forbidden)
    monkeypatch.setattr(admin_store, "usage_this_month", lambda: {"available": False})
    app = FastAPI()
    app.include_router(admin.router)
    register_error_handlers(app)
    app.dependency_overrides[get_current_user] = user
    with TestClient(app) as client:
        def request(method, path, actor="job_seeker", **kwargs):
            current[0] = actor
            return client.request(method, path, **kwargs)
        yield SimpleNamespace(request=request, calls=calls, ids=ids, latest=latest)


def test_today_keeps_catalogue_spelling_for_returned_skills_only(api):
    result = api.request("GET", "/seeker/today").json()
    assert result["skill_labels"] == {"sql": "SQL", "power bi": "Power BI"}
    assert result["suggestions"][0]["company"] == "Fictional Studio"
    assert result["suggestions"][0]["reason"]["missing_skills"] == ["power bi"]
    assert "skill_labels" not in api.request("GET", "/seeker/today", "other").json()


def test_today_latest_analysis_is_owner_scoped(api):
    assert api.request("GET", "/seeker/today").json()["latest_analysis"] == api.latest
    response = api.request("GET", "/seeker/today?actor=" + api.ids["job_seeker"], "other")
    assert response.status_code == 200
    assert response.json()["latest_analysis"] is None


def test_today_advice_is_existing_text_and_owner_scoped(api):
    assert api.request("GET", "/seeker/today").json()["advice"][0]["rejection_advice"] == ADVICE["skills"]
    assert api.request("GET", "/seeker/today", "other").json()["advice"] == []
    assert scope.current() is None
    assert api.request("GET", "/seeker/today?actor=" + api.ids["job_seeker"], "other").json()["advice"] == []


@pytest.mark.parametrize("path,method,body", [
    ("/seeker/today", "GET", None),
    ("/seeker/helper-preferences", "POST", {"skill": "sql", "expected_version": 1, "confirmed": True}),
    (f"/seeker/helper-preferences/{uuid4()}/undo", "POST", None),
])
@pytest.mark.parametrize("actor,status", [(None, 401), ("admin", 403), ("recruiter", 403), ("disabled", 403)])
def test_seeker_routes_refuse_wrong_identity(api, path, method, body, actor, status):
    assert api.request(method, path, actor, **({"json": body} if body else {})).status_code == status
    assert api.calls == []


def test_preference_confirm_and_foreign_undo(api):
    body = {"skill": "sql", "expected_version": 1, "confirmed": False}
    assert api.request("POST", "/seeker/helper-preferences", json=body).status_code == 400
    assert api.calls == []
    body["confirmed"] = True
    edit = api.request("POST", "/seeker/helper-preferences", json=body).json()["id"]
    assert api.request("POST", f"/seeker/helper-preferences/{edit}/undo", "other").status_code == 404
    assert api.request("POST", f"/seeker/helper-preferences/{edit}/undo").json()["ignored_skill_gaps"] == []
    assert api.request("POST", "/seeker/helper-preferences", json={**body, "actor": api.ids["other"]}).status_code == 422


@pytest.mark.parametrize("actor", [None, "job_seeker", "other", "recruiter", "disabled"])
def test_oversight_requires_admin(api, actor):
    assert api.request("GET", "/admin/helper-oversight", actor).status_code in (401, 403)
    assert api.calls == []


def test_oversight_structural_result(api):
    result = api.request("GET", "/admin/helper-oversight", "admin").json()
    assert result == {"queued": {"scout": 2}, "failed": 1, "drafts": 2, "digests": 3, "usage": {"available": False}}


@pytest.mark.parametrize("method,path,body,actor", [
    ("GET", "/seeker/today", None, "job_seeker"),
    ("POST", "/seeker/helper-preferences", {"skill": "sql", "expected_version": 1, "confirmed": True}, "job_seeker"),
    ("POST", f"/seeker/helper-preferences/{uuid4()}/undo", None, "job_seeker"),
    ("GET", "/admin/helper-oversight", None, "admin"),
])
def test_no_local_fallback(api, monkeypatch, method, path, body, actor):
    def unavailable(*args, **kwargs):
        raise db.StoreUnavailable("unavailable")
    monkeypatch.setattr(db, "_send", unavailable)
    assert api.request(method, path, actor, **({"json": body} if body else {})).status_code == 503


def test_empty_mail_provider_does_not_even_claim(monkeypatch):
    monkeypatch.setattr(mail, "configured", lambda: False)
    def forbidden(*args, **kwargs):
        raise AssertionError("delivery should be disabled")
    monkeypatch.setattr(db, "_send", forbidden)
    monkeypatch.setattr(mail, "send", forbidden)
    assert helper_digest.deliver() == {"sent": 0, "unknown": 0}


def test_digest_delivery_uses_generic_copy_and_never_retries_unknown(monkeypatch):
    digest = str(uuid4())
    blocked = str(uuid4())
    states = {digest: "queued", blocked: "queued"}
    sends = []
    monkeypatch.setattr(mail, "configured", lambda: True)
    monkeypatch.setattr(helper_digest, "get_settings", lambda: SimpleNamespace(app_url="https://app.example.test"))

    job = str(uuid4())

    def send(method, path, **kwargs):
        if method == "GET" and path == "/rest/v1/jobs":
            assert current[0] == "job_seeker"
            assert kwargs["params"] == {"id": f"in.({job})", "status": "eq.published", "select": "id,companies(name)"}
            return httpx.Response(200, json=[{"id": job, "companies": {"name": "Fictional Studio"}}])
        if path.endswith("helper_digest_mail") and method == "GET":
            assert kwargs["params"] == {"select": "digest_id", "state": "eq.queued", "order": "digest_id", "limit": "20"}
            return httpx.Response(200, json=[{"digest_id": key} for key in states if states[key] == "queued"])
        assert method == "POST" and path.endswith("claim_helper_digest_mail")
        key = kwargs["json"]["digest"]
        if key == blocked:
            return httpx.Response(200, content="null", headers={"Content-Type": "application/json"})
        assert states[key] == "queued"
        states[key] = "unknown"
        return httpx.Response(200, json={"digest_id": key, "address": "synthetic@example.test"})

    def uncertain(address, subject, body):
        sends.append((address, subject, body))
        assert states[digest] == "unknown"
        raise OSError("delivery outcome unavailable")

    monkeypatch.setattr(db, "_send", send)
    monkeypatch.setattr(mail, "send", uncertain)
    assert helper_digest.deliver() == {"sent": 0, "unknown": 1}
    assert helper_digest.deliver() == {"sent": 0, "unknown": 0}
    assert sends == [("synthetic@example.test", "Your CareerBridge summary is ready",
                      "Your CareerBridge summary is ready. Open the app and sign in to view it: https://app.example.test/seeker")]


def test_confirmed_send_finishes_once(monkeypatch):
    digest = str(uuid4())
    calls = []
    monkeypatch.setattr(mail, "configured", lambda: True)
    monkeypatch.setattr(helper_digest, "get_settings", lambda: SimpleNamespace(app_url="https://app.example.test/"))
    monkeypatch.setattr(mail, "send", lambda *args: calls.append("send"))
    job = str(uuid4())

    def send(method, path, **kwargs):
        if method == "GET" and path == "/rest/v1/jobs":
            assert current[0] == "job_seeker"
            assert kwargs["params"] == {"id": f"in.({job})", "status": "eq.published", "select": "id,companies(name)"}
            return httpx.Response(200, json=[{"id": job, "companies": {"name": "Fictional Studio"}}])
        calls.append(path.rsplit("/", 1)[1])
        if method == "GET":
            return httpx.Response(200, json=[{"digest_id": digest}])
        assert kwargs["json"] == {"digest": digest}
        if path.endswith("claim_helper_digest_mail"):
            return httpx.Response(200, json={"address": "synthetic@example.test"})
        assert path.endswith("finish_helper_digest_mail")
        return httpx.Response(200, json=True)
    monkeypatch.setattr(db, "_send", send)
    assert helper_digest.deliver() == {"sent": 1, "unknown": 0}
    assert calls == ["helper_digest_mail", "claim_helper_digest_mail", "send", "finish_helper_digest_mail"]


def test_patrol_queries_forty_five_minute_threshold(monkeypatch):
    fixed = datetime(2026, 11, 12, 23, tzinfo=UTC)
    class Clock:
        @staticmethod
        def now(tz):
            return fixed
    monkeypatch.setattr(admin_patrol, "datetime", Clock)
    observed = []
    job = str(uuid4())

    def send(method, path, **kwargs):
        if method == "GET" and path == "/rest/v1/jobs":
            assert current[0] == "job_seeker"
            assert kwargs["params"] == {"id": f"in.({job})", "status": "eq.published", "select": "id,companies(name)"}
            return httpx.Response(200, json=[{"id": job, "companies": {"name": "Fictional Studio"}}])
        assert method == "GET"
        if path.endswith("agent_tasks"):
            observed.append(kwargs["params"]["next_at"])
        return httpx.Response(200, json=[])
    monkeypatch.setattr(db, "_send", send)
    admin_patrol.run()
    assert observed == ["lt.2026-11-12T22:15:00+00:00"]


def test_digest_mail_waits_for_app_link(monkeypatch):
    monkeypatch.setattr(mail, "configured", lambda: True)
    monkeypatch.setattr(helper_digest, "get_settings", lambda: SimpleNamespace(app_url=""))
    def forbidden(*args, **kwargs):
        raise AssertionError("no mail claim without an app link")
    monkeypatch.setattr(db, "_send", forbidden)
    monkeypatch.setattr(mail, "send", forbidden)
    assert helper_digest.deliver() == {"sent": 0, "unknown": 0}
