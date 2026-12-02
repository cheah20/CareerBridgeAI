from uuid import uuid4

import httpx
import pytest
from fastapi import HTTPException

from app.api import admin
from app.db import supabase as db
from app.ml import registry
from app.schemas.user import CurrentUser, UserRole


@pytest.mark.parametrize("role", list(UserRole))
@pytest.mark.parametrize("requested", [False, True])
def test_account_status_selects_only_the_callers_deletion_flag(monkeypatch, role, requested):
    owner, other = uuid4(), uuid4()
    rows = {
        str(owner): {"deletion_requested_at": "2026-11-21" if requested else None},
        str(other): {"deletion_requested_at": None if requested else "2026-11-20"},
    }
    calls = []

    def send(method, path, **kwargs):
        calls.append((method, path, kwargs))
        assert method == "GET" and path == "/rest/v1/profiles"
        assert kwargs["params"] == {
            "id": "eq." + str(owner), "select": "deletion_requested_at", "limit": "1"
        }
        selected = rows[kwargs["params"]["id"][3:]]
        return httpx.Response(200, json=[selected])

    monkeypatch.setattr(db, "_send", send)
    user = CurrentUser(id=owner, email=None, role=role, account_status="active", access_token="")
    assert admin.deletion_status(user) == {"requested": requested}
    assert len(calls) == 1


def test_missing_account_does_not_invent_a_deletion_status(monkeypatch):
    monkeypatch.setattr(db, "_send", lambda *args, **kwargs: httpx.Response(200, json=[]))
    user = CurrentUser(id=uuid4(), email=None, role=UserRole.JOB_SEEKER, account_status="active", access_token="")
    with pytest.raises(HTTPException) as error:
        admin.deletion_status(user)
    assert error.value.status_code == 404


def test_dataset_summary_uses_recorded_split_and_update_without_guessing():
    result = registry.summary({"deployed": "v2", "versions": [
        {"version": "v1", "status": "previous", "dataset": {"name": "Fictional examples", "updated_at": "2026-11-10"},
         "dataset_size": {"train": 30, "test": 10}},
        {"version": "v2", "status": "deployed"},
    ]})
    first, second = result["versions"]
    assert first["dataset_size"] == 40
    assert first["dataset_split"] == "Train: 30; Test: 10"
    assert first["dataset_updated_at"] == "2026-11-10"
    assert second["dataset_size"] is None
    assert second["dataset_split"] is None
    assert second["dataset_updated_at"] is None
    assert second["metrics"] == {}
