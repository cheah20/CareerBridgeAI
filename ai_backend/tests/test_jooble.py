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
from app.schemas import jobs as jobs_schema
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
    assert jooble.to_row(job(10, link="https://example.test/desc/10")) is None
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
    # Only one run a day, even after a restart while rows are fresh.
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


def test_only_jooble_links_are_kept():
    assert all(jobs_schema.jooble_url(u) for u in ["https://jooble.org/desc/1", "http://my.jooble.org/x"])
    for bad in ["javascript:alert(1)", "https://jooble.org.evil.test/x", "ftp://jooble.org/x",
                "https://evil.test/?jooble.org", "", None, "https://[bad"]:
        assert not jobs_schema.jooble_url(bad)


@pytest.fixture
def api(monkeypatch):
    me = str(uuid4())
    seen = []
    rows = [
        {"id": str(uuid4()), "source": "jooble", "url": "https://jooble.org/desc/1", "title": "Data Analyst",
         "company": "Fictional", "location": "Kuala Lumpur", "snippet": "SQL work", "salary": "RM 4,000",
         "posted_at": "2026-12-01T08:30:00+00:00"},
        {"id": str(uuid4()), "source": "jooble", "url": "https://evil.test/jooble", "title": "Chef",
         "company": None, "location": "Penang", "snippet": None, "salary": None, "posted_at": None},
    ]

    async def user():
        return CurrentUser(id=me, email=None, role="job_seeker", account_status="active", access_token="")

    def send(method, path, **kw):
        assert method == "GET" and path == "/rest/v1/external_jobs"
        seen.append(kw["params"])
        return httpx.Response(200, json=json.loads(json.dumps(rows)))

    monkeypatch.setattr(db, "_send", send)
    app = FastAPI()
    app.include_router(jobs.seeker)
    register_error_handlers(app)
    app.dependency_overrides[get_current_user] = user
    with TestClient(app) as client:
        yield SimpleNamespace(client=client, me=me, seen=seen, rows=rows)


def test_outside_jobs_are_labelled_and_never_scored(api):
    out = api.client.get("/seeker/external-jobs").json()
    assert [r["source"] for r in out] == ["jooble", "jooble"]
    assert set(out[0]) == {"id", "source", "url", "title", "company", "location", "snippet", "salary", "posted_at"}
    assert out[0]["url"] == "https://jooble.org/desc/1"
    # A link to any other site never reaches the seeker.
    assert out[1]["url"] is None
    params = api.seen[0]
    assert params["order"].startswith("posted_at.desc") and "skills" not in params["select"]
    assert (params["limit"], params["offset"]) == ("20", "0")


def test_outside_jobs_page_and_filter_on_the_server(api):
    api.client.get("/seeker/external-jobs", params={"limit": 5, "offset": 10, "search": "data analyst",
                                                    "location": "Kuala*Lumpur%"})
    params = api.seen[0]
    assert (params["limit"], params["offset"]) == ("5", "10")
    assert params["or"] == "(title.ilike.*data analyst*,company.ilike.*data analyst*,snippet.ilike.*data analyst*)"
    assert params["location"] == "ilike.*KualaLumpur*"
    assert api.client.get("/seeker/external-jobs", params={"search": "a,b)"}).status_code == 422
    assert len(api.seen) == 1


def test_one_outside_job_opens_by_id(api):
    api.rows[1:] = []
    row = api.client.get(f"/seeker/external-jobs/{api.rows[0]['id']}").json()
    assert row["title"] == "Data Analyst" and "estimated_match" not in row
    assert api.seen[0]["id"] == db.eq(api.rows[0]["id"])
    api.rows.clear()
    assert api.client.get(f"/seeker/external-jobs/{uuid4()}").status_code == 404
