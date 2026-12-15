import httpx
import pytest

from app.db import supabase as db


def fake(monkeypatch, status, body):
    transport = httpx.MockTransport(lambda request: httpx.Response(status, json=body))
    monkeypatch.setattr(db, "_client", httpx.Client(base_url="https://x.supabase.co", transport=transport))


def test_missing_file_counts_as_removed(monkeypatch):
    fake(monkeypatch, 400, {"statusCode": "404", "error": "not_found", "message": "Object not found"})
    db.remove("owner/photo.png")


def test_other_refusals_still_raise(monkeypatch):
    fake(monkeypatch, 403, {"message": "Unauthorized"})
    with pytest.raises(db.Refused):
        db.remove("owner/photo.png")
