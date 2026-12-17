"""Route matrix and admin-account lifecycle for the super-admin boundary."""

from datetime import UTC, datetime, timedelta
from types import SimpleNamespace
from uuid import UUID, uuid4

import httpx
import pytest
from fastapi import FastAPI, HTTPException
from fastapi.testclient import TestClient

from app.api import admin
from app.core.errors import register_error_handlers
from app.core.security import get_current_user
from app.db import supabase as db
from app.schemas.user import CurrentUser, UserRole


def uid():
    return str(uuid4())


class World:
    def __init__(self):
        self.ids = {name: uid() for name in
                    ("seeker", "recruiter", "admin", "super", "pending", "locked")}
        self.users = {
            self.ids["seeker"]: self._user("job_seeker"),
            self.ids["recruiter"]: self._user("recruiter"),
            self.ids["admin"]: self._user("admin"),
            self.ids["super"]: self._user("admin", super_admin=True),
            self.ids["pending"]: self._user("admin", admin_state="pending",
                                            expires_at=(datetime.now(UTC) + timedelta(days=7)).isoformat()),
            self.ids["locked"]: self._user("admin", admin_state="locked", account_status="locked"),
        }
        self.current = None
        self.calls = []
        self.audit = []
        self.passwords = {}
        self.onboarded = []

    @staticmethod
    def _user(role, super_admin=False, admin_state="active", account_status="active", expires_at=None):
        return {"role": role, "account_status": account_status, "is_super_admin": super_admin,
                "admin_state": admin_state, "temp_password_expires_at": expires_at,
                "full_name": "Synthetic Person", "email": f"{uid()}@example.test",
                "notification_email": "notices@example.test", "deletion_requested_at": None}

    def model(self, key):
        row = self.users[key]
        return CurrentUser(id=UUID(key), email=row["email"], role=UserRole(row["role"]),
                           account_status=row["account_status"], access_token="",
                           is_super_admin=row["is_super_admin"], admin_state=row["admin_state"],
                           full_name=row["full_name"], notification_email=row["notification_email"])

    def admin(self, actor):
        row = self.users[actor]
        if row["role"] != "admin" or row["account_status"] != "active":
            raise db.Refused("actor_refused")

    def super_admin(self, actor):
        row = self.users[actor]
        if row["role"] != "admin" or row["account_status"] != "active" or not row["is_super_admin"]:
            raise db.Refused("admin_required")

    def rpc(self, name, args):
        actor = args.get("actor")
        if name == "admin_read":
            self.admin(actor)
            view = args["view_name"]
            if view in ("rules", "audit"):
                self.super_admin(actor)
                return []
            if view == "stats":
                return {"users": 6, "active_users": 5, "job_seekers": 1, "recruiters": 1,
                        "admins": 4, "applications": 0, "applications_by_status": {},
                        "agent_runs": 0, "errors": 0}
            if view == "reviews":
                return {"companies": [], "jobs": [], "incidents": []}
            return []
        if name == "search_admin_users":
            self.admin(actor)
            return [{"id": key, "role": row["role"], "account_status": row["account_status"]}
                    for key, row in self.users.items()
                    if (args["selected_role"] is None or row["role"] == args["selected_role"])
                    and (self.users[actor]["is_super_admin"] or row["role"] != "admin")]
        if name == "admin_change_user":
            self.admin(actor)
            target, action = args["target"], args["action"]
            if target == actor:
                raise db.Refused("self_change_refused")
            row = self.users[target]
            if row["role"] == "admin" and not self.users[actor]["is_super_admin"]:
                raise db.Refused("admin_required")
            if action == "disable":
                if row["role"] == "admin" and row["is_super_admin"] and sum(
                        user["is_super_admin"] and user["account_status"] == "active"
                        for user in self.users.values()) <= 1:
                    raise db.Refused("last_super_admin")
                row["account_status"] = "disabled"
            elif action == "enable":
                row["account_status"] = "active"
            elif action == "role":
                if not self.users[actor]["is_super_admin"]:
                    raise db.Refused("admin_required")
                if args["new_role"] == "admin":
                    raise db.Refused("invalid_user_change")
                row.update(role=args["new_role"], is_super_admin=False, admin_state="active",
                           temp_password_expires_at=None)
            else:
                raise db.Refused("invalid_user_change")
            self.audit.append((actor, target, action))
            return {"id": target, "saved": True}
        if name == "request_account_deletion":
            self.admin(actor)
            if not args["cancel"] and self.users[actor]["is_super_admin"] and sum(
                    user["is_super_admin"] and user["account_status"] == "active"
                    for user in self.users.values()) <= 1:
                raise db.Refused("last_super_admin")
            self.audit.append((actor, actor, "deletion"))
            return {"requested": not args["cancel"], "stored_data_deleted": False}
        if name == "list_admin_accounts":
            self.super_admin(actor)
            return [{"id": key, "role": row["role"], "admin_state": row["admin_state"]}
                    for key, row in self.users.items() if row["role"] == "admin"]
        if name == "provision_admin":
            self.super_admin(actor)
            row = self.users[args["target"]]
            if row["role"] == "admin":
                raise db.Refused("already_admin")
            row.update(role="admin", is_super_admin=False, admin_state="pending",
                       temp_password_expires_at=args["expires_at"],
                       notification_email=args["notification_email"], full_name=args["full_name"])
            self.audit.append((actor, args["target"], "admin_created"))
            return {"id": args["target"], "admin_state": "pending", "expires_at": args["expires_at"]}
        if name == "reset_admin_account":
            self.super_admin(actor)
            row = self.users[args["target"]]
            if row["role"] != "admin":
                raise db.Refused("user_missing")
            if args["action"] == "unlock" and row["admin_state"] != "locked":
                raise db.Refused("not_locked")
            row.update(account_status="active", admin_state="pending",
                       temp_password_expires_at=args["expires_at"])
            self.audit.append((actor, args["target"], args["action"]))
            return {"id": args["target"], "admin_state": "pending", "expires_at": args["expires_at"]}
        if name == "complete_admin_onboarding":
            row = self.users[actor]
            if row["role"] != "admin" or row["account_status"] != "active":
                raise db.Refused("actor_refused")
            if row["admin_state"] != "pending":
                raise db.Refused("already_onboarded")
            expiry = datetime.fromisoformat(row["temp_password_expires_at"])
            if expiry <= datetime.now(UTC):
                row.update(account_status="locked", admin_state="locked")
                self.audit.append((None, actor, "admin_locked"))
                return {"locked": True, "error": "onboarding_expired"}
            row.update(full_name=args["full_name"], notification_email=args["notification_email"],
                       admin_state="active", temp_password_expires_at=None)
            self.onboarded.append((actor, args["full_name"], args["notification_email"]))
            self.audit.append((actor, actor, "admin_onboarded"))
            return {"id": actor, "admin_state": "active"}
        if name == "expire_admin_account":
            row = self.users[actor]
            if row["role"] == "admin" and row["account_status"] == "active" and row["admin_state"] == "pending":
                expiry = datetime.fromisoformat(row["temp_password_expires_at"])
                if expiry <= datetime.now(UTC):
                    row.update(account_status="locked", admin_state="locked")
                    self.audit.append((None, actor, "admin_locked"))
                    return {"locked": True}
            return {"locked": False}
        if name == "read_admin_agent_traces":
            self.super_admin(actor)
            return []
        if name == "helper_oversight":
            self.super_admin(actor)
            return {"queued": {}, "usage": {"available": False}}
        raise AssertionError(name)

    def send(self, method, path, **kwargs):
        self.calls.append((method, path, kwargs))
        if path.startswith("/rest/v1/rpc/"):
            return httpx.Response(200, json=self.rpc(path.rsplit("/", 1)[1], kwargs["json"]))
        if path == "/rest/v1/profiles":
            params = kwargs["params"]
            key = params["id"][3:]
            row = self.users.get(key)
            if row is None:
                return httpx.Response(200, json=[])
            selected = {name: row.get(name) for name in params["select"].split(",")}
            return httpx.Response(200, json=[selected])
        if path == "/rest/v1/notifications":
            return httpx.Response(200, json=[])
        if path == "/auth/v1/admin/users" and method == "POST":
            body = kwargs["json"]
            key = uid()
            self.users[key] = self._user("job_seeker")
            self.users[key]["email"] = body["email"]
            self.passwords[key] = body["password"]
            return httpx.Response(200, json={"id": key, "email": body["email"]})
        if path.startswith("/auth/v1/admin/users/") and method == "PUT":
            key = path.rsplit("/", 1)[1]
            self.passwords[key] = kwargs["json"]["password"]
            return httpx.Response(200, json={"id": key})
        if path.startswith("/auth/v1/admin/users/") and method == "DELETE":
            self.users.pop(path.rsplit("/", 1)[1], None)
            return httpx.Response(200, json={})
        raise AssertionError(path)


