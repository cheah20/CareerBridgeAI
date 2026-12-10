import json
from datetime import UTC, datetime, timedelta
from types import SimpleNamespace
from uuid import uuid4

import httpx
import pytest
from fastapi import FastAPI
from fastapi.testclient import TestClient

from app.agents import jooble, recruit_tools
from app.api import jobs
from app.core.errors import register_error_handlers
from app.core.security import get_current_user
from app.db import supabase as db
from app.schemas.user import CurrentUser

ROLES = [{"title": f"Role {n}", "postings": {"total": n}} for n in range(25)]


def job(n, **extra):
    return {"title": f"<b>Data</b> Analyst {n}", "location": "Kuala Lumpur", "company": "Fictional Sdn Bhd",
            "snippet": "Build dashboards with SQL&nbsp;and <b>Python</b>...", "salary": "", "source": "x",
            "type": "Full-time", "link": f"https://jooble.org/desc/{n}", "updated": "2026-12-01T08:30:00.0000000",
            "id": n, **extra}


@pytest.fixture
def feed(monkeypatch):
    calls, saved = [], []
    state = SimpleNamespace(calls=calls, saved=saved, status=200, jobs=[job(1), job(1), job(2)], last_seen=[])

    def handler(req):
        calls.append(req)
        return httpx.Response(state.status, json={"totalCount": len(state.jobs), "jobs": state.jobs})

    real = httpx.Client
    monkeypatch.setattr(jooble.httpx, "Client", lambda **kw: real(transport=httpx.MockTransport(handler), **kw))
    monkeypatch.setattr(jooble, "get_settings", lambda: SimpleNamespace(jooble_api_key="k123"))
    monkeypatch.setattr(jooble, "load_roles", lambda: ROLES)
    monkeypatch.setattr(jooble, "_tried", None)
    monkeypatch.setattr(recruit_tools, "_skills", lambda: ["SQL", "Python", "Power BI"])
    monkeypatch.setattr(db, "select", lambda table, **kw: state.last_seen)
    monkeypatch.setattr(db, "rpc", lambda name, rows: saved.append((name, rows)) or {"saved": len(rows)})
    return state


def test_row_is_cleaned_and_tagged_without_a_model(monkeypatch):
    monkeypatch.setattr(recruit_tools, "_skills", lambda: ["SQL", "Python", "Power BI"])
    row = jooble.to_row(job(7))
    assert row["title"] == "Data Analyst 7"
    assert row["snippet"] == "Build dashboards with SQL and Python ..."
    assert row["salary"] is None
    assert row["posted_at"] == "2026-12-01T08:30:00+00:00"
    assert sorted(row["skills"]) == ["Python", "SQL"]
    assert row["url"] == "https://jooble.org/desc/7"
    assert jooble.to_row(job(8, link="javascript:alert(1)")) is None
    assert jooble.to_row(job(9, updated=""))["posted_at"] is None


def test_daily_fetch_uses_fixed_titles_and_dedupes_by_link(feed):
    assert jooble.fetch() == {"saved": 2}
    assert len(feed.calls) == jooble.TITLES
    first = feed.calls[0]
    assert str(first.url) == "https://jooble.org/api/k123"
    assert json.loads(first.content) == {"keywords": "Role 24", "location": "Malaysia", "page": "1"}
    name, rows = feed.saved[0]
    assert name == "save_external_jobs"
    assert [r["url"] for r in rows] == ["https://jooble.org/desc/1", "https://jooble.org/desc/2"]
    # one run a day, even after a restart while the rows are fresh
    assert jooble.fetch() == {"saved": 0}
    jooble._tried = None
    feed.last_seen = [{"last_seen": datetime.now(UTC).isoformat()}]
    assert jooble.fetch() == {"saved": 0}
    assert len(feed.calls) == jooble.TITLES


def test_refused_key_stops_for_the_day(feed, caplog):
    feed.status = 429
    assert jooble.run() == {"saved": 0}
    assert len(feed.calls) == 1
    assert "status=429" in caplog.text and "k123" not in caplog.text
    assert jooble.run() == {"saved": 0}
    assert len(feed.calls) == 1 and not feed.saved


def test_old_rows_are_fetched_again(feed):
    feed.last_seen = [{"last_seen": (datetime.now(UTC) - timedelta(days=1)).isoformat()}]
    assert jooble.fetch() == {"saved": 2}


def test_no_key_means_no_calls(feed, monkeypatch):
    monkeypatch.setattr(jooble, "get_settings", lambda: SimpleNamespace(jooble_api_key=""))
    assert jooble.run() == {"saved": 0}
    assert not feed.calls


def test_store_failure_never_breaks_the_tick(feed, monkeypatch):
    def down(*args, **kw):
        raise db.StoreUnavailable("down")

    monkeypatch.setattr(db, "rpc", down)
    assert jooble.run() == {"saved": 0}


def test_estimated_match_uses_skill_aliases():
    have = jooble.owned(["Microsoft Excel", "sql", None, " "])
    assert jooble.estimate(["SQL", "Excel", "Python", "Power BI"], have) == 50
    assert jooble.estimate([], have) is None
    assert jooble.estimate(["SQL"], set()) is None


@pytest.fixture
def api(monkeypatch):
    me = str(uuid4())
    seen = []
    rows = [
        {"id": str(uuid4()), "source": "jooble", "url": "https://jooble.org/desc/1", "title": "Chef",
         "company": None, "location": "Penang", "snippet": None, "skills": []},
        {"id": str(uuid4()), "source": "jooble", "url": "https://jooble.org/desc/2", "title": "Data Analyst",
         "company": "Fictional", "location": "Kuala Lumpur", "snippet": "SQL work", "skills": ["SQL", "Python"]},
        {"id": str(uuid4()), "source": "jooble", "url": "https://jooble.org/desc/3", "title": "Nurse",
         "company": None, "location": None, "snippet": None, "skills": ["Patient Care"]},
    ]

    async def user():
        return CurrentUser(id=me, email=None, role="job_seeker", account_status="active", access_token="")

    def send(method, path, **kw):
        assert method == "GET"
        seen.append((path, kw["params"]))
        if path == "/rest/v1/resume_analyses":
            return httpx.Response(200, json=[{"skills": ["SQL"]}])
        assert path == "/rest/v1/external_jobs"
        return httpx.Response(200, json=json.loads(json.dumps(rows)))

    monkeypatch.setattr(db, "_send", send)
    app = FastAPI()
    app.include_router(jobs.seeker)
    register_error_handlers(app)
    app.dependency_overrides[get_current_user] = user
    with TestClient(app) as client:
        yield SimpleNamespace(client=client, me=me, seen=seen)


def test_seekers_see_outside_jobs_ranked_by_estimated_match(api):
    out = api.client.get("/seeker/external-jobs").json()
    assert [r["title"] for r in out] == ["Data Analyst", "Nurse", "Chef"]
    assert [r["estimated_match"] for r in out] == [50, 0, None]
    assert set(out[0]) == {"id", "source", "url", "title", "company", "location", "snippet", "estimated_match"}
    analysis = api.seen[0][1]
    assert analysis["owner_id"] == db.eq(api.me) and analysis["state"] == "eq.completed"
    assert api.client.get("/seeker/external-jobs", params={"limit": 1, "offset": 1}).json()[0]["title"] == "Nurse"
