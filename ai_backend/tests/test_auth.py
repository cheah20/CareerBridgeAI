import tomllib
import uuid
from pathlib import Path
from typing import Annotated

import pytest
from fastapi import Depends, FastAPI
from fastapi.testclient import TestClient

from app.core.config import get_settings
from app.core.errors import register_error_handlers
from app.core.security import require_role
from app.db import supabase as db
from app.schemas.user import CurrentUser, UserRole
from tests.conftest import make_token


def auth_header(token: str) -> dict:
    return {"Authorization": f"Bearer {token}"}


# /me: authentication

def test_me_without_token_is_401(client, profiles):
    response = client.get("/me")

    assert response.status_code == 401
    assert response.json()["error"]["code"] == "unauthorized"
    assert response.headers["WWW-Authenticate"] == "Bearer"


def test_me_with_garbage_token_is_401(client, profiles):
    response = client.get("/me", headers=auth_header("not-a-jwt"))

    assert response.status_code == 401


@pytest.mark.parametrize(
    "token_options",
    [
        {"expires_in": -60},                          # expired
        {"audience": "anon"},                         # wrong audience
        {"issuer": "https://evil.example/auth/v1"},   # wrong issuer
        {"signed_by_other_key": True},                # forged signature
    ],
)
def test_me_rejects_invalid_tokens(client, profiles, token_options):
    user_id = uuid.uuid4()
    profiles[user_id] = {"role": "job_seeker", "account_status": "active"}

    response = client.get("/me", headers=auth_header(make_token(user_id, **token_options)))

    assert response.status_code == 401


def test_expired_token_asks_to_log_in_again(client, profiles):
    response = client.get("/me", headers=auth_header(make_token(uuid.uuid4(), expires_in=-60)))

    assert "log in again" in response.json()["error"]["message"]


def test_me_returns_role_from_profile(client, profiles):
    user_id = uuid.uuid4()
    profiles[user_id] = {"role": "recruiter", "account_status": "active"}

    response = client.get("/me", headers=auth_header(make_token(user_id)))

    assert response.status_code == 200
    assert response.json() == {
        "id": str(user_id), "email": "user@example.test", "role": "recruiter",
        "is_super_admin": False, "admin_state": "active",
        "full_name": None, "notification_email": None,
    }


def test_me_reports_the_super_admin_flag_and_pending_state(client, profiles):
    user_id = uuid.uuid4()
    profiles[user_id] = {"role": "admin", "account_status": "active", "is_super_admin": True,
                         "admin_state": "pending", "full_name": "New Admin",
                         "notification_email": "notice@example.test",
                         "temp_password_expires_at": "2099-01-01T00:00:00+00:00"}

    response = client.get("/me", headers=auth_header(make_token(user_id)))

    assert response.status_code == 200
    body = response.json()
    assert body["role"] == "admin" and body["is_super_admin"] is True
    assert body["admin_state"] == "pending" and body["full_name"] == "New Admin"
    assert body["notification_email"] == "notice@example.test"


def test_expired_admin_invitation_is_locked_before_the_request(client, profiles, monkeypatch):
    user_id = uuid.uuid4()
    profiles[user_id] = {"role": "admin", "account_status": "active", "is_super_admin": False,
                         "admin_state": "pending", "temp_password_expires_at": "2020-01-01T00:00:00+00:00"}
    calls = []
    monkeypatch.setattr(db, "rpc", lambda name, **args: calls.append((name, args)) or {"locked": True})

    response = client.get("/me", headers=auth_header(make_token(user_id)))

    assert response.status_code == 403
    assert calls == [("expire_admin_account", {"actor": str(user_id)})]


def test_pending_admin_cannot_use_an_admin_route(admin_only_client, profiles):
    user_id = uuid.uuid4()
    profiles[user_id] = {"role": "admin", "account_status": "active", "admin_state": "pending"}

    response = admin_only_client.get("/admin-only", headers=auth_header(make_token(user_id)))

    assert response.status_code == 403


def test_locked_admin_is_refused_like_any_inactive_account(client, profiles):
    user_id = uuid.uuid4()
    profiles[user_id] = {"role": "admin", "account_status": "locked"}

    response = client.get("/me", headers=auth_header(make_token(user_id)))

    assert response.status_code == 403


def test_me_without_profile_is_401(client, profiles):
    response = client.get("/me", headers=auth_header(make_token(uuid.uuid4())))

    assert response.status_code == 401


def test_inactive_account_is_403(client, profiles):
    user_id = uuid.uuid4()
    profiles[user_id] = {"role": "job_seeker", "account_status": "pending_deletion"}

    response = client.get("/me", headers=auth_header(make_token(user_id)))

    assert response.status_code == 403


def test_personal_routes_outside_protected_prefixes_are_not_cached(client, profiles, monkeypatch):
    user_id = uuid.uuid4()
    profiles[user_id] = {"role": "job_seeker", "account_status": "active"}
    monkeypatch.setattr(db, "select", lambda *args, **kw: [])
    monkeypatch.setattr(db, "one", lambda *args, **kw: {"deletion_requested_at": None})
    monkeypatch.setattr("app.core.trace.activity.record", lambda *args, **kw: None)

    for path in ("/me", "/bug-reports", "/account/deletion-request"):
        response = client.get(path, headers=auth_header(make_token(user_id)))
        assert response.status_code == 200
        assert response.headers["cache-control"] == "no-store"


def test_cors_preflight_allows_only_used_methods(client):
    origin = get_settings().cors_origins[0]
    preflight = {"Origin": origin, "Access-Control-Request-Method": "GET"}
    allowed = client.options("/me", headers=preflight)

    assert allowed.status_code == 200
    assert "GET" in allowed.headers["access-control-allow-methods"]

    refused = client.options("/me", headers={**preflight, "Access-Control-Request-Method": "TRACE"})
    assert refused.status_code == 400
    assert "TRACE" not in refused.headers.get("access-control-allow-methods", "")


# require_role: authorization

@pytest.fixture
def admin_only_client():
    """A tiny app with one admin-only route, to test require_role in isolation."""
    test_app = FastAPI()
    register_error_handlers(test_app)

    @test_app.get("/admin-only")
    def admin_only(user: Annotated[CurrentUser, Depends(require_role(UserRole.ADMIN))]):
        return {"ok": True}

    return TestClient(test_app)


@pytest.mark.parametrize(
    ("role", "expected_status"),
    [("admin", 200), ("recruiter", 403), ("job_seeker", 403)],
)
def test_require_role(admin_only_client, profiles, role, expected_status):
    user_id = uuid.uuid4()
    profiles[user_id] = {"role": role, "account_status": "active"}

    response = admin_only_client.get("/admin-only", headers=auth_header(make_token(user_id)))

    assert response.status_code == expected_status


def test_supabase_password_settings():
    root = Path(__file__).resolve().parents[2]
    config = tomllib.loads((root / "supabase/config.toml").read_text())

    assert config["auth"]["minimum_password_length"] >= 8
    assert config["auth"]["email"]["secure_password_change"] is True
    assert config["auth"]["email"]["otp_expiry"] == 600
