import json

import pytest

from app.agents import activity, coach, orchestrator, store
from app.llm.client import LLMUnavailable

from tests.agent_helpers import ENTRY, Script, call, local  # noqa: F401  keeps tests off real data


def test_the_demo_page_is_served_with_the_brain_interfaces():
    from app.api import agents_demo

    page = agents_demo.demo()
    assert page.path == agents_demo.PAGE
    assert page.path.is_file()
    data = agents_demo.system()
    assert [item["title"] for item in data["interfaces"]] == ["Job Seeker", "Recruiter", "Admin", "Shared core"]
    assert next(item for item in data["interfaces"] if item["id"] == "admin")["oversight"] is True


def test_each_tool_step_is_saved_before_the_next_call():
    saved = []

    def save(run):
        saved.append((len(run["steps"]), run["version"]))
        store.save_run(run)

    chat = Script([call("read_resume", why="read skills"),
                   call("find_role", query="data analyst", why="find the role"),
                   call("match_job", role_id="data-analyst", level="junior", why="check coverage")], "Ready")
    run = coach.start(ENTRY["id"], "data analyst", "tester", chat=chat, save=save)
    assert saved == [(1, 0), (2, 1), (3, 2), (3, 3)]
    assert store.get_run(run["id"])["version"] == 4


def test_the_system_returns_the_newest_forty_steps():
    from app.api import agents_demo

    for index in range(2):
        run = store.new_run("career_coach" if index else "recruitment", "sample", "tester", {})
        for n in range(25):
            orchestrator._step(run, "read_resume", "", "sample skills", "ok", "")
            run["steps"][-1]["created_at"] = f"2026-11-06T{index:02}:{n:02}:00Z"
        store.save_run(run)
    rows = agents_demo.system()["recent_steps"]
    assert len(rows) == 40
    assert rows[0]["n"] == 25
    assert rows[0]["interface_id"] == "job_seeker"
    assert rows[-1]["interface_id"] == "recruiter"
    assert [s["created_at"] for s in rows] == sorted((s["created_at"] for s in rows), reverse=True)


def test_activity_keeps_only_the_newest_five_hundred_lines(tmp_path, monkeypatch):
    from app.agents import activity
    from concurrent.futures import ThreadPoolExecutor

    monkeypatch.setattr(activity, "ACTIVITY_FILE", tmp_path / "activity.jsonl")
    for n in range(505):
        activity.record("job_seeker", "read_file", "ok", str(n))
    rows = activity.recent()
    assert len(rows) == 500
    assert rows[0]["result_summary"] == "5"
    with ThreadPoolExecutor(max_workers=8) as pool:
        list(pool.map(lambda n: activity.record("shared", "language_model", "ok", str(n)), range(80)))
    rows = activity.recent()
    assert len(rows) == len({row["id"] for row in rows}) == 500
    assert {str(n) for n in range(80)} <= {row["result_summary"] for row in rows[-80:]}


def test_activity_write_errors_never_reach_the_caller(tmp_path, monkeypatch):
    from app.agents import activity

    monkeypatch.setattr(activity, "ACTIVITY_FILE", tmp_path)
    activity.record("job_seeker", "read_file", "ok", "1 page read")
    assert activity.recent() == []


@pytest.mark.parametrize("ocr_pages", [0, 1])
def test_analysis_activity_never_contains_the_person_or_file_name(tmp_path, monkeypatch, ocr_pages):
    from types import SimpleNamespace
    from app.agents import activity
    from app.api import testing
    from app.services.resume_text import ExtractedText, FileKind
    from app.llm.profile_extract import from_dict

    monkeypatch.setattr(activity, "ACTIVITY_FILE", tmp_path / "activity.jsonl")
    monkeypatch.setattr(testing, "extract_text", lambda _: ExtractedText(
        "Aina Example\naina@example.test\n0123456789\nSKILLS\nPython", FileKind.PDF, "pdf-text", ocr_pages=ocr_pages))
    monkeypatch.setattr(testing, "extract_profile", lambda *a, **kw: from_dict(ENTRY["profile"]))
    monkeypatch.setattr(testing, "suggest_careers", lambda *a, **kw: (
        "sample", [SimpleNamespace(name="Data Science", label="data", probability=0.8)]))
    monkeypatch.setattr(testing, "enrich", lambda x: x)
    monkeypatch.setattr(testing.logbook, "save", lambda *a: None)
    entry = testing._run(b"sample", "Aina_Example_resume.pdf", testing._role("data-analyst"), "junior", True)
    monkeypatch.setattr(testing.logbook, "get_entry", lambda _: entry)
    monkeypatch.setattr(testing.logbook, "update", lambda _: None)
    monkeypatch.setattr(testing, "coach", lambda *a, **kw: SimpleNamespace(data={"tips": []}))
    testing.advice(entry["id"])
    text = activity.ACTIVITY_FILE.read_text()
    for private in ("Aina", "Example", "resume.pdf", "aina@example.test", "0123456789"):
        assert private not in text
    rows = activity.recent()
    assert {r["flow_id"] for r in rows} == {entry["id"]}
    assert {r["tool"] for r in rows} == {
        "read_file", "profile_extract", "match_job", "career_model", "coach_tips"} | ({"ocr"} if ocr_pages else set())
    assert all(r["status"] == "ok" for r in rows)


