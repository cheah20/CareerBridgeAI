import hashlib
import re
import uuid
from datetime import UTC, datetime

from fastapi import HTTPException

from app.core import scope
from app.db import supabase as db
from app.db.supabase import eq
from app.services import skills

MIME = {"pdf": "application/pdf",
        "docx": "application/vnd.openxmlformats-officedocument.wordprocessingml.document",
        "jpg": "image/jpeg", "jpeg": "image/jpeg", "png": "image/png", "webp": "image/webp"}
_STALE = {"stale_run", "stale_confirmation", "stale_analysis", "stale_mission"}
_MONTHS = ("Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec")
_MIME_EXT = {"application/pdf": "pdf",
             "application/vnd.openxmlformats-officedocument.wordprocessingml.document": "docx",
             "image/jpeg": "jpg", "image/png": "png", "image/webp": "webp"}
_B64_NAME = re.compile(r"^[A-Za-z0-9+/_=-]+$")


class ResumeInUse(Exception):
    pass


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


def _today():
    return datetime.now(UTC).date()


def _ext_for(name: str, kind: str) -> str:
    suffix = name.rsplit(".", 1)[-1].lower() if "." in name else ""
    if suffix in MIME:
        return "jpg" if suffix == "jpeg" else suffix
    kind = kind.lower()
    if kind in MIME:
        return "jpg" if kind == "jpeg" else kind
    return _MIME_EXT.get(kind, "pdf")


def _garbage_name(name: str) -> bool:
    if len(name) <= 40 or re.search(r"\s", name):
        return False
    stem = name
    head, dot, tail = name.rpartition(".")
    if dot and 1 <= len(tail) <= 5 and tail.isalnum():
        stem = head
    return bool(_B64_NAME.fullmatch(stem))


def clean_file_name(name: str, kind: str, when=None) -> str:
    if not _garbage_name(name):
        return name
    if isinstance(when, str):
        try:
            when = datetime.fromisoformat(when).date()
        except ValueError:
            when = _today()
    elif isinstance(when, datetime):
        when = when.date()
    elif when is None:
        when = _today()
    ext = _ext_for(name, kind)
    prefix = "Photo resume" if ext in {"jpg", "jpeg", "png", "webp"} else "Resume"
    return f"{prefix} {when.day} {_MONTHS[when.month - 1]} {when.year}.{ext}"


# Resumes and analyses

def _resume_for(data: bytes, name: str, kind: str, markdown: str) -> str:
    digest = hashlib.sha256(data).hexdigest()
    for row in db.select("resumes", owner_id=eq(_uid()), select="id,parsed_data,upload_state"):
        # Reuse the saved copy when the same file comes again
        if (row["upload_state"] == "completed" and not (row.get("parsed_data") or {}).get("file_removed")
                and (row.get("parsed_data") or {}).get("sha256") == digest):
            return row["id"]
    mime = MIME.get(kind.lower())
    if mime is None:
        raise db.Refused("unsupported_file")
    stored = clean_file_name(name, kind)[:200]
    try:
        row = db.rpc("reserve_resume", actor=_uid(), filename=stored, mime=mime, size_bytes=len(data))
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
    if entry["file"]["kind"].lower() in {"jpg", "jpeg", "png", "webp"}:
        row = db.one("resumes", id=eq(resume), owner_id=eq(_uid()), select="storage_path,parsed_data")
        db.remove(row["storage_path"])
        db.update("resumes", {"parsed_data": {**(row.get("parsed_data") or {}), "file_removed": True}},
                  id=eq(resume), owner_id=eq(_uid()))


def get_entry(entry_id: str) -> dict | None:
    wanted = _uuid(entry_id)
    if wanted is None:
        return None
    row = db.one("resume_analyses", id=eq(wanted), owner_id=eq(_uid()), select="id,version,resume_id,result")
    if row is None:
        return None
    return dict(row["result"], id=row["id"], resume_id=row["resume_id"], version=row["version"])


def update_entry(entry: dict) -> None:
    # Keep the version as it is, because saved plans point at it.
    db.update("resume_analyses", {"result": entry}, id=eq(entry["id"]), owner_id=eq(_uid()))


def list_entries(limit: int = 50) -> list[dict]:
    rows = db.select("resume_analyses", owner_id=eq(_uid()), state="eq.completed", select="id,created_at,result",
                     order="created_at.desc", limit=str(limit))
    out = []
    for row in rows:
        e = row["result"]
        assessment = e["assessment"]
        out.append({"id": row["id"], "created_at": e.get("created_at") or row["created_at"],
                    "file_name": e["file"]["name"], "role": e["role"]["title"], "level": e["level"],
                    "score": assessment.get("score"), "label": assessment["label"],
                    "score_recorded": bool(assessment.get("parts")),
                    "top_direction": (e["directions"]["items"] or [{}])[0].get("name"),
                    "with_advice": e.get("advice") is not None, "format": e.get("format", 2)})
    return out


def list_resumes() -> list[dict]:
    rows = db.select("resumes", owner_id=eq(_uid()), upload_state="eq.completed", order="created_at.desc",
                     select="id,file_name,mime_type,file_size_bytes,created_at,parsed_data")
    out = []
    for row in rows:
        kind = _MIME_EXT.get(row.get("mime_type") or "", "")
        out.append({**{k: v for k, v in row.items() if k != "parsed_data"},
                    "file_name": clean_file_name(row["file_name"], kind, row.get("created_at")),
                    "file_removed": bool((row.get("parsed_data") or {}).get("file_removed"))})
    return out


