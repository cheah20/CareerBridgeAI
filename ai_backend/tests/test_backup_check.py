import json

import httpx
import pytest

from app.cli import backup_check
from app.db import supabase as db


def test_counts_use_backend_rpc_without_row_contents(monkeypatch, capsys):
    counts = {"tables": {"public.profiles": 3, "public.applications": 0}, "storage_objects": {"resumes": 2}}
    calls = []

    def send(method, path, **kwargs):
        calls.append((method, path, kwargs))
        assert (method, path) == ("POST", "/rest/v1/rpc/backup_counts")
        assert kwargs == {"json": {}}
        return httpx.Response(200, json=counts)

    monkeypatch.setattr(db, "_send", send)
    assert backup_check.main() == 0
    assert json.loads(capsys.readouterr().out) == counts
    assert len(calls) == 1


@pytest.mark.parametrize("error", [db.StoreUnavailable("unavailable"), db.Refused("refused")])
def test_failed_counts_cannot_look_like_empty_backup(monkeypatch, capsys, error):
    def send(*args, **kwargs):
        raise error

    monkeypatch.setattr(db, "_send", send)
    assert backup_check.main() == 1
    output = capsys.readouterr()
    assert output.out == ""
    assert output.err == "Backup comparison unavailable.\n"
