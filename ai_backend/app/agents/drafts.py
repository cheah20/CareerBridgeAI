import re

from app.agents import writing
from app.agents.recruit_tools import _skills, strict_aliases
from app.catalog.skillnames import text_ngrams
from app.db import seeker_store
from app.db import supabase as db
from app.db.supabase import eq


def _evidence(entry: dict, skill: str) -> str:
    rows = (entry.get("assessment") or {}).get("skills_detail") or []
    used = any(r.get("found") == "work" and str(r.get("name", "")).strip().lower() == skill.strip().lower() for r in rows)
    return "work" if used else "listed"


def unsupported(draft: str, owned: list[str], candidates: list[str]) -> list[str]:
    text = draft
    for skill in candidates:
        clause = "I have not yet shown " + skill + " in my resume"
        text = re.sub(r"(?<![\w])" + re.escape(clause) + r"(?=[.,;!?]|$)", "", text)
    if writing.unsupported_experience(text) or writing.unsupported_wording(text, owned):
        return ["unsupported experience"]
    # Owned names go first so "Data Visualization" is not read as a claim to "Visualization".
    for skill in sorted(owned, key=len, reverse=True):
        text = re.sub(r"(?<!\w)" + re.escape(skill) + r"(?!\w)", " ", text, flags=re.I)
    grams = text_ngrams(text)
    known = set().union(*(strict_aliases(s) for s in owned)) if owned else set()
    return sorted({s for s in candidates if strict_aliases(s) & grams and not strict_aliases(s) & known})


def run(task: dict, chat=None) -> dict | None:
    # 1. Load the job, profile and latest analysis
    job = db.one("jobs", id=eq(task["job_id"]), status="eq.published", select="title,description,required_skills,draft_version")
    profile = db.one("seeker_profiles", user_id=eq(task["owner_id"]), select="version")
    analysis = db.one("resume_analyses", owner_id=eq(task["owner_id"]), state="eq.completed",
                      order="created_at.desc,id.desc", select="id,version")
    # Skip when the profile changed, because a newer task will write the draft.
    if job is None or analysis is None or profile is None or profile["version"] != task["source_version"]:
        return None
    # 2. Read the skills the profile owns
    entry = seeker_store.get_entry(analysis["id"])
    owned = [s for s in ((entry or {}).get("profile") or {}).get("skills") or [] if isinstance(s, str)]
    if not owned:
        return None
    # 3. Write the draft and reject unsupported claims
    notes = f"{job.get('description') or ''}\nRequired skills: {', '.join(job.get('required_skills') or [])}"
    out = writing.prepare(analysis["id"], (job["title"] or "")[:120], notes[:1500], task["owner_id"], chat=chat)
    if not out["skills_used"] or unsupported(out["draft"], owned, _skills() + list(job.get("required_skills") or [])):
        return None
    # 4. Return the draft with its evidence
    claims = [{"skill": skill, "evidence": _evidence(entry, skill), "source": "your resume analysis"}
              for skill in out["skills_used"]]
    return {"analysis_id": analysis["id"], "analysis_version": analysis["version"], "job_version": job["draft_version"], "draft": out["draft"], "claims": claims,
            "missing_skills": out["missing_skills"][:10],
            "marker": "AI-assisted preparation" if out["receipt"]["model_used"] else "Prepared automatically"}
