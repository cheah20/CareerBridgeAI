"""What the system did, for the admin brain view: ids, tools, states and counts only."""

import threading
import time
from datetime import UTC, datetime

from app.agents import admin_patrol, worker
from app.agents.recruit_tools import RECRUIT_TOOLS
from app.agents.tools import COACH_TOOLS
from app.db import supabase as db

LIMIT = 200
STEP_CAP = 24
STATS_TTL = 15
ROLES = [{"id": "job_seeker", "title": "Job seeker"}, {"id": "recruiter", "title": "Recruiter"},
         {"id": "admin", "title": "Admin"}, {"id": "shared", "title": "Shared"}]
LANES = {"career_coach": ("job_seeker", "coach"), "recruitment": ("recruiter", "recruitment"),
         "assessment": ("recruiter", "recruitment"), "applicant_assistant": ("recruiter", "recruitment")}
TOOLS = {t.name for t in COACH_TOOLS + RECRUIT_TOOLS} | {
    "approval", "event", "language_model", "read_mission", "role_guard", "save_mission", "unavailable_tool",
    "read_application", "check_answer"}
STEP_STATES = {"ok", "retry", "failed", "waiting", "running", "blocked"}
WAITS = {"user", "reply", "candidate", "approval", "plan"}
SAYS = {"ok": "Step completed", "waiting": "Waiting for a person", "retry": "Another attempt is needed",
        "running": "Working", "blocked": "Needs an admin check"}
TASK_STATES = {"completed": "ok", "failed": "failed", "pending": "waiting", "running": "running"}
PAUSED = ("paused_for_user", "paused_for_approval")
EVENT_ROLES = {"job_reported": "job_seeker", "job_taken_down": "admin", "job_restored": "admin",
               "job_reports_dismissed": "admin", "report_exported": "admin"}
RUN_COLUMNS = ("id,agent,status,started_at,updated_at,finished_at,model_calls,"
               "steps:context->steps,tokens:context->tokens_used")


def short(value) -> str:
    return str(value or "")[:8]


def _since(value: datetime | None) -> str | None:
    if value is None:
        return None
    return (value if value.tzinfo else value.replace(tzinfo=UTC)).isoformat()


def _today() -> str:
    return datetime.now(UTC).replace(hour=0, minute=0, second=0, microsecond=0).isoformat()


def _ms(start, end) -> int | None:
    try:
        return max(0, round((datetime.fromisoformat(end) - datetime.fromisoformat(start)).total_seconds() * 1000))
    except (TypeError, ValueError):
        return None


def _num(value) -> int:
    return value if type(value) is int and value >= 0 else 0


def step(raw: dict, n: int) -> dict:
    # Rebuild from fixed fields so stored summaries and inputs never leave the server.
    status = raw.get("status") if raw.get("status") in STEP_STATES else "failed"
    tool = raw.get("tool") if raw.get("tool") in TOOLS else "preparation_step"
    return {"n": _num(raw.get("n")) or n, "tool": tool, "status": status, "ms": _num(raw.get("ms")),
            "tries": _num(raw.get("tries")) or 1, "at": raw.get("created_at"),
            "summary": SAYS.get(status, "Step could not finish")}


def run(row: dict, waiting: dict | None = None, cap: int | None = None) -> dict:
    role, lane = LANES.get(row.get("agent"), ("shared", "other"))
    steps = [step(s, i) for i, s in enumerate(row.get("steps") or [], 1) if isinstance(s, dict)][:100]
    failed = next((s for s in reversed(steps) if s["status"] == "failed"), None)
    error = None
    if row.get("status") == "failed":
        error = "model_failed" if failed and failed["tool"] == "language_model" else "step_failed" if failed else "run_failed"
    wait = (waiting or {}).get(row["id"])
    return {"id": row["id"], "short": short(row["id"]), "kind": "run", "agent": row.get("agent"),
            "role": role, "lane": lane, "status": row.get("status"),
            "waiting_for": (wait if wait in WAITS else "person") if wait else None,
            "started_at": row.get("started_at"), "updated_at": row.get("updated_at"),
            "finished_at": row.get("finished_at"),
            "ms": _ms(row.get("started_at"), row.get("finished_at")) if row.get("finished_at") else None,
            "model_calls": _num(row.get("model_calls")), "tokens": _num(row.get("tokens")),
            "error": error, "steps": steps[:cap] if cap else steps, "step_count": len(steps), "failed_step": failed}