@pytest.fixture
def api(monkeypatch):
    world = World()
    monkeypatch.setattr(db, "_send", world.send)
    monkeypatch.setattr(admin.admin_patrol, "status", lambda: {"last_pass": None})
    monkeypatch.setattr(admin.admin_alerts, "list_alerts", lambda: [])
    monkeypatch.setattr(admin.registry, "summary", lambda: {"deployed": None, "versions": []})
    application = FastAPI()
    application.include_router(admin.router)
    register_error_handlers(application)

    def current_user():
        if world.current is None:
            raise HTTPException(401, "Login required.")
        if world.users[world.current]["account_status"] != "active":
            raise HTTPException(403, "This account is not active.")
        return world.model(world.current)

    application.dependency_overrides[get_current_user] = current_user
    with TestClient(application) as client:
        def request(method, path, actor="super", **kwargs):
            world.current = world.ids.get(actor, actor)
            return client.request(method, path, **kwargs)
        yield SimpleNamespace(request=request, world=world)


SUPER_ONLY = [
    ("GET", "/admin/models", None),
    ("GET", "/admin/patrol", None),
    ("GET", "/admin/agent-traces", None),
    ("GET", "/admin/standing-rules", None),
    ("GET", "/admin/alerts", None),
    ("GET", "/admin/audit", None),
    ("GET", "/admin/admin-accounts", None),
    ("GET", "/admin/deletion-requests", None),
    ("GET", "/admin/helper-oversight", None),
]


