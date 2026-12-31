import hashlib
import json
import time
import uuid
from datetime import UTC, datetime, timedelta

from app.agents import activity, events, patrol_store as storage, store
from app.services import logbook

GRACE = timedelta(minutes=10)
APPROVAL_AGE = timedelta(days=1)
COOLDOWN = timedelta(hours=1)
ERROR_MINIMUM = 3
SIZE_BYTES = 50 * 1024 * 1024
SIZE_COUNT = 1000
PREP_LATE = timedelta(minutes=10)
DUTIES = {"stuck", "failed", "approval", "candidate", "role_guard", "request_errors", "data_size", "prep_late"}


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


AGENTS = {"career_coach": "Career Coach", "recruitment": "Recruitment helper", "assessment": "Assessment helper",
          "applicant_assistant": "Applicant assistant"}
# Keep fixed error texts and match their start, so no user text is stored.
FAILURES = {"You have used today's AI requests": "daily_limit", "The monthly AI budget": "monthly_limit",
            "AI explanations are not configured": "not_set_up", "The AI service": "ai_down"}


def why_failed(run):
    if "length limit" in (run.get("reply") or ""):
        return "too_long"
    failed = [s for s in run.get("steps", []) if s.get("status") == "failed"]
    if failed and failed[-1].get("tool") == "language_model":
        text = failed[-1].get("result_summary") or ""
        return next((code for start, code in FAILURES.items() if text.startswith(start)), "ai_down")
    return "other"


def _day(value):
    try:
        return f"{timestamp(value).day} {timestamp(value):%b}"
    except (TypeError, ValueError):
        return None


