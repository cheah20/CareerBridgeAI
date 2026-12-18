"""Local json store for runs and missions (testing mode)."""

import json
import os
import re
import threading
import uuid
from contextlib import contextmanager
from datetime import UTC, datetime
from pathlib import Path

from app.core import scope
from app.db import seeker_store as remote, recruiter_store
from app.ml.catalog import DATA_DIR

try:
    import fcntl

    def _lock(handle) -> None:
        fcntl.flock(handle, fcntl.LOCK_EX)

    def _unlock(handle) -> None:
        fcntl.flock(handle, fcntl.LOCK_UN)
except ImportError:
    # Windows has no fcntl.
    import msvcrt

    def _lock(handle) -> None:
        msvcrt.locking(handle.fileno(), msvcrt.LK_LOCK, 1)

    def _unlock(handle) -> None:
        handle.seek(0)
        msvcrt.locking(handle.fileno(), msvcrt.LK_UNLCK, 1)

RUNS_DIR = DATA_DIR / "agents" / "runs"
MISSIONS_DIR = DATA_DIR / "agents" / "missions"
_ID = re.compile(r"^[0-9a-f]{32}$")


_remote_locks: dict[str, threading.Lock] = {}


class StaleRun(Exception):
    pass


def now() -> str:
    return datetime.now(UTC).isoformat(timespec="seconds")


def new_run(agent: str, goal: str, owner: str, context: dict) -> dict:
    return {"id": remote.new_id() if scope.current() else uuid.uuid4().hex, "agent": agent, "owner_id": owner, "goal": goal, "status": "running",
            "version": 0, "steps_used": 0, "model_calls": 0, "tokens_used": 0, "started_at": now(), "updated_at": now(), "finished_at": None,
            "steps": [], "context": context, "checkpoint": {"messages": [], "waiting_for": None, "draft": None},
            "reply": None}


def _path(folder: Path, item_id: str) -> Path:
    if not _ID.match(item_id):
        raise KeyError(item_id)
    return folder / f"{item_id}.json"


def _write(path: Path, data: dict) -> None:
    # Write to a temp file and swap it in, so a crash leaves no half file.
    path.parent.mkdir(parents=True, exist_ok=True)
    tmp = path.with_name(f"{path.stem}.{uuid.uuid4().hex}.tmp")
    tmp.write_text(json.dumps(data, ensure_ascii=False, indent=1), encoding="utf-8")
    os.replace(tmp, path)


@contextmanager
def locked(run_id: str, folder: Path | None = None):
    # Allow one request per run at a time.
    if scope.current():
        # The database checks versions, so this lock only orders requests in one process.
        with _remote_locks.setdefault(run_id, threading.Lock()):
            yield
        return
    folder = folder or RUNS_DIR
    folder.mkdir(parents=True, exist_ok=True)
    with open(_path(folder, run_id).with_suffix(".lock"), "w") as handle:
        _lock(handle)
        try:
            yield
        finally:
            _unlock(handle)


def save_run(run: dict, folder: Path | None = None) -> None:
    # Refuse to save over a newer version.
    if scope.current():
        return (recruiter_store if scope.current().role == "recruiter" else remote).save_run(run)
    folder = folder or RUNS_DIR
    on_disk = get_run(run["id"], folder)
    if on_disk is not None and on_disk.get("version", 0) != run.get("version", 0):
        raise StaleRun(run["id"])
    run["version"] = run.get("version", 0) + 1
    run["updated_at"] = now()
    _write(_path(folder, run["id"]), run)


def get_run(run_id: str, folder: Path | None = None) -> dict | None:
    if scope.current():
        return (recruiter_store if scope.current().role == "recruiter" else remote).get_run(run_id)
    try:
        path = _path(folder or RUNS_DIR, run_id)
    except KeyError:
        return None
    return json.loads(path.read_text(encoding="utf-8")) if path.exists() else None


def list_runs(folder: Path | None = None, limit: int = 50) -> list[dict]:
    if scope.current():
        raise RuntimeError("runs are listed per person in supabase")
    folder = folder or RUNS_DIR
    runs = [json.loads(p.read_text(encoding="utf-8")) for p in folder.glob("*.json")] if folder.exists() else []
    runs.sort(key=lambda r: r["started_at"], reverse=True)
    return [{k: r[k] for k in ("id", "agent", "goal", "status", "steps_used", "started_at", "updated_at")} for r in runs[:limit]]


def save_mission(mission: dict, folder: Path | None = None) -> None:
    if scope.current():
        raise RuntimeError("missions are saved by the database")
    _write(_path(folder or MISSIONS_DIR, mission["id"]), mission)


def get_mission(mission_id: str, folder: Path | None = None) -> dict | None:
    if scope.current():
        return remote.get_mission(mission_id)
    try:
        path = _path(folder or MISSIONS_DIR, mission_id)
    except KeyError:
        return None
    return json.loads(path.read_text(encoding="utf-8")) if path.exists() else None
