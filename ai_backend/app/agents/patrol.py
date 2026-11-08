import hashlib
import json
import time
import uuid
from datetime import UTC, datetime, timedelta

from app.agents import activity, patrol_store as storage, store
from app.services import logbook

GRACE = timedelta(minutes=10)
APPROVAL_AGE = timedelta(days=1)
COOLDOWN = timedelta(hours=1)
ERROR_MINIMUM = 3
SIZE_BYTES = 50 * 1024 * 1024
SIZE_COUNT = 1000
DUTIES = {"stuck", "failed", "approval", "candidate", "role_guard", "request_errors", "data_size"}


def timestamp(value):
    parsed = datetime.fromisoformat(value)
    return parsed.replace(tzinfo=UTC) if parsed.tzinfo is None else parsed.astimezone(UTC)


def rules():
    return storage.read("rules.json", {"rules": [], "events": []})


def edit_rule(rule_id, scope, enabled=False, allowed_action_ids=None, expires_at=None, expected_version=0):
    if scope not in DUTIES or allowed_action_ids not in (None, [], ["create_incident"]):
        raise ValueError("Choose a patrol duty and create_incident only.")
    if not rule_id.isascii() or not rule_id.replace("_", "").isalnum() or len(rule_id) > 64:
        raise ValueError("Use a short rule id.")
    expiry = timestamp(expires_at) if expires_at else None
    now = datetime.now(UTC)
    if enabled and (expiry is None or expiry <= now):
        raise ValueError("An enabled rule needs a future expiry.")
    with storage.locked():
        data = rules()
        old = next((r for r in data["rules"] if r["id"] == rule_id), None)
        if old is None and enabled:
            raise ValueError("Create the disabled rule before enabling it.")
        if (old["version"] if old else 0) != expected_version:
            raise ValueError("The rule changed. Reload it first.")
        row = {"id": rule_id, "version": expected_version + 1, "enabled": enabled, "scope": scope,
               "allowed_action_ids": allowed_action_ids or [], "expires_at": expiry.isoformat() if expiry else None,
               "approved_by": "simulated_admin" if enabled else None,
               "approved_at": now.isoformat() if enabled else None}
        data["rules"] = [r for r in data["rules"] if r["id"] != rule_id] + [row]
        data["events"].append({"id": rule_id, "version": row["version"], "event": "edited" if old else "created",
                               "actor": "simulated_admin", "at": now.isoformat()})
        storage.write("rules.json", data)
        return row


def revoke(rule_id):
    with storage.locked():
        data = rules()
        row = next((r for r in data["rules"] if r["id"] == rule_id), None)
        if row is None:
            raise KeyError(rule_id)
        row.update(enabled=False, version=row["version"] + 1)
        data["events"].append({"id": rule_id, "version": row["version"], "event": "revoked",
                               "actor": "simulated_admin", "at": datetime.now(UTC).isoformat()})
        storage.write("rules.json", data)
        return row


def run(now: datetime) -> dict | None:
    """one patrol pass; returns the saved record, or None when nothing was found"""
    started = time.perf_counter()
    with storage.locked():
        try:
            return _scan(timestamp(now.isoformat()), started)
        except Exception:
            status = storage.read("status.json", {})
            status.update(last_error="patrol_failed", duration_ms=round((time.perf_counter() - started) * 1000, 2))
            storage.write("status.json", status)
            raise


