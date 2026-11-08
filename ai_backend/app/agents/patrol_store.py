import json
from datetime import timedelta

from app.agents import store
from app.ml.catalog import DATA_DIR

PATROL_DIR = DATA_DIR / "agents" / "patrol"
LOCK_ID = "0" * 32


def locked():
    return store.locked(LOCK_ID, PATROL_DIR)


def read(name, default):
    path = PATROL_DIR / name
    return json.loads(path.read_text(encoding="utf-8")) if path.exists() else default


def write(name, data):
    store._write(PATROL_DIR / name, data)


def records():
    rows = []
    for path in (PATROL_DIR / "records").glob("*.json"):
        try:
            rows.append(json.loads(path.read_text(encoding="utf-8")))
        except (ValueError, OSError):
            continue
    return sorted(rows, key=lambda row: row["receipt"]["finished_at"], reverse=True)


def cleanup(now):
    from app.agents.patrol import timestamp

    for row in records():
        if timestamp(row["receipt"]["finished_at"]) < now - timedelta(days=7) or not row.get("findings"):
            (PATROL_DIR / "records" / f"{row['id']}.json").unlink(missing_ok=True)
