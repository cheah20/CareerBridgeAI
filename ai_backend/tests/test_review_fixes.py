import logging
import uuid
from pathlib import Path

import httpx
import pytest
from fastapi import FastAPI, HTTPException
from fastapi.testclient import TestClient

from app.core.errors import register_error_handlers
from app.core.trace import TraceMiddleware
from app.db import supabase as db


@pytest.mark.parametrize("status", [400, 403, 503])
def test_upstream_logs_exclude_private_path_and_body(monkeypatch, caplog, status):
    private = "Synthetic Candidate candidate@example.test private resume content"
    transport = httpx.MockTransport(lambda request: httpx.Response(status, json={"message": private}))
    client = httpx.Client(transport=transport, base_url="https://example.test")
    monkeypatch.setattr(db, "client", lambda: client)
    with caplog.at_level(logging.WARNING):
        with pytest.raises(db.StoreUnavailable if status == 503 else db.Refused):
            db.download(private)
    assert f"status={status} count=1" in caplog.text
    assert private not in caplog.text
    assert "candidate@example.test" not in caplog.text
    assert "/storage/" not in caplog.text
    client.close()


@pytest.mark.parametrize("status", [403, 409, 503, 500])
def test_request_errors_make_minimal_logs_and_audit_rows(monkeypatch, caplog, status):
    app = FastAPI()
    app.add_middleware(TraceMiddleware)
    register_error_handlers(app)
    private = "Synthetic Candidate candidate@example.test private resume content"
    rows = []
    monkeypatch.setattr(db, "insert", lambda table, row: rows.append((table, row)))
    monkeypatch.setattr("app.core.trace.activity.record", lambda *args, **kw: None)

    @app.get("/seeker/review/{item}")
    def fail(item: str):
        if status == 500:
            raise RuntimeError(private)
        if status == 503:
            raise db.StoreUnavailable(private)
        raise HTTPException(status, private)

    with caplog.at_level(logging.WARNING):
        response = TestClient(app, raise_server_exceptions=False).get(
            "/seeker/review/candidate@example.test", headers={"X-Request-ID": "candidate_name"})
    assert response.status_code == status
    assert response.headers["cache-control"] == "no-store"
    event = "request_failed" if status >= 500 else "request_refused"
    assert len(rows) == 1
    table, row = rows[0]
    assert table == "admin_audit_events"
    assert set(row) == {"id", "event"}
    assert str(uuid.UUID(row["id"])) == row["id"]
    assert row["event"] == event
    assert f"{event} id=" in caplog.text
    assert private not in caplog.text
    assert "candidate@example.test" not in caplog.text
    assert "candidate_name" not in caplog.text
    assert not any(record.exc_info for record in caplog.records)


def test_audit_failure_preserves_original_error(monkeypatch, caplog):
    app = FastAPI()
    app.add_middleware(TraceMiddleware)
    register_error_handlers(app)

    def unavailable(*args, **kw):
        raise db.StoreUnavailable("private backend response")

    monkeypatch.setattr(db, "insert", unavailable)
    monkeypatch.setattr("app.core.trace.activity.record", lambda *args, **kw: None)

    @app.get("/seeker/review")
    def fail():
        raise HTTPException(403, "Access refused.")

    assert TestClient(app).get("/seeker/review").status_code == 403
    assert "audit_unavailable count=1" in caplog.text
    assert "private backend response" not in caplog.text


def test_unconfigured_tick_skips_without_extra_permissions():
    root = Path(__file__).resolve().parents[2]
    workflow = (root / ".github/workflows/agent-tick.yml").read_text()
    assert "    if: ${{ vars.AGENT_TICK_URL != '' }}" in workflow
    assert "permissions: {}" in workflow
    assert "      id-token: write" in workflow
    assert "secrets." not in workflow
    docs = (root / "docs/setup-ubuntu.md").read_text()
    for setting in ["AUDIENCE", "REPOSITORY", "WORKFLOW_REF", "REF"]:
        assert f"`TICK_OIDC_{setting}`:" in docs


def test_signed_in_step_history_excludes_user_and_model_text():
    from app.agents import orchestrator
    from app.core import scope

    private = "Synthetic Candidate candidate@example.test resume sentence"
    run = {"steps_used": 0, "steps": []}
    with scope.use(scope.Scope(str(uuid.uuid4()), "job_seeker")):
        orchestrator._step(run, "read_resume", private, private, "ok", private)
    assert run["steps_used"] == 1
    step = run["steps"][0]
    assert step["result_summary"] == "Step completed"
    assert step["input_summary"] == step["why_next"] == ""
    assert private not in str(step)
    local = {"steps_used": 0, "steps": []}
    orchestrator._step(local, "read_resume", "3 skills", "3 skills read", "ok", "")
    assert local["steps"][0]["result_summary"] == "3 skills read"
