"""A job seeker's analyses, coach runs and missions in Supabase. Every query names the owner."""

import hashlib
import uuid

from app.core import scope
from app.db import supabase as db
from app.db.supabase import eq

MIME = {"pdf": "application/pdf",
        "docx": "application/vnd.openxmlformats-officedocument.wordprocessingml.document",
        "jpg": "image/jpeg", "jpeg": "image/jpeg", "png": "image/png", "webp": "image/webp"}
_STALE = {"stale_run", "stale_confirmation", "stale_analysis", "stale_mission"}


class ResumeLimit(Exception):
    pass


def _uid() -> str:
    current = scope.current()
    if current is None:
        raise RuntimeError("no signed-in user")
    return current.user_id


def _uuid(value: str) -> str | None:
    try:
        return str(uuid.UUID(str(value)))
    except ValueError:
        return None


def new_id() -> str:
    return str(uuid.uuid4())


# resumes and analyses

def _resume_for(data: bytes, name: str, kind: str, markdown: str) -> str:
    digest = hashlib.sha256(data).hexdigest()
    for row in db.select("resumes", owner_id=eq(_uid()), select="id,parsed_data,upload_state"):
        # the same file again reuses its saved copy
        if row["upload_state"] == "completed" and (row.get("parsed_data") or {}).get("sha256") == digest:
            return row["id"]
    mime = MIME.get(kind.lower())
    if mime is None:
        raise db.Refused("unsupported_file")
    try:
        row = db.rpc("reserve_resume", actor=_uid(), filename=name[:200], mime=mime, size_bytes=len(data))
    except db.Refused as exc:
        if exc.code == "resume_limit":
            raise ResumeLimit() from None
        raise
    db.upload(row["storage_path"], data, mime)
    db.rpc("complete_resume_upload", actor=_uid(), resume=row["id"])
    db.update("resumes", {"parsed_data": {"sha256": digest}, "parsed_markdown": markdown, "parse_status": "completed"},
              id=eq(row["id"]), owner_id=eq(_uid()))
    return row["id"]


def save_entry(entry: dict, data: bytes, name: str) -> None:
    resume = _resume_for(data, name, entry["file"]["kind"], entry["markdown"])
    again = db.select("resume_analyses", owner_id=eq(_uid()), resume_id=eq(resume), target_role=eq(entry["role"]["id"]),
                      level=eq(entry["level"]), select="source_version")
    db.insert("resume_analyses", {
        "id": entry["id"], "owner_id": _uid(), "resume_id": resume, "target_role": entry["role"]["id"],
        "level": entry["level"], "source_version": 1 + max([r["source_version"] for r in again], default=0),
        "state": "completed", "result": entry})


def get_entry(entry_id: str) -> dict | None:
    wanted = _uuid(entry_id)
    if wanted is None:
        return None
    row = db.one("resume_analyses", id=eq(wanted), owner_id=eq(_uid()), select="id,version,resume_id,result")
    if row is None:
        return None
    return dict(row["result"], id=row["id"], resume_id=row["resume_id"])


def update_entry(entry: dict) -> None:
    # the version stays put: saved plans point at it
    db.update("resume_analyses", {"result": entry}, id=eq(entry["id"]), owner_id=eq(_uid()))


def list_entries(limit: int = 50) -> list[dict]:
    rows = db.select("resume_analyses", owner_id=eq(_uid()), select="id,created_at,result",
                     order="created_at.desc", limit=str(limit))
    out = []
    for row in rows:
        e = row["result"]
        out.append({"id": row["id"], "created_at": e.get("created_at") or row["created_at"],
                    "file_name": e["file"]["name"], "role": e["role"]["title"], "level": e["level"],
                    "score": e["assessment"]["score"], "label": e["assessment"]["label"],
                    "top_direction": (e["directions"]["items"] or [{}])[0].get("name"),
                    "with_advice": e.get("advice") is not None, "format": e.get("format", 2)})
    return out


def list_resumes() -> list[dict]:
    return db.select("resumes", owner_id=eq(_uid()), upload_state="eq.completed", order="created_at.desc",
                     select="id,file_name,mime_type,file_size_bytes,created_at")