def test_analysis_failures_are_recorded_without_private_error_text(tmp_path, monkeypatch):
    from app.agents import activity
    from app.api import testing

    monkeypatch.setattr(activity, "ACTIVITY_FILE", tmp_path / "activity.jsonl")
    def fail():
        raise RuntimeError("Aina Example")
    with pytest.raises(RuntimeError):
        testing._observe("profile_extract", fail, lambda _: "unused")
    assert activity.recent()[0]["status"] == "failed"
    assert "Aina" not in activity.ACTIVITY_FILE.read_text()


def test_the_system_endpoint_returns_activity_without_a_run(tmp_path, monkeypatch):
    from fastapi import FastAPI
    from fastapi.testclient import TestClient
    from app.api import agents_demo

    activity.record("job_seeker", "match_job", "ok", "31% coverage")
    activity.record("shared", "language_model", "failed", "profile_extract")
    app = FastAPI()
    app.include_router(agents_demo.router)
    response = TestClient(app).get("/testing/agents/system")
    assert response.status_code == 200
    data = response.json()
    assert data["runs"] == []
    assert [r["tool"] for r in data["recent_steps"]] == ["language_model", "match_job"]
    assert all(r["run_id"] is None and r["agent"] == "analysis" for r in data["recent_steps"])
    assert data["tools"]["match_job"] == {"uses": 1, "last_status": "ok", "runs": []}
    assert "language_model" in data["interfaces"][-1]["tools"]


@pytest.mark.parametrize("tool_request", [False, True])
def test_real_model_requests_record_activity_but_cache_hits_do_not(tmp_path, monkeypatch, tool_request):
    import httpx
    from app.core.config import Settings
    from app.llm import client

    monkeypatch.setattr(client, "budget_status", lambda _: {"limited": False, "alert": False})
    monkeypatch.setattr(client, "LLM_DIR", tmp_path)
    monkeypatch.setattr(client, "CACHE_DIR", tmp_path / "cache")
    monkeypatch.setattr(client, "USAGE_LOG", tmp_path / "usage.jsonl")
    settings = Settings(supabase_url="https://example.test", supabase_publishable_key="sample",
                        deepseek_api_key="sample", testing_mode=True)
    def reply(url, **kwargs):
        return httpx.Response(200, json={"choices": [{"message": {"content": "{}"}}]},
                              request=httpx.Request("POST", url))
    monkeypatch.setattr(client.httpx, "post", reply)
    messages = [{"role": "user", "content": "Return JSON"}]
    if tool_request:
        client.chat_tools(messages, [], purpose="agent_career_coach", settings=settings)
    else:
        for _ in range(2):
            client.chat_json(messages, purpose="profile_extract", settings=settings)
    rows = activity.recent()
    assert len(rows) == 1
    assert rows[0]["interface_id"] == "shared"
    assert rows[0]["tool"] == "language_model"
    assert rows[0]["status"] == "ok"
    def fail(*args, **kwargs):
        raise httpx.ConnectError("private request details")
    monkeypatch.setattr(client.httpx, "post", fail)
    with pytest.raises(LLMUnavailable):
        client.chat_tools(messages, [], purpose="agent_career_coach", settings=settings)
    assert activity.recent()[-1]["status"] == "failed"
    assert "private" not in activity.ACTIVITY_FILE.read_text()