@pytest.mark.parametrize("method,path,body", SUPER_ONLY)
@pytest.mark.parametrize("actor,status", [
    (None, 401), ("seeker", 403), ("recruiter", 403), ("admin", 403),
    ("super", 200), ("pending", 403), ("locked", 403),
])
def test_super_routes_refuse_everyone_else(api, method, path, body, actor, status):
    kwargs = {"json": body} if body is not None else {}
    assert api.request(method, path, actor, **kwargs).status_code == status


ADMIN_ROUTES = [
    ("GET", "/admin/dashboard", None),
    ("GET", "/admin/reviews", None),
    ("GET", "/admin/bug-reports", None),
    ("GET", "/admin/notifications", None),
]


@pytest.mark.parametrize("method,path,body", ADMIN_ROUTES)
@pytest.mark.parametrize("actor,status", [
    (None, 401), ("seeker", 403), ("recruiter", 403), ("admin", 200),
    ("super", 200), ("pending", 403), ("locked", 403),
])
def test_admin_routes_keep_regular_admins(api, method, path, body, actor, status):
    kwargs = {"json": body} if body is not None else {}
    assert api.request(method, path, actor, **kwargs).status_code == status


def test_dashboard_technical_counters_are_super_only(api):
    plain = api.request("GET", "/admin/dashboard", "admin").json()
    assert not {"agent_runs", "errors", "ai_usage"} & plain.keys()
    assert plain["users"] == 6 and "applications_by_status" in plain
    full = api.request("GET", "/admin/dashboard", "super").json()
    assert {"agent_runs", "errors", "ai_usage"} <= full.keys()


@pytest.mark.parametrize("actor,status", [
    (None, 401), ("seeker", 403), ("recruiter", 403), ("admin", 403),
    ("super", 403), ("locked", 403), ("pending", 200),
])
def test_onboarding_is_only_for_the_pending_admin(api, actor, status):
    response = api.request("POST", "/admin/onboarding", actor, json={
        "full_name": "New Admin", "notification_email": "notices@example.test",
        "new_password": "NewPassword1"})
    assert response.status_code == status


@pytest.mark.parametrize("password", ["short", "é" * 40])
def test_onboarding_rejects_weak_or_long_passwords(api, password):
    response = api.request("POST", "/admin/onboarding", "pending", json={
        "full_name": "New Admin", "notification_email": "notices@example.test",
        "new_password": password})
    assert response.status_code == 422
    assert api.world.users[api.world.ids["pending"]]["admin_state"] == "pending"


@pytest.mark.parametrize("actor,status", [
    (None, 401), ("seeker", 403), ("pending", 403), ("locked", 403), ("admin", 200), ("super", 200),
])
def test_any_active_admin_can_suspend_a_seeker(api, actor, status):
    response = api.request("POST", f"/admin/users/{api.world.ids['seeker']}/change", actor,
                           json={"action": "disable"})
    assert response.status_code == status
    assert api.world.users[api.world.ids["seeker"]]["account_status"] == (
        "disabled" if status == 200 else "active")


@pytest.mark.parametrize("actor,status", [("admin", 200), ("super", 200), ("pending", 403)])
def test_admins_can_list_users(api, actor, status):
    assert api.request("GET", "/admin/users", actor).status_code == status


