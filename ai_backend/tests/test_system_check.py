from types import SimpleNamespace

import httpx
import pytest

from app.db import supabase as db
from app.ml import registry
from app.services import system_check
from tests.test_admin_backend import api, models  # noqa: F401  the shared fake database

SECRET = "sk-test-secret-value"


def settings(**over):
    base = dict(app_name="Test API", app_version="9.9", deepseek_api_key=SECRET,
                deepseek_base_url="https://llm.example.test", jooble_api_key="jooble-secret")
    return SimpleNamespace(**{**base, **over})


@pytest.fixture
def healthy(monkeypatch, models):  # noqa: F811
    monkeypatch.setattr(system_check, "get_settings", settings)
    monkeypatch.setattr(db, "select", lambda *a, **kw: [])
    monkeypatch.setattr(system_check, "find_spec", lambda name: object())
    calls = []

    def get(url, **kw):
        calls.append((url, kw))
        return httpx.Response(200, json={"data": []})

    monkeypatch.setattr(httpx, "get", get)
    return calls


def by_key(rows):
    return {row["key"]: row for row in rows}


def test_all_pass_without_paid_calls_or_keys(api, healthy):  # noqa: F811
    res = api.request("GET", "/admin/system-check", "admin")
    assert res.status_code == 200
    rows = by_key(res.json())
    assert list(rows) == ["api", "database", "model", "deepseek", "jooble", "ocr"]
    assert {r["status"] for r in rows.values()} == {"pass"}
    assert rows["model"]["detail"] == "Linear SVM v2"
    assert {r["tag"] for r in rows.values()} == {"API", "AI"}
    # The check makes one free listing call and exposes no key.
    assert [url for url, _ in healthy] == ["https://llm.example.test/models"]
    assert SECRET not in res.text and "jooble-secret" not in res.text


def test_failures_are_reported_per_row(api, healthy, monkeypatch):  # noqa: F811
    monkeypatch.setattr(system_check, "get_settings", lambda: settings(deepseek_api_key="", jooble_api_key=""))
    monkeypatch.setattr(system_check, "find_spec", lambda name: None)

    def down(*a, **kw):
        raise db.StoreUnavailable("/rest/v1/profiles")

    monkeypatch.setattr(db, "select", down)
    registry.save({"deployed": None, "versions": []})
    rows = by_key(api.request("GET", "/admin/system-check", "admin").json())
    assert rows["api"]["status"] == "pass"
    for key in ("database", "model", "deepseek", "jooble", "ocr"):
        assert rows[key]["status"] == "fail" and rows[key]["error"], key
    assert rows["deepseek"]["error"] == "DEEPSEEK_API_KEY is not set."
    assert healthy == []


def test_deepseek_rejection_and_network_errors_hide_the_key(api, healthy, monkeypatch):  # noqa: F811
    monkeypatch.setattr(httpx, "get", lambda *a, **kw: httpx.Response(401))
    row = by_key(api.request("GET", "/admin/system-check", "admin").json())["deepseek"]
    assert row["status"] == "fail" and row["error"] == "DeepSeek refused the configured key."

    def boom(*a, **kw):
        raise httpx.ConnectError(f"cannot reach with {SECRET}")

    monkeypatch.setattr(httpx, "get", boom)
    res = api.request("GET", "/admin/system-check", "admin")
    assert by_key(res.json())["deepseek"]["status"] == "fail"
    assert SECRET not in res.text


@pytest.mark.parametrize("actor,status", [(None, 401), ("job_seeker", 403), ("recruiter", 403)])
def test_only_admins_may_run_the_check(api, healthy, actor, status):  # noqa: F811
    assert api.request("GET", "/admin/system-check", actor).status_code == status
    assert api.db.calls == [] and healthy == []