def test_requests_record_templates_and_safe_ids_without_private_data():
    from fastapi import FastAPI, HTTPException
    from fastapi.testclient import TestClient
    from app.core.trace import TraceMiddleware

    app = FastAPI()
    app.add_middleware(TraceMiddleware)

    @app.post('/recruiter/people/{person_id}/approve')
    def approve(person_id: str, body: dict):
        raise HTTPException(403, 'private refusal')

    client = TestClient(app)
    response = client.post('/recruiter/people/private-person/approve?token=private-query',
                           json={'email': 'aina@example.test'},
                           headers={'X-Request-ID': 'report_12-safe', 'Authorization': 'private-token'})
    assert response.status_code == 403
    assert len(response.headers["X-Request-ID"]) == 32
    assert response.headers["X-Request-ID"] != "report_12-safe"
    row = activity.recent()[0]
    assert row['tool'] == '/recruiter/people/{person_id}/approve'
    assert row['interface_id'] == 'recruiter'
    assert row['status'] == 'refused'
    assert row["request_id"] == response.headers["X-Request-ID"]
    assert "report_12-safe" not in activity.ACTIVITY_FILE.read_text()
    assert row['ms'] >= 0
    text = activity.ACTIVITY_FILE.read_text()
    for private in ('private-person', 'private-query', 'aina@example.test', 'private-token', 'private refusal'):
        assert private not in text
    for incoming in ('', 'a' * 65, 'unsafe@example.test', 'has space'):
        response = client.get('/unknown/private-person', headers={'X-Request-ID': incoming})
        assert len(response.headers['X-Request-ID']) == 32
        assert response.headers['X-Request-ID'] != incoming
        assert len(activity.recent()) == 1


def test_an_unmatched_path_records_nothing():
    import asyncio
    import httpx
    from fastapi import FastAPI, HTTPException
    from app.core.trace import TraceMiddleware

    app = FastAPI()
    app.add_middleware(TraceMiddleware)

    @app.get('/known')
    async def known():
        raise HTTPException(404, 'Missing sample')

    async def check():
        async with httpx.AsyncClient(transport=httpx.ASGITransport(app=app), base_url='http://test') as client:
            assert (await client.get('/unknown')).status_code == 404
            assert activity.recent() == []
            assert (await client.get('/known')).status_code == 404
            assert len(activity.recent()) == 1
            assert activity.recent()[0]['tool'] == '/known'
            assert activity.recent()[0]['status'] == 'refused'

    asyncio.run(check())


def test_failed_requests_record_only_the_exception_class():
    from fastapi import FastAPI
    from fastapi.testclient import TestClient
    from app.core.trace import TraceMiddleware

    app = FastAPI()
    app.add_middleware(TraceMiddleware)

    @app.get('/admin/broken')
    def broken():
        raise ValueError('aina@example.test private message')

    response = TestClient(app).get('/admin/broken')
    assert response.status_code == 500
    assert response.headers['X-Request-ID']
    row = activity.recent()[0]
    assert row['status'] == 'failed'
    assert row['interface_id'] == 'admin'
    assert row['result_summary'] == 'ValueError'
    assert 'aina@example.test' not in activity.ACTIVITY_FILE.read_text()
    assert 'private message' not in response.text


def test_noise_is_skipped_and_recording_failure_does_not_break_requests(monkeypatch):
    from fastapi import FastAPI
    from fastapi.testclient import TestClient
    from app.core.trace import TraceMiddleware

    app = FastAPI()
    app.add_middleware(TraceMiddleware)
    client = TestClient(app)
    for path in ('/health', '/favicon.ico', '/testing/agents/demo', '/testing/agents/system'):
        assert client.get(path).headers['X-Request-ID']
    assert activity.recent() == []

    @app.get('/seeker/coach')
    def coach_page():
        return {'ok': True}

    assert client.get('/seeker/coach').status_code == 200
    assert activity.recent()[0]['interface_id'] == 'job_seeker'
    assert activity.recent()[0]['status'] == 'ok'

    def fail(*args, **kwargs):
        raise OSError('unavailable')

    monkeypatch.setattr(activity, 'record', fail)
    response = client.get('/seeker/coach')
    assert response.status_code == 200
    assert response.headers['X-Request-ID']


def test_trace_lookup_returns_only_matching_activity():
    from fastapi import FastAPI
    from fastapi.testclient import TestClient
    from app.api import agents_demo

    activity.record('shared', '/testing/agents/runs/{run_id}/approve', 'refused', '', request_id='trace-12', ms=4)
    activity.record('shared', '/other', 'ok', '', request_id='other', ms=2)
    app = FastAPI()
    app.include_router(agents_demo.router)
    client = TestClient(app)
    rows = client.get('/testing/agents/trace/trace-12').json()
    assert len(rows) == 1
    assert rows[0]['request_id'] == 'trace-12'
    assert rows[0]['ms'] == 4
    assert client.get('/testing/agents/trace/missing').json() == []
    recent = client.get('/testing/agents/system').json()['recent_steps']
    assert next(row for row in recent if row['request_id'] == 'trace-12')['ms'] == 4


