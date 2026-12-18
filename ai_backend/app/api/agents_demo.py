"""Testing mode demo page for the agents and the brain view."""

import json
import re
from datetime import UTC, datetime, timedelta
from pathlib import Path
from sys import maxsize

from fastapi import APIRouter, Depends, HTTPException
from pydantic import BaseModel, ConfigDict, Field
from fastapi.responses import FileResponse

from app.agents import activity, patrol, patrol_store, store
from app.agents.recruit_tools import RECRUIT_TOOLS
from app.agents.tools import COACH_TOOLS
from app.api.testing import local_only

router = APIRouter(prefix="/testing/agents", tags=["agents"], dependencies=[Depends(local_only)])
PAGE = Path(__file__).resolve().parent.parent / "agents" / "demo.html"

# Each screen, the agents it runs and the AI parts it owns
INTERFACES = [
    {"id": "job_seeker", "title": "Job Seeker", "agents": ["career_coach"], "power": "acts for the user, L0 to L2",
     "tools": list(dict.fromkeys([t.name for t in COACH_TOOLS] +
                                  ["read_file", "ocr", "profile_extract", "match_job", "career_model", "coach_tips"]))},
    {"id": "recruiter", "title": "Recruiter", "agents": ["recruitment", "assessment"], "power": "prepares and asks approval, L0 to L3",
     "tools": [t.name for t in RECRUIT_TOOLS] + ["approval", "send_question", "store_evidence"]},
    {"id": "admin", "title": "Admin", "agents": [], "power": "sees, approves and pauses; never hires or bans", "oversight": True,
     "tools": ["approval queue", "initiative engine", "trace and audit"]},
    {"id": "shared", "title": "Shared core", "agents": [], "power": "used by every agent",
     "tools": ["language_model", "personal data removal", "tool allowlist", "retries and time limits", "step and token limits"]},
]


@router.get("/demo", include_in_schema=False)
def demo() -> FileResponse:
    return FileResponse(PAGE)


@router.get("/system")
def system() -> dict:
    runs = [r for r in (store.get_run(x["id"]) for x in store.list_runs(limit=maxsize)) if r]
    uses: dict[str, dict] = {}
    recent_steps = []
    for run in runs:
        for s in run["steps"]:
            if s["tool"] == "/unmatched":
                continue
            interface = next((i["id"] for i in INTERFACES if run["agent"] in i["agents"]), "shared")
            recent_steps.append({"run_id": run["id"], "n": s["n"], "agent": run["agent"],
                                 "interface_id": interface, "tool": s["tool"], "status": s["status"],
                                 "result_summary": s["result_summary"], "created_at": s["created_at"],
                                 "request_id": s.get("request_id"), "ms": s.get("ms")})
            u = uses.setdefault(s["tool"], {"uses": 0, "last_status": None, "runs": []})
            u["uses"] += 1
            u["last_status"] = s["status"]
            if run["id"] not in u["runs"]:
                u["runs"].append(run["id"])
    for row in activity.recent():
        if row["tool"] == "/unmatched":
            continue
        recent_steps.append({**row, "run_id": None, "agent": "analysis"})
        u = uses.setdefault(row["tool"], {"uses": 0, "last_status": None, "runs": []})
        u["uses"] += 1
    for row in sorted(recent_steps, key=lambda s: s["created_at"]):
        uses[row["tool"]]["last_status"] = row["status"]
    brief = [{"id": r["id"], "agent": r["agent"], "goal": r["goal"], "status": r["status"],
              "waiting_for": r["checkpoint"]["waiting_for"], "steps": len(r["steps"]), "model_calls": r.get("model_calls", 0),
              "tokens": r.get("tokens_used", 0), "started_at": r["started_at"], "parent_id": r["context"].get("parent_id")}
             for r in runs]
    recent_steps.sort(key=lambda s: s["created_at"], reverse=True)
    return {"recent_steps": recent_steps[:40], "interfaces": INTERFACES, "tools": uses, "runs": brief,
            "waiting_for_approval": sum(r["status"] == "paused_for_approval" for r in runs)}


@router.get("/trace/{request_id}")
def trace(request_id: str) -> list[dict]:
    return [row for row in activity.recent() if row.get("request_id") == request_id and row["tool"] != "/unmatched"]


@router.get("/trail")
def trail(after: datetime | None = None) -> list[dict]:
    if after is not None and after.tzinfo is None:
        after = after.replace(tzinfo=UTC)
    rows = []
    for brief in store.list_runs(limit=maxsize):
        run = store.get_run(brief["id"])
        if not run:
            continue
        interface = next((i["id"] for i in INTERFACES if run["agent"] in i["agents"]), "shared")
        for step in run["steps"]:
            if step["tool"] == "/unmatched":
                continue
            rows.append({**{key: step.get(key) for key in ("tool", "status", "result_summary", "created_at", "n")}, "id": f"{run['id']}:{step['n']}", "flow_id": run["id"],
                         "flow_kind": run["agent"], "interface_id": interface,
                         "request_id": step.get("request_id"), "ms": step.get("ms")})
    for row in activity.recent():
        if row["tool"] == "/unmatched":
            continue
        rows.append({**row, "flow_id": row.get("flow_id"),
                     "flow_kind": "analysis" if row.get("flow_id") else "request"})
    # Each saved patrol pass becomes one admin lane with one bead per finding.
    for record in patrol_store.records():
        receipt = record["receipt"]
        for n, finding in enumerate(record["findings"], 1):
            words = patrol.plain(finding)
            rows.append({"id": f"{record['id']}:{n}", "n": n, "flow_id": record["id"], "flow_kind": "admin_patrol",
                         "interface_id": "admin", "tool": words["title"], "plain": words,
                         "status": "reviewed" if record.get("reviewed_at") else "waiting",
                         "reviewed_at": record.get("reviewed_at"),
                         "result_summary": words["summary"], "created_at": receipt["finished_at"],
                         "request_id": None, "ms": None, "target_id": finding["target_id"], "receipt": receipt,
                         "source_type": finding.get("source_type")})
    rows.sort(key=lambda row: datetime.fromisoformat(row["created_at"]))
    return [row for row in rows if after is None or datetime.fromisoformat(row["created_at"]) > after][:500]