def test_plain_admin_cannot_change_roles_or_touch_admin_accounts(api):
    seeker = api.world.users[api.world.ids["seeker"]]
    role = api.request("POST", f"/admin/users/{uid()}/change", "admin",
                       json={"action": "role", "role": "recruiter"})
    assert role.status_code == 403
    assert api.world.calls == []
    assert api.request("POST", f"/admin/users/{api.world.ids['pending']}/change", "admin",
                       json={"action": "disable"}).status_code == 403
    assert api.world.users[api.world.ids["pending"]]["account_status"] == "active"
    assert seeker["role"] == "job_seeker"


def test_super_admin_changes_roles_and_never_its_own(api):
    target = api.world.ids["seeker"]
    assert api.request("POST", f"/admin/users/{target}/change", "super",
                       json={"action": "role", "role": "recruiter"}).status_code == 200
    assert api.world.users[target]["role"] == "recruiter"
    assert api.request("POST", f"/admin/users/{target}/change", "super",
                       json={"action": "role", "role": "job_seeker"}).status_code == 200
    assert api.request("POST", f"/admin/users/{api.world.ids['super']}/change", "super",
                       json={"action": "role", "role": "recruiter"}).status_code == 403


def test_admin_account_lifecycle(api):
    created = api.request("POST", "/admin/admin-accounts", "super",
                          json={"email": "new.admin@example.test", "full_name": "New Admin"})
    assert created.status_code == 200
    body = created.json()
    assert body["admin_state"] == "pending" and len(body["temporary_password"]) >= 16
    expiry = datetime.fromisoformat(body["expires_at"])
    assert timedelta(days=6) < expiry - datetime.now(UTC) <= timedelta(days=7)
    target = body["id"]
    assert api.world.users[target]["admin_state"] == "pending"
    assert api.world.passwords[target] == body["temporary_password"]

    assert api.request("GET", "/admin/dashboard", target).status_code == 403
    done = api.request("POST", "/admin/onboarding", target,
                       json={"full_name": "New Admin", "notification_email": "notices@example.test",
                             "new_password": "ChosenPassword1"})
    assert done.status_code == 200 and done.json()["admin_state"] == "active"
    assert api.world.onboarded[-1] == (target, "New Admin", "notices@example.test")
    assert api.world.passwords[target] == "ChosenPassword1"
    assert api.request("GET", "/admin/dashboard", target).status_code == 200

    reset = api.request("POST", f"/admin/admin-accounts/{target}/reset", "super")
    assert reset.status_code == 200 and reset.json()["temporary_password"]
    assert api.world.users[target]["admin_state"] == "pending"
    assert api.world.audit[-1] == (api.world.ids["super"], target, "reset")


def test_only_super_admin_can_create_reset_or_unlock(api):
    for actor in ("admin", "seeker", "pending"):
        assert api.request("POST", "/admin/admin-accounts", actor,
                           json={"email": "blocked@example.test", "full_name": "Blocked"}).status_code == 403
        assert api.request("POST", f"/admin/admin-accounts/{uid()}/reset", actor).status_code == 403
        assert api.request("POST", f"/admin/admin-accounts/{uid()}/unlock", actor).status_code == 403
    locked = api.world.ids["locked"]
    assert api.request("POST", f"/admin/admin-accounts/{locked}/reset", "super").status_code == 200
    api.world.users[locked].update(admin_state="locked", account_status="locked")
    unlocked = api.request("POST", f"/admin/admin-accounts/{locked}/unlock", "super")
    assert unlocked.status_code == 200 and api.world.users[locked]["admin_state"] == "pending"
    api.world.users[locked].update(admin_state="active", account_status="active")
    assert api.request("POST", f"/admin/admin-accounts/{locked}/unlock", "super").status_code == 409


def test_expired_invitation_locks_the_admin(api):
    target = api.world.ids["pending"]
    api.world.users[target]["temp_password_expires_at"] = "2020-01-01T00:00:00+00:00"
    blocked = api.request("POST", "/admin/onboarding", target,
                          json={"full_name": "New Admin", "notification_email": "notices@example.test",
                                "new_password": "ChosenPassword1"})
    assert blocked.status_code == 403
    assert api.world.users[target]["admin_state"] == "locked"
    assert api.world.users[target]["account_status"] == "locked"
    assert "admin_locked" in [event for _, _, event in api.world.audit]


def test_last_super_admin_cannot_request_deletion(api):
    assert api.request("POST", "/account/deletion-request", api.world.ids["super"]).status_code == 409
