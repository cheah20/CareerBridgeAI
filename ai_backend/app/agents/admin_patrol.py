import threading
from datetime import UTC, datetime, timedelta
from uuid import uuid4

from app.db import supabase as db

_lock = threading.Lock()
_session = uuid4().hex
_last = None


def status():
    return {"session": _session, "disposable": True, "message": "Findings reset when the server restarts.",
            "last_pass": _last}


def run():
    global _last
    # 1. Skip if another pass is running
    if not _lock.acquire(blocking=False):
        return status()
    try:
        now = datetime.now(UTC)
        cutoff = (now - timedelta(minutes=10)).isoformat()
        findings = []
        # 2. Find failed, stuck and waiting runs
        for state, duty in (("failed", "failed"), ("running", "stuck"), ("paused_for_approval", "approval")):
            filters = {}
            if duty in ("stuck", "approval"):
                age = timedelta(days=1) if duty == "approval" else timedelta(minutes=10)
                filters["updated_at"] = f"lt.{(now - age).isoformat()}"
            rows = db.select("agent_runs", select="id,version", status=db.eq(state),
                             order="updated_at,id", limit="100", **filters)
            findings.extend({"source": r["id"], "version": r["version"], "duty": duty} for r in rows)
        # 3. Find late tasks and recent request errors
        tasks = db.select("agent_tasks", select="id,attempts", state="in.(pending,running)", next_at=f"lt.{(now - timedelta(minutes=45)).isoformat()}",
                          order="next_at,id", limit="100")
        findings.extend({"source": r["id"], "version": r["attempts"], "duty": "prep_late"} for r in tasks)
        errors = db.select("admin_audit_events", select="id", event="eq.request_failed",
                           created_at=f"gte.{cutoff}", order="created_at,id", limit="100")
        findings.extend({"source": r["id"], "version": 1, "duty": "request_errors"} for r in errors)
        # 4. Load the admin's standing rules
        rules = db.select("admin_standing_rules", select="id,version,scope,allowed_action_ids", enabled="eq.true",
                          expires_at=f"gt.{now.isoformat()}", order="id", limit="100")
        applied = 0
        needs_rule = 0
        check_duties = set()
        # 5. Open incidents only where a rule allows it
        for finding in findings:
            permitted = False
            for rule in rules:
                if rule["scope"] == finding["duty"] and "create_incident" in rule["allowed_action_ids"]:
                    permitted = True
                    if db.rpc("apply_admin_rule", rule=rule["id"], expected_version=rule["version"],
                              source=finding["source"], source_version=finding["version"], duty=finding["duty"]):
                        applied += 1
                    else:
                        check_duties.add(finding["duty"])
                    break
            if not permitted:
                check_duties.add(finding["duty"])
        # 6. Ask the admin for rules that are missing
        for duty in sorted(check_duties):
            if db.rpc("notify_patrol_rule_required", duty=duty):
                needs_rule += 1
        # 7. Keep the result for the brain page
        _last = {"at": now.isoformat(), "findings": findings, "incidents_created": applied,
                 "needs_rule": needs_rule, "message": "Review standing rules for checks that need permission." if needs_rule else "Checks finished."}
        return status()
    finally:
        _lock.release()