class PatrolRule(BaseModel):
    model_config = ConfigDict(extra="forbid")
    id: str
    scope: str
    enabled: bool = False
    allowed_action_ids: list[str] = Field(default_factory=list)
    expires_at: datetime | None = None
    expected_version: int = Field(default=0, ge=0)


@router.get("/patrol")
def patrol_status() -> dict:
    with patrol_store.locked():
        return {"status": patrol_store.read("status.json", {}), "records": patrol_store.records()[:50]}


@router.get("/patrol/inbox")
def patrol_inbox() -> dict:
    from app.agents import heartbeat

    cutoff = datetime.now(UTC) - timedelta(days=1)
    groups = {}
    with patrol_store.locked():
        status = patrol_store.read("status.json", {})
        for record in patrol_store.records():
            reviewed = record.get("reviewed_at")
            if reviewed and patrol.timestamp(reviewed) < cutoff:
                continue
            latest = record["receipt"]["finished_at"]
            for n, finding in enumerate(record["findings"], 1):
                finding = dict(finding)
                if finding.get("source_type") == "run" and not (finding.get("agent") and finding.get("reason")):
                    try:
                        run = store.get_run(finding["target_id"])
                    except (ValueError, OSError):
                        run = None
                    if isinstance(run, dict) and run.get("version") == finding.get("version"):
                        finding["agent"] = finding.get("agent") or run.get("agent")
                        finding["reason"] = finding.get("reason") or patrol.why_failed(run)
                key = json.dumps([finding["duty"], finding.get("agent"), finding.get("reason")])
                words = patrol.plain(finding)
                group = groups.setdefault(key, {
                    "key": key, "title": words["title"].split(" · ")[0],
                    "summary": words["summary"], "next": words["next"],
                    "count": 0, "open": 0, "latest": latest, "items": [],
                })
                if patrol.timestamp(latest) > patrol.timestamp(group["latest"]):
                    group["latest"] = latest
                group["count"] += 1
                group["open"] += not bool(reviewed)
                source = finding.get("source_type")
                if source not in {"run", "job", "event", "mission", "requests", "directory"}:
                    source = None
                group["items"].append({"id": f"{record['id']}:{n}", "record_id": record["id"],
                                       "target_id": finding["target_id"],
                                       "source_type": source,
                                       "at": finding.get("at") or latest,
                                       "reviewed_at": reviewed})
        rows = list(groups.values())
        for group in rows:
            group["items"].sort(key=lambda item: patrol.timestamp(item["at"]), reverse=True)
            if group["count"] > 1:
                group["title"] += f" · {group['count']} items"
        rows.sort(key=lambda group: patrol.timestamp(group["latest"]), reverse=True)
        rows.sort(key=lambda group: not bool(group["open"]))
        return {"last_pass": status.get("last_pass"), "last_error": status.get("last_error"),
                "heartbeat_on": heartbeat.status()["on"], "open": sum(g["open"] for g in rows), "groups": rows}


@router.get("/patrol/rules")
def patrol_rules() -> dict:
    with patrol_store.locked():
        return patrol.rules()


@router.put("/patrol/rules")
def patrol_edit_rule(body: PatrolRule) -> dict:
    try:
        values = body.model_dump()
        values["rule_id"] = values.pop("id")
        values["expires_at"] = body.expires_at.isoformat() if body.expires_at else None
        return patrol.edit_rule(**values)
    except ValueError as exc:
        raise HTTPException(400, str(exc)) from exc


@router.post("/patrol/rules/{rule_id}/revoke")
def patrol_revoke_rule(rule_id: str) -> dict:
    try:
        return patrol.revoke(rule_id)
    except KeyError as exc:
        raise HTTPException(404, "Rule not found.") from exc


@router.post("/patrol/records/{record_id}/review")
def patrol_review(record_id: str) -> dict:
    if not re.fullmatch(r"[0-9a-f]{32}", record_id):
        raise HTTPException(404, "Record not found.")
    with patrol_store.locked():
        name = f"records/{record_id}.json"
        record = patrol_store.read(name, None)
        if record is None:
            raise HTTPException(404, "Record not found.")
        if not record.get("reviewed_at"):
            record["reviewed_at"] = datetime.now(UTC).isoformat()
            record["reviewed_by"] = "simulated_admin"
            record.setdefault("review_events", []).append({
                "record_id": record_id, "event": "reviewed",
                "who": record["reviewed_by"], "at": record["reviewed_at"],
            })
            patrol_store.write(name, record)
        return record