def delete_resume(resume_id: str) -> bool:
    wanted = _uuid(resume_id)
    row = db.one("resumes", id=eq(wanted), owner_id=eq(_uid()), select="id,storage_path") if wanted else None
    if row is None:
        return False
    db.delete("resumes", id=eq(row["id"]), owner_id=eq(_uid()))
    db.remove(row["storage_path"])
    return True


# coach runs

def _pack(run: dict) -> dict:
    return {"ctx": run["context"], "steps": run["steps"], "steps_used": run["steps_used"],
            "tokens_used": run.get("tokens_used", 0), "turns": run.get("turns", [])}


def get_run(run_id: str) -> dict | None:
    wanted = _uuid(run_id)
    if wanted is None:
        return None
    row = db.one("agent_runs", id=eq(wanted), owner_id=eq(_uid()), agent="eq.career_coach", select="*")
    if row is None:
        return None
    saved = db.one("agent_checkpoints", run_id=eq(wanted), select="state") or {}
    packed = row["context"] or {}
    context = dict(packed.get("ctx") or {})
    if packed.get("mission_id"):
        context["mission_id"] = packed["mission_id"]
    checkpoint = {"messages": [], "waiting_for": None, "draft": None} | (saved.get("state") or {})
    return {"id": row["id"], "agent": row["agent"], "owner_id": row["owner_id"], "goal": row["goal"],
            "status": row["status"], "version": row["version"], "steps_used": packed.get("steps_used", 0),
            "model_calls": row["model_calls"], "tokens_used": packed.get("tokens_used", 0),
            "started_at": row["started_at"], "updated_at": row["updated_at"], "finished_at": row["finished_at"],
            "steps": packed.get("steps", []), "turns": packed.get("turns", []), "context": context,
            "checkpoint": checkpoint, "reply": row["reply"]}


def save_run(run: dict) -> None:
    from app.agents.store import StaleRun

    if run["version"] == 0:
        entry = _uuid(run["context"].get("entry_id") or "")
        db.insert("agent_runs", {
            "id": run["id"], "agent": run["agent"], "owner_id": _uid(), "goal": run["goal"], "status": run["status"],
            "context": _pack(run), "reply": run.get("reply"), "model_calls": run.get("model_calls", 0),
            "source_analysis_id": entry, "source_version": 1 if entry else None,
            "finished_at": run.get("finished_at")})
        db.insert("agent_checkpoints", {"run_id": run["id"], "state": run["checkpoint"],
                                        "waiting_for": run["checkpoint"].get("waiting_for")})
        run["version"] = 1
        return
    try:
        run["version"] = db.rpc("save_coach_run", actor=_uid(), run=run["id"], expected_version=run["version"],
                                new_status=run["status"], new_context=_pack(run), new_reply=run.get("reply"),
                                new_receipt=run.get("receipt") or {}, checkpoint=run["checkpoint"],
                                calls=run.get("model_calls", 0))
    except db.Refused as exc:
        if exc.code in _STALE:
            raise StaleRun(run["id"]) from None
        raise


def confirm_plan(run: dict) -> dict:
    from app.agents.store import StaleRun

    try:
        row = db.rpc("confirm_coach_plan", actor=_uid(), run=run["id"], expected_version=run["version"])
    except db.Refused as exc:
        if exc.code in _STALE:
            raise StaleRun(run["id"]) from None
        raise
    db.update("agent_runs", {"reply": "Your plan is saved. You can follow it on your mission board."},
              id=eq(run["id"]), owner_id=eq(_uid()))
    run.update(get_run(run["id"]))
    return get_mission(row["id"])


# missions and practice

def get_mission(mission_id: str) -> dict | None:
    wanted = _uuid(mission_id)
    row = db.one("missions", id=eq(wanted), owner_id=eq(_uid()), select="*") if wanted else None
    if row is None:
        return None
    steps = db.select("mission_steps", mission_id=eq(row["id"]), order="n",
                      select="n,task,due,status,evidence,evidence_level")
    return dict(row, steps=steps)


def practice_done(mission_id: str, skill: str) -> dict:
    mission = get_mission(mission_id)
    if mission is None:
        raise KeyError(mission_id)
    try:
        row = db.rpc("complete_practice_skill", actor=_uid(), mission=mission["id"],
                     expected_version=mission["version"], skill=skill)
    except db.Refused as exc:
        if exc.code in ("unknown_skill", "stale_mission"):
            raise KeyError(skill) from None
        raise
    return row["practice"]