# Return plain wording for an admin who is not a developer.
def plain(finding):
    duty, count = finding["duty"], finding.get("count", 1)
    agent, reason, at = finding.get("agent"), finding.get("reason"), finding.get("at")
    # Fill gaps in records saved before these fields existed.
    if finding.get("source_type") == "run" and not (agent and at and (reason or duty != "failed")):
        try:
            run = store.get_run(finding["target_id"])
        except (ValueError, OSError):
            run = None
        # A newer version may have failed for another reason, so trust only the same version.
        if not isinstance(run, dict) or run.get("version") != finding.get("version"):
            run = {}
        agent, at = agent or run.get("agent"), at or run.get("updated_at")
        reason = reason or (why_failed(run) if run else "other")
    name, day = AGENTS.get(agent, "An agent"), _day(at)
    times = "once" if count == 1 else f"{count} times"
    if duty == "failed":
        summary, why, next_step = {
            "daily_limit": ("Daily AI limit used up", "the AI requests for that day were used up",
                            "Nothing to fix. It works again the next day."),
            "monthly_limit": ("Monthly AI limit reached", "the AI requests for this month were used up",
                              "Nothing to fix. AI help comes back next month."),
            "not_set_up": ("AI is not set up", "the server has no AI key", "Add the AI key on the server."),
            "ai_down": ("AI step could not finish", "the AI step could not finish",
                        "Try again later. If it keeps happening, check the AI service."),
            "too_long": ("Conversation got too long", "the conversation reached its length limit",
                         "Ask the person to start a new conversation."),
        }.get(reason, ("Stopped with an error", "one of its steps stopped with an error",
                       "Open the run to see which step stopped."))
        return {"title": f"{name} stopped" + (f" · {day}" if day else ""), "summary": summary,
                "detail": f"{f'On {day}, the' if day else 'The'} {name} stopped because {why}. "
                          "The person's saved results were kept.",
                "next": next_step}
    if duty == "prep_late" and finding.get("source_type") == "job":
        return {"title": "Job alert check is late", "summary": "Not ready after 10 minutes",
                "detail": "A job has waited more than 10 minutes for its private alert check.",
                "next": "Make sure automatic checks are on."}
    if duty == "prep_late" and finding.get("source_type") == "event":
        return {"title": "Preparation is late", "summary": "Not ready after 10 minutes",
                "detail": "An automatic preparation has waited more than 10 minutes.",
                "next": "Make sure automatic checks are on, then open the details."}
    if duty == "prep_late" and finding.get("source_type") == "mission":
        return {"title": "Practice pack is late", "summary": "Not ready after 10 minutes",
                "detail": "A saved plan has waited more than 10 minutes for its practice pack.",
                "next": "Make sure automatic checks are on, then look at the Coach page."}
    return {
        "stuck": {"title": f"{name} seems stuck", "summary": "No progress for 10+ minutes",
                  "detail": f"The {name} has not moved for more than 10 minutes. Nothing was restarted.",
                  "next": "Open the run and look at the last step."},
        "approval": {"title": "Recruiter approval waiting", "summary": "Waiting more than 1 day",
                     "detail": "A recruitment step has waited for the recruiter's approval for more than a day.",
                     "next": "Remind the recruiter, or check the job is still open."},
        "candidate": {"title": "Candidate reply overdue", "summary": "Past the reply date",
                      "detail": "A candidate has not answered a request and the reply date has passed.",
                      "next": "The recruiter can give more time or close the request."},
        "role_guard": {"title": "Blocked actions", "summary": f"Blocked {times}",
                       "detail": f"The {name} tried something its role is not allowed to do and was stopped {times}. "
                                 "The safety rule worked.",
                       "next": "Nothing to do unless this keeps growing."},
        "request_errors": {"title": "Server errors", "summary": f"{count} errors in 10 minutes",
                           "detail": f"The server could not answer {count} requests in the last 10 minutes.",
                           "next": "Check the server log."},
        "prep_late": {"title": "Application report is late", "summary": "Not ready after 10 minutes",
                      "detail": "A new application has waited more than 10 minutes for its evidence report. "
                                "Reports are prepared by the automatic checks, with or without AI.",
                      "next": "Make sure automatic checks are on, then look at the Recruitment page."},
        "data_size": {"title": "Test data is large", "summary": f"{count} files in {finding['target_id']}",
                      "detail": f"The {finding['target_id']} test folder has {count} files and is past the size limit.",
                      "next": "Clear old test data."},
    }.get(duty, {"title": "Something to check", "summary": finding.get("fact", ""),
                 "detail": finding.get("fact", ""), "next": "Open the details."})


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
    # 1. Read the last status
    previous = storage.read("status.json", {})
    checked = {"runs": 0, "requests": 0, "malformed": 0}
    findings = []

    def add(duty, target, version, fact, count=1, source_type="run", **extra):
        findings.append({"duty": duty, "target_id": target, "version": version,
                         "fact": fact, "count": count, "source_type": source_type, **extra})

    # 2. Check every saved run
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
            about = {"agent": row.get("agent"), "at": updated.isoformat()}
            if status == "running" and now - updated > GRACE:
                add("stuck", path.stem, version, "Suspected stuck: no recent update.", **about)
            if status == "failed" and (not previous.get("last_pass") or updated > timestamp(previous["last_pass"])):
                add("failed", path.stem, version, "Run failed.", reason=why_failed(row), **about)
            if row.get("agent") == "recruitment":
                if status == "paused_for_approval" and now - updated > APPROVAL_AGE:
                    add("approval", path.stem, version, "Recruiter approval is overdue.", **about)
                due = row.get("context", {}).get("evidence_request", {}).get("due")
                if row.get("checkpoint", {}).get("waiting_for") == "candidate" and due and timestamp(due) < now:
                    add("candidate", path.stem, version, "Candidate wait is past its deadline.", **about)
            hits = sum(s.get("tool") == "role_guard" and s.get("status") == "blocked" for s in row.get("steps", []))
            if hits:
                add("role_guard", path.stem, version, "Role guard blocked requests.", hits, **about)
        except (ValueError, KeyError, TypeError, AttributeError, OSError):
            checked["malformed"] += 1
    # 3. Find preparations that are still waiting
    for event in events._load().get("domain_events", []):
        try:
            prep = event.get("prep") or {}
            if (prep.get("state") in {"pending", "working"}
                    and now - timestamp(event["occurred_at"]) > PREP_LATE):
                source, agent, title = {
                    "job.published": ("job", None, "Job alert check is late."),
                    "mission.created": ("mission", "career_coach", "Practice pack is late."),
                    "application.created": ("application", "recruitment", "Application report is late."),
                }.get(event.get("type"), ("event", None, "Preparation is late."))
                add("prep_late", event["id"], 0, title, source_type=source,
                    agent=agent, at=event["occurred_at"])
        except (ValueError, KeyError, TypeError, AttributeError):
            checked["malformed"] += 1
    # 4. Count recent request errors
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
    # 5. Measure the size of stored test data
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
    # 6. Drop findings seen within the last hour
    storage.cleanup(now)
    seen = storage.read("dedupe.json", {})
    seen = {key: value for key, value in seen.items() if now - timestamp(value) < COOLDOWN}
    fresh = []
    for finding in findings:
        key = hashlib.sha256(json.dumps([finding[k] for k in ("duty", "target_id", "version")]).encode()).hexdigest()
        if key not in seen:
            fresh.append(finding)
            seen[key] = now.isoformat()
    # 7. Save the record and status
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