def test_the_main_app_registers_request_tracing(client):
    response = client.get('/health')
    assert response.headers['X-Request-ID']


@pytest.mark.parametrize('path,interface', [
    ('/testing/analyse', 'job_seeker'), ('/testing/tasks/{task_id}', 'job_seeker'),
    ('/testing/logbook/{entry_id}/advice', 'job_seeker'),
    ('/testing/catalog', 'job_seeker'), ('/testing/usage', 'shared'),
    ('/testing/agents/runs/{run_id}/approve', 'recruiter'), ('/other', 'shared'),
])
def test_request_interfaces_follow_the_route(path, interface):
    from fastapi import FastAPI
    from fastapi.testclient import TestClient
    from app.core.trace import TraceMiddleware

    app = FastAPI()
    app.add_middleware(TraceMiddleware)

    def endpoint():
        return {'ok': True}

    app.add_api_route(path, endpoint)
    url = path.replace('{task_id}', 'sample').replace('{entry_id}', 'sample').replace('{run_id}', 'sample')
    assert TestClient(app).get(url).status_code == 200
    assert activity.recent()[0]['interface_id'] == interface
    assert activity.recent()[0]['tool'] == path


def test_the_trail_orders_caps_and_filters_steps():
    from fastapi import FastAPI
    from fastapi.testclient import TestClient
    from app.api import agents_demo

    run = store.new_run("career_coach", "sample", "tester", {})
    for n in range(505):
        orchestrator._step(run, "match_job", "private input", "31% coverage", "ok", "private reason")
        run["steps"][-1]["created_at"] = f"2026-11-06T00:{n // 60:02}:{n % 60:02}Z"
    store.save_run(run)
    app = FastAPI()
    app.include_router(agents_demo.router)
    client = TestClient(app)
    rows = client.get("/testing/agents/trail").json()
    assert len(rows) == 500
    assert [r["created_at"] for r in rows] == sorted(r["created_at"] for r in rows)
    assert all(r["flow_id"] == run["id"] and r["flow_kind"] == "career_coach" for r in rows)
    assert all(r["interface_id"] == "job_seeker" for r in rows)
    assert "private" not in json.dumps(rows)
    later = client.get("/testing/agents/trail", params={"after": rows[-1]["created_at"]}).json()
    assert len(later) == 5
    assert all(r["created_at"] > rows[-1]["created_at"] for r in later)


def test_the_trail_groups_analysis_and_leaves_requests_single():
    from app.api import agents_demo

    activity.record("job_seeker", "read_file", "ok", "1 page read", flow_id="sample-flow")
    activity.record("shared", "language_model", "ok", "profile_extract")
    rows = agents_demo.trail()
    assert [r["flow_kind"] for r in rows] == ["analysis", "request"]
    assert [r["flow_id"] for r in rows] == ["sample-flow", None]


@pytest.mark.parametrize("path", ["/testing/agents/trail", "/testing/agents/patrol/inbox"])
def test_page_polling_does_not_fill_the_activity_file(path):
    activity.record("shared", path, "ok", "", request_id="sample-poll")
    assert activity.recent() == []


def test_old_unmatched_items_are_hidden_from_demo_responses(monkeypatch):
    from app.api import agents_demo

    run = store.new_run("career_coach", "sample", "tester", {})
    orchestrator._step(run, "/unmatched", "", "", "ok", "")
    orchestrator._step(run, "match_job", "", "31% coverage", "ok", "")
    store.save_run(run)
    rows = [
        {"id": "legacy", "tool": "/unmatched", "request_id": "sample-trace", "status": "ok",
         "created_at": "2026-11-06T00:00:00Z"},
        {"id": "kept", "tool": "/home", "request_id": "sample-trace", "status": "ok",
         "created_at": "2026-11-06T00:00:01Z"},
    ]
    monkeypatch.setattr(activity, "recent", lambda: rows)
    trail = agents_demo.trail()
    assert len(trail) == 2
    assert all(row["tool"] != "/unmatched" for row in trail)
    system = agents_demo.system()
    assert "/unmatched" not in system["tools"]
    assert len(system["recent_steps"]) == 2
    assert agents_demo.trace("sample-trace") == [rows[1]]
