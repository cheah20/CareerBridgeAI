import secrets
from io import BytesIO

import httpx
import pytest
from docx import Document

from app.cli import seed_demo
from app.db import supabase as db


@pytest.fixture
def demo_env(monkeypatch):
    for key, value in {"SUPABASE_URL": "http://127.0.0.1:54321",
                       "DEMO_SUPABASE_URL": "http://127.0.0.1:54321", "DEMO_ENVIRONMENT": "local-demo",
                       "SUPABASE_SECRET_KEY": secrets.token_urlsafe(),
                       "SUPABASE_PUBLISHABLE_KEY": secrets.token_urlsafe()}.items():
        monkeypatch.setenv(key, value)
    for role in ("SEEKER", "RECRUITER", "ADMIN"):
        monkeypatch.setenv("DEMO_" + role + "_PASSWORD", secrets.token_urlsafe())
    monkeypatch.setattr(db, "_client", None)
    monkeypatch.setattr(db, "get_settings", db.get_settings)


@pytest.mark.parametrize("field", ["DEMO_ENVIRONMENT", "DEMO_SUPABASE_URL", "SUPABASE_SECRET_KEY",
    "SUPABASE_PUBLISHABLE_KEY", "DEMO_SEEKER_PASSWORD", "DEMO_RECRUITER_PASSWORD", "DEMO_ADMIN_PASSWORD"])
def test_refuses_before_http(demo_env, monkeypatch, field):
    monkeypatch.setenv(field, "")
    monkeypatch.setattr(db, "_send", lambda *a, **k: pytest.fail("HTTP attempted"))
    with pytest.raises(ValueError):
        seed_demo.seed()


def test_remote_target_refused(demo_env, monkeypatch):
    for key in ("SUPABASE_URL", "DEMO_SUPABASE_URL"):
        monkeypatch.setenv(key, "https://remote.example.test")
    with pytest.raises(ValueError):
        seed_demo.validate()


def test_seed_http_payloads(demo_env, monkeypatch, capsys):
    calls = []
    users = iter(("seeker-id", "recruiter-id", "admin-id"))

    def send(method, path, **kw):
        calls.append((method, path, kw))
        if path == "/auth/v1/admin/users":
            result = {"id": next(users)}
        elif path == "/rest/v1/companies":
            result = [{"id": "company-id"}]
        elif path == "/rest/v1/rpc/reserve_resume":
            assert kw["json"]["actor"] == "seeker-id"
            result = {"id": "resume-id", "storage_path": "seeker-id/resume-id.docx"}
        elif path.startswith("/storage/"):
            doc = Document(BytesIO(kw["content"]))
            assert "Fictional resume" in " ".join(p.text for p in doc.paragraphs)
            result = {}
        else:
            result = []
        return httpx.Response(200, json=result)

    monkeypatch.setattr(db, "_send", send)
    seed_demo.seed()
    auth = [kw["json"] for _, path, kw in calls if path == "/auth/v1/admin/users"]
    assert [row["email"] for row in auth] == [role + "@example.test" for role in ("seeker", "recruiter", "admin")]
    jobs = [kw["json"] for _, path, kw in calls if path == "/rest/v1/jobs"]
    assert jobs[0]["status"] == "draft"
    assert jobs[0]["company_id"] == "company-id"
    assert calls[-1][1] == "/rest/v1/rpc/complete_resume_upload"
    assert not any("applications" in path for _, path, _ in calls)
    assert capsys.readouterr().out == ""


def test_confirmation_required(monkeypatch):
    monkeypatch.setattr("sys.argv", ["seed_demo"])
    monkeypatch.setattr(seed_demo, "seed", lambda: pytest.fail("seed invoked"))
    with pytest.raises(SystemExit) as error:
        seed_demo.main()
    assert error.value.code == 2


def test_failure_does_not_print_exception(monkeypatch, capsys):
    def fail():
        raise RuntimeError("private payload")
    monkeypatch.setattr(seed_demo, "seed", fail)
    monkeypatch.setattr("sys.argv", ["seed_demo", "--confirm-demo"])
    assert seed_demo.main() == 1
    assert "private payload" not in capsys.readouterr().out
