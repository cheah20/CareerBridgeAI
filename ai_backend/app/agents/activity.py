"""local activity for the brain view."""

import json
import threading
import uuid
from datetime import UTC, datetime

from app.ml.catalog import DATA_DIR

ACTIVITY_FILE = DATA_DIR / "agents" / "activity.jsonl"
_LOCK = threading.Lock()


def record(interface_id, function, status, summary, request_id=None, ms=None, flow_id=None):
    # Skip the brain page's own polling calls.
    if function in {"/testing/agents/trail", "/testing/agents/patrol/inbox", "/admin/brain", "/brain"}:
        return
    try:
        row = {"id": uuid.uuid4().hex[:16], "created_at": datetime.now(UTC).isoformat(),
               "interface_id": interface_id, "tool": function, "status": status, "result_summary": summary,
               "request_id": request_id, "ms": ms, "flow_id": flow_id}
        with _LOCK:
            ACTIVITY_FILE.parent.mkdir(parents=True, exist_ok=True)
            with ACTIVITY_FILE.open("a", encoding="utf-8") as file:
                file.write(json.dumps(row) + "\n")
            lines = ACTIVITY_FILE.read_text(encoding="utf-8").splitlines()
            if len(lines) > 500:
                ACTIVITY_FILE.write_text("\n".join(lines[-500:]) + "\n", encoding="utf-8")
    except Exception:
        pass


def recent():
    try:
        with _LOCK:
            return [json.loads(line) for line in ACTIVITY_FILE.read_text(encoding="utf-8").splitlines()]
    except Exception:
        return []