def task(row: dict) -> dict:
    # Show a background task as one step with its action and state.
    status = TASK_STATES.get(row.get("state"), "failed")
    if status == "waiting" and _num(row.get("attempts")) > 0:
        status = "retry"
    at = row.get("finished_at") or row.get("created_at")
    return {"id": row["id"], "short": short(row["id"]), "kind": "task", "agent": row.get("action"),
            "role": "job_seeker", "lane": "coach" if row.get("action") == "practice" else "helper",
            "status": row.get("state"), "waiting_for": None, "started_at": row.get("created_at"), "updated_at": at,
            "finished_at": row.get("finished_at"), "ms": _ms(row.get("created_at"), row.get("finished_at")),
            "model_calls": 0, "tokens": 0, "error": row.get("safe_error_code"),
            "steps": [{"n": 1, "tool": str(row.get("action")), "status": status, "ms": 0,
                       "tries": _num(row.get("attempts")) or 1, "at": at, "summary": SAYS.get(status, "Task failed")}]}


def patrol() -> dict | None:
    last = admin_patrol.status().get("last_pass")
    if not last:
        return None
    duties: dict[str, int] = {}
    for finding in last.get("findings", []):
        duties[finding["duty"]] = duties.get(finding["duty"], 0) + 1
    steps = [{"n": i, "tool": duty, "status": "blocked", "ms": 0, "tries": 1, "at": last["at"],
              "summary": f"{count} to check"} for i, (duty, count) in enumerate(sorted(duties.items()), 1)]
    steps = steps or [{"n": 1, "tool": "checks", "status": "ok", "ms": 0, "tries": 1, "at": last["at"],
                       "summary": "Nothing to check"}]
    return {"id": "patrol", "short": "patrol", "kind": "patrol", "agent": "admin_patrol", "role": "admin",
            "lane": "patrol", "status": "done", "waiting_for": None, "started_at": last["at"],
            "updated_at": last["at"], "finished_at": last["at"], "ms": None, "model_calls": 0, "tokens": 0,
            "error": None, "steps": steps, "incidents_created": _num(last.get("incidents_created")),
            "needs_rule": _num(last.get("needs_rule"))}


def _counts(value, prefix="") -> dict:
    if type(value) is int:
        return {prefix: value}
    if isinstance(value, dict):
        out = {}
        for key, item in value.items():
            out |= _counts(item, f"{prefix}.{key}" if prefix else str(key))
        return out
    return {}


def tick() -> dict | None:
    last = worker.last_tick
    if not last:
        return None
    steps = []
    for n, (part, result) in enumerate(last["result"].items(), 1):
        counts = _counts(result)
        steps.append({"n": n, "tool": part, "status": "ok", "ms": 0, "tries": 1, "at": last["at"],
                      "summary": " · ".join(f"{k} {v}" for k, v in counts.items()) or "Done"})
    return {"id": "tick", "short": "tick", "kind": "tick", "agent": "worker_tick", "role": "admin", "lane": "tick",
            "status": "done", "waiting_for": None, "started_at": last["at"], "updated_at": last["at"],
            "finished_at": last["at"], "ms": last.get("ms"), "model_calls": 0, "tokens": 0, "error": None,
            "steps": steps}


def _event(row: dict, kind: str, role: str, status: str, at: str) -> dict:
    return {"id": f"{kind}:{row['id']}", "short": short(row["id"]), "kind": kind, "role": role,
            "status": status, "at": at}


def _waiting(rows: list[dict]) -> dict:
    ids = [r["id"] for r in rows if r.get("status") in PAUSED]
    if not ids:
        return {}
    found = db.select("agent_checkpoints", select="run_id,waiting_for", run_id=f"in.({','.join(ids)})")
    return {r["run_id"]: r.get("waiting_for") for r in found}


_cache = {"at": 0.0, "day": None, "rows": None}
_cache_lock = threading.Lock()


def _today_rows(today: str) -> tuple:
    # Every open brain tab polls every 5 seconds, so daily counts may be slightly old.
    with _cache_lock:
        if _cache["day"] == today and time.monotonic() - _cache["at"] < STATS_TTL:
            return _cache["rows"]
        started = db.select("agent_runs", select="id,status,model_calls", started_at=f"gte.{today}", limit="1000")
        open_filter = f'(status.in.({",".join(PAUSED)}),and(status.eq.failed,updated_at.gte."{today}"))'
        open_runs = db.select("agent_runs", select="id,agent,status,updated_at", order="updated_at.desc,id",
                              limit="1000", **{"or": open_filter})
        failed_tasks = db.select("agent_tasks", select="id,action,safe_error_code,finished_at", state="eq.failed",
                                 finished_at=f"gte.{today}", order="finished_at.desc,id", limit="100")
        analyses = db.select("resume_analyses", select="id", created_at=f"gte.{today}", limit="1000")
        applications = db.select("applications", select="id", applied_at=f"gte.{today}", limit="1000")
        rows = (started, open_runs, failed_tasks, analyses, applications)
        _cache.update(at=time.monotonic(), day=today, rows=rows)
        return rows