def delete_resume(resume_id: str) -> bool:
    wanted = _uuid(resume_id)
    row = db.one("resumes", id=eq(wanted), owner_id=eq(_uid()), select="id,storage_path") if wanted else None
    if row is None:
        return False
    try:
        deleted = db.rpc("delete_seeker_resume", actor=_uid(), resume=row["id"])
    except db.Refused as exc:
        if exc.code == "resume_in_use":
            raise ResumeInUse() from None
        raise
    if not deleted:
        return False
    db.remove(row["storage_path"])
    return True


# Coach runs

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
            "checkpoint": checkpoint, "reply": row["reply"], "receipt": row.get("receipt") or {}}


def latest_coach(entry_id: str) -> dict | None:
    entry = get_entry(entry_id)
    if entry is None:
        raise KeyError(entry_id)
    row = db.one("agent_runs", owner_id=eq(_uid()), agent="eq.career_coach",
                 source_analysis_id=eq(entry["id"]), order="started_at.desc,id.desc", select="id")
    return get_run(row["id"]) if row else None


def save_run(run: dict) -> None:
    from app.agents.store import StaleRun

    if run["version"] == 0:
        entry = _uuid(run["context"].get("entry_id") or "")
        analysis = get_entry(entry) if entry else None
        if analysis is None:
            raise db.Refused("analysis_not_available")
        db.insert("agent_runs", {
            "id": run["id"], "agent": run["agent"], "owner_id": _uid(), "goal": run["goal"], "status": run["status"],
            "context": _pack(run), "reply": run.get("reply"), "model_calls": run.get("model_calls", 0),
            "source_analysis_id": entry, "source_version": analysis["version"],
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


# Missions and practice

def get_mission(mission_id: str) -> dict | None:
    wanted = _uuid(mission_id)
    row = db.one("missions", id=eq(wanted), owner_id=eq(_uid()), select="*") if wanted else None
    if row is None:
        return None
    steps = db.select("mission_steps", mission_id=eq(row["id"]), order="n",
                      select="id,n,task,due,status,evidence,evidence_level")
    pack = row.get("practice") or {}
    if pack.get("state") == "ready":
        row = dict(row, practice=dict(pack, skills=[
            dict(item, tip=item.get("tip") or item.get("exercise") or
                 f"Use a short example to explain how you practised {item['skill']} and what you learned.")
            for item in pack["skills"]
        ]))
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


_PROFILE_DEFAULTS = {"headline": None, "summary": None, "skills": [], "languages": [], "language_levels": [],
                     "education": [], "experience": [], "certifications": [], "open_to_work": False,
                     "years_experience": None, "preferred_locations": []}


def get_profile() -> dict:
    row = db.one("seeker_profiles", user_id=eq(_uid()), select=",".join(_PROFILE_DEFAULTS))
    data = {key: (row or {}).get(key) if (row or {}).get(key) is not None else value
            for key, value in _PROFILE_DEFAULTS.items()}
    person = db.one("profiles", id=eq(_uid()), select="*") or {}
    data["name"] = person.get("full_name") or ""
    data["location"] = person.get("location") or ""
    return data


def skill_coverage(required: list[str]) -> dict:
    return db.rpc("seeker_skill_coverage", actor=_uid(), required=required)


def save_profile(changes: dict) -> dict:
    changes = dict(changes)
    if "skills" in changes:
        seen, cleaned = set(), []
        for raw in changes["skills"]:
            name = skills.canonical(raw)
            if name and name.lower() not in seen:
                seen.add(name.lower())
                cleaned.append(name)
        changes["skills"] = cleaned
    if "language_levels" in changes:
        seen, levels = set(), []
        for item in changes["language_levels"]:
            name = item["name"].strip()
            if not name or name.lower() in seen:
                continue
            seen.add(name.lower())
            levels.append({"name": name, "level": item.get("level")})
        changes["language_levels"] = levels
        changes["languages"] = [item["name"] for item in levels]
    if "certifications" in changes:
        changes["certifications"] = [
            {"name": item["name"].strip(), "issuer": (item.get("issuer") or "").strip() or None,
             "year": item.get("year")}
            for item in changes["certifications"] if item["name"].strip()]
    db.rpc("save_seeker_profile", actor=_uid(), changes=changes)
    return get_profile()


def profile_diff(analysis_id: str | None = None) -> dict:
    if analysis_id is None:
        row = db.one("resume_analyses", owner_id=eq(_uid()), state="eq.completed",
                     order="created_at.desc", select="id")
        analysis_id = row["id"] if row else None
    entry = get_entry(analysis_id) if analysis_id else None
    if entry is None:
        raise HTTPException(404, "Analysis not found.")
    saved = get_profile()
    extracted = dict(entry.get("profile_original") or entry.get("profile") or {})
    if isinstance(extracted.get("certifications"), list):
        extracted["certifications"] = [
            item if isinstance(item, dict) else {"name": str(item), "issuer": None, "year": None}
            for item in extracted["certifications"] if str(item).strip()]
    return {"analysis_id": entry["id"], "fields": [
        {"field": key, "saved": saved[key], "extracted": extracted[key]}
        for key in _PROFILE_DEFAULTS if key in extracted and saved[key] != extracted[key]]}


def list_missions() -> list[dict]:
    rows = db.select("missions", owner_id=eq(_uid()), order="created_at.desc", select="*")
    return [get_mission(row["id"]) for row in rows]


def step_done(mission_id: str, n: int, version: int) -> dict:
    mission = get_mission(mission_id)
    if mission is None:
        raise HTTPException(404, "Mission not found.")
    try:
        db.rpc("complete_mission_step", actor=_uid(), mission=mission["id"], step=n, expected_version=version)
    except db.Refused as exc:
        if exc.code == "stale_mission":
            raise HTTPException(409, "This plan changed. Refresh and try again.") from None
        if exc.code in {"unknown_step", "mission_not_owned"}:
            raise HTTPException(404, "Step not found.") from None
        raise
    return get_mission(mission["id"])