def _scan(now, started):
    previous = storage.read("status.json", {})
    checked = {"runs": 0, "requests": 0, "malformed": 0}
    findings = []

    def add(duty, target, version, fact, count=1, source_type="run"):
        findings.append({"duty": duty, "target_id": target, "version": version,
                         "fact": fact, "count": count, "source_type": source_type})

    for path in store.RUNS_DIR.glob("*.json"):
        checked["runs"] += 1
        try:
            row = json.loads(path.read_text(encoding="utf-8"))
            if not store._ID.fullmatch(path.stem):
                raise ValueError()
            version = row["version"]
            if type(version) is not int:
                raise ValueError()
            updated = timestamp(row["updated_at"])
            status = row["status"]
            if status == "running" and now - updated > GRACE:
                add("stuck", path.stem, version, "Suspected stuck: no recent update.")
            if status == "failed" and (not previous.get("last_pass") or updated > timestamp(previous["last_pass"])):
                add("failed", path.stem, version, "Run failed.")
            if row.get("agent") == "recruitment":
                if status == "paused_for_approval" and now - updated > APPROVAL_AGE:
                    add("approval", path.stem, version, "Recruiter approval is overdue.")
                due = row.get("context", {}).get("evidence_request", {}).get("due")
                if row.get("checkpoint", {}).get("waiting_for") == "candidate" and due and timestamp(due) < now:
                    add("candidate", path.stem, version, "Candidate wait is past its deadline.")
            hits = sum(s.get("tool") == "role_guard" and s.get("status") == "blocked" for s in row.get("steps", []))
            if hits:
                add("role_guard", path.stem, version, "Role guard blocked requests.", hits)
        except (ValueError, KeyError, TypeError, AttributeError, OSError):
            checked["malformed"] += 1
    requests = activity.recent()
    checked["requests"] = len(requests)
    errors = []
    for row in requests:
        try:
            if row.get("status") == "failed" and now - GRACE <= timestamp(row["created_at"]) <= now:
                errors.append(row["created_at"])
        except (ValueError, KeyError, TypeError):
            checked["malformed"] += 1
    if len(errors) >= ERROR_MINIMUM:
        add("request_errors", "requests", 0, "Recent requests returned server errors.", len(errors), "requests")
    for name, folder in (("runs", store.RUNS_DIR), ("missions", store.MISSIONS_DIR), ("logbook", logbook.LOGBOOK_DIR)):
        count, size = 0, 0
        for path in folder.rglob("*"):
            if path.is_file():
                try:
                    size += path.stat().st_size
                    count += 1
                except OSError:
                    checked["malformed"] += 1
        checked[name + "_files"] = count
        checked[name + "_bytes"] = size
        if count > SIZE_COUNT or size > SIZE_BYTES:
            add("data_size", name, 0, "Test data exceeds the size threshold.", count, "directory")
    storage.cleanup(now)
    seen = storage.read("dedupe.json", {})
    seen = {key: value for key, value in seen.items() if now - timestamp(value) < COOLDOWN}
    fresh = []
    for finding in findings:
        key = hashlib.sha256(json.dumps([finding[k] for k in ("duty", "target_id", "version")]).encode()).hexdigest()
        if key not in seen:
            fresh.append(finding)
            seen[key] = now.isoformat()
    record = None
    if fresh:
        actions = []
        for finding in fresh:
            for rule in rules()["rules"]:
                if (rule["enabled"] and rule["scope"] == finding["duty"] and
                        "create_incident" in rule["allowed_action_ids"] and rule["expires_at"] and
                        timestamp(rule["expires_at"]) > now):
                    actions.append({"action": "create_incident", "finding": finding, "policy": rule.copy(),
                                    "visibility": "admin_private"})
                    break
        receipt = {"kind": "automatic", "actor": "Admin patrol", "trigger": "scheduled patrol",
                   "started_at": now.isoformat(), "finished_at": (now + timedelta(seconds=time.perf_counter() - started)).isoformat(),
                   "checked": checked, "sources": [{"type": f["source_type"], "id": f["target_id"], "version": f["version"]} for f in fresh],
                   "policy": {k: actions[0]["policy"][k] for k in ("id", "version")} if actions else None, "model_used": False, "next_decision": "Admin review"}
        record = {"id": uuid.uuid4().hex, "findings": fresh, "incidents": actions, "receipt": receipt}
        storage.write(f"records/{record['id']}.json", record)
    if fresh:
        storage.write("dedupe.json", seen)
    storage.write("status.json", {"last_pass": now.isoformat(), "duration_ms": round((time.perf_counter() - started) * 1000, 2),
                                  "checked": checked, "last_error": "malformed_records" if checked["malformed"] else None})
    return record