def graph(since: datetime | None = None) -> dict:
    now = datetime.now(UTC).isoformat()
    after, today = _since(since), _today()
    newer = {"updated_at": f"gt.{after}"} if after else {}
    # 1. Load recent runs
    rows = db.select("agent_runs", select=RUN_COLUMNS, order="updated_at.desc,id", limit=str(LIMIT), **newer)
    waiting = _waiting(rows)
    runs = [run(r, waiting, STEP_CAP) for r in rows]
    # 2. Add tasks, patrol and tick
    # Quote the timestamps so dots and colons stay inside the value.
    task_filter = {"or": f'(created_at.gt."{after}",finished_at.gt."{after}",claim_expiry.gt."{after}")'
                   } if after else {}
    runs += [task(r) for r in db.select(
        "agent_tasks", select="id,action,state,attempts,created_at,finished_at,safe_error_code",
        order="created_at.desc,id", limit=str(LIMIT), **task_filter)]
    for extra in (patrol(), tick()):
        if extra and (after is None or extra["updated_at"] > after):
            runs.append(extra)

    # 3. Collect recent events
    events = [_event(r, "event", EVENT_ROLES.get(r.get("type"), "shared"), "done" if r.get("processed_at") else "waiting",
                     r["occurred_at"])
              | {"type": str(r.get("type"))[:40]}
              for r in db.select("domain_events", select="id,type,occurred_at,processed_at",
                                 order="occurred_at.desc,id", limit="100",
                                 **({"occurred_at": f"gt.{after}"} if after else {}))]
    events += [_event(r, "analysis", "job_seeker", r.get("state"), r["updated_at"])
               for r in db.select("resume_analyses", select="id,state,updated_at",
                                  order="updated_at.desc,id", limit="100", **newer)]
    events += [_event(r, "application", "recruiter", r.get("status"), r["updated_at"])
               for r in db.select("applications", select="id,status,updated_at",
                                  order="updated_at.desc,id", limit="100", **newer)]
    events.sort(key=lambda e: e["at"] or "", reverse=True)

    # 4. List items that need review
    started, open_runs, failed_tasks, analyses, applications = _today_rows(today)
    review = [{"id": r["id"], "short": short(r["id"]), "kind": "run", "agent": r.get("agent"),
               "reason": "approval" if r["status"] == "paused_for_approval" else "failed", "at": r["updated_at"]}
              for r in open_runs if r["status"] != "paused_for_user"]
    review += [{"id": r["id"], "short": short(r["id"]), "kind": "task", "agent": r.get("action"),
                "reason": r.get("safe_error_code") or "failed", "at": r["finished_at"]} for r in failed_tasks]
    last = admin_patrol.status().get("last_pass") or {}
    review += [{"id": f["source"], "short": short(f["source"]), "kind": "patrol", "agent": "admin_patrol",
                "reason": f["duty"], "at": last.get("at")} for f in last.get("findings", [])[:50]]
    review.sort(key=lambda r: r["at"] or "", reverse=True)

    # 5. Build the page payload
    return {"now": now, "since": after, "online": True, "roles": ROLES, "runs": runs, "events": events[:200],
            "needs_review": review[:100],
            "stats": {"runs_today": len(started), "waiting": sum(r["status"] in PAUSED for r in open_runs),
                      "failed_today": sum(r["status"] == "failed" for r in open_runs) + len(failed_tasks),
                      "model_calls_today": sum(_num(r.get("model_calls")) for r in started),
                      "analyses_today": len(analyses), "applications_today": len(applications),
                      "last_tick": (worker.last_tick or {}).get("at"),
                      "last_patrol": last.get("at")}}


def detail(run_id: str) -> dict | None:
    row = db.one("agent_runs", id=db.eq(run_id), select=RUN_COLUMNS)
    if row is None:
        row = db.one("agent_tasks", id=db.eq(run_id),
                     select="id,action,state,attempts,created_at,finished_at,safe_error_code")
        return task(row) if row else None
    result = run(row, _waiting([row]))
    result["approvals"] = [
        {"action": a["action"] if a.get("action") in TOOLS else "action", "status": a.get("status"),
         "level": _num(a.get("level")), "at": a.get("created_at"), "decided_at": a.get("decided_at")}
        for a in db.select("agent_approvals", run_id=db.eq(run_id), select="action,status,level,created_at,decided_at",
                           order="created_at,id", limit="20")]
    return result
