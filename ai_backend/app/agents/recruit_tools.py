"""Recruiter tools. There is no hire or reject tool."""

import re

from pydantic import Field

from app.agents.tools import Args, NoArgs, Tool, ToolError, _entry, read_resume
from app.catalog.skillnames import _VENDORS, is_requirement, skill_aliases, skill_key, text_ngrams
from app.llm.profile_extract import from_dict
from app.matching import semantic
from app.matching.assess import _evidence, _work_text
from app.matching.roles import load_roles

_NICE = re.compile(r"\b(prefer|preferred|advantage|a plus|bonus|nice to have|good to have|desirable)\b", re.I)
_SKILL_GROUPS = ("market_core", "market_common", "tools", "essential")
_catalog_skills: list[str] = []


class SkillList(Args):
    skills: list[str] = Field(min_length=1, max_length=15, description="Skill names to check in the resume.")


class EvidenceRequest(Args):
    skill: str = Field(description="One required skill with no proof in the resume.")
    question: str = Field(description="One short, polite question asking the candidate for proof of this skill.")


class Report(Args):
    summary: str = Field(description="Three short sentences for the recruiter. Facts only, no hiring advice.")


_POINTS = {"documented": 1, "verified": 1, "self_reported": 0.5}


def match_percent(rows: list[dict]) -> int | None:
    # Count a listed-only skill as half and a skill shown at work in full.
    if not rows:
        return None
    # A close match counts only when an admin set a credit for it.
    extra = semantic.credit() if any(r.get("related") for r in rows) else 0
    return round(100 * sum(_POINTS.get(r["evidence_level"], 0) or (extra if r.get("related") else 0)
                           for r in rows) / len(rows))


def strict_aliases(name: str) -> set[str]:
    # Match the full name, so "sql server" does not match on "sql" alone.
    core = [w for w in skill_key(name).split() if w not in _VENDORS]
    return {a for a in skill_aliases(name) if len(a.split()) >= len(core)}


def _skills() -> list[str]:
    if not _catalog_skills:
        names = {s["name"] for r in load_roles() for key in _SKILL_GROUPS for s in r["skills"].get(key) or []
                 if isinstance(s, dict) and s.get("name") and is_requirement(s["name"])}
        _catalog_skills.extend(sorted(names, key=len, reverse=True))
    return _catalog_skills


def read_application(ctx: dict, a: NoArgs) -> tuple[dict, str]:
    job = ctx["job"]
    out = {"job_title": job["title"], "description": job["description"][:1500], "listed_skills": job.get("skills", [])}
    return out, f"{job['title']}, {len(job.get('skills', []))} listed skills"


def extract_job_skills(ctx: dict, a: NoArgs) -> tuple[dict, str]:
    job = ctx["job"]
    # 1. Start from the skills the recruiter listed
    required, nice = list(dict.fromkeys(job.get("skills", []))), []
    taken = set().union(*(strict_aliases(n) for n in required)) if required else set()
    # 2. Scan each sentence of the description
    for line in re.split(r"[\n.;]", job["description"]):
        # Skip contact lines, because they never name a skill.
        if re.search(r"\[[A-Z ]+\]", line):
            continue
        grams, used = text_ngrams(line), set()
        # 3. Try exact names first, then the longest
        order = sorted(_skills(), key=lambda n: (skill_key(n) not in grams, -len(n)))
        for name in order:
            aliases = strict_aliases(name)
            hits = {h for h in aliases & grams if not set(h.split()) <= used}
            # Skip "power" when "power bi" already took that word.
            if not hits or aliases & taken:
                continue
            # 4. Sort the skill into required or nice to have
            (nice if _NICE.search(line) else required).append(name)
            taken |= aliases
            used |= {w for h in hits for w in h.split()}
    if not required and not nice:
        raise ToolError("No known skills found in the job description. Ask the recruiter to list the skills.")
    return {"required": required[:12], "nice_to_have": nice[:6]}, f"{len(required)} required, {len(nice)} nice to have"


def check_evidence(ctx: dict, a: SkillList) -> tuple[dict, str]:
    e = _entry(ctx)
    profile, md = from_dict(e["profile"]), e["clean_markdown"]
    at_work = text_ngrams(_work_text(profile, md))
    rows = []
    # 1. Grade each skill from the resume
    for skill in a.skills:
        aliases = strict_aliases(skill)
        proof = _evidence(aliases, profile, md)
        level = "documented" if aliases & at_work else ("self_reported" if proof else "missing")
        rows.append({"skill": skill, "evidence_level": level, "proof": proof["text"] if proof else None,
                     "source": proof["where"] if proof else None})
    # 2. Look for close matches to missing skills
    close = semantic.close_matches([r["skill"] for r in rows if r["evidence_level"] == "missing"], profile, md)
    for row in rows:
        if row["skill"] in close:
            row["related"] = close[row["skill"]]
    counts = {k: sum(r["evidence_level"] == k for r in rows) for k in ("documented", "self_reported", "missing")}
    # 3. Merge with earlier checks instead of replacing them
    merged = {r["skill"]: r for r in (ctx.get("evidence") or {}).get("skills", [])} | {r["skill"]: r for r in rows}
    return ({"skills": list(merged.values())},
            f"{counts['documented']} documented, {counts['self_reported']} self-reported, {counts['missing']} missing")


def check_request(ctx: dict, a: EvidenceRequest) -> None:
    from app.core import scope
    from app.db import recruiter_store, supabase as db

    if scope.current():
        recruiter_store.application(ctx["application_id"], ctx["company_id"])
        if not db.rpc("contact_preparation_allowed", actor=scope.owner(), application=ctx["application_id"]):
            raise ToolError("A candidate question needs an active admin rule. An admin has been notified. Build the private report with the available evidence.")
    if ctx.get("evidence_asked"):
        raise ToolError("The candidate was already asked once. Build the report with what you have.")


def check_report(ctx: dict, a: Report) -> None:
    checked = {r["skill"] for r in (ctx.get("evidence") or {}).get("skills", [])}
    wanted = set((ctx.get("requirements") or {}).get("required") or ctx["job"].get("skills", []))
    if not checked:
        raise ToolError("Check the evidence first.")
    if wanted - checked:
        raise ToolError(f"Check these required skills first: {', '.join(sorted(wanted - checked))}.")


def build_report(ctx: dict, a: Report) -> tuple[dict, str]:
    # 1. Take the skill rows from the evidence check
    rows = (ctx.get("evidence") or {}).get("skills", [])
    reply = ctx.get("candidate_reply")
    summary = a.summary
    # 2. Let the candidate's reply override the resume row
    if reply and reply.get("consent") and reply.get("evidence_level"):
        rows = [dict(row, evidence_level=reply["evidence_level"],
                     proof=reply["reply"] or "A link was shared and stored without opening it.",
                     proof_source="candidate_reply", link_shared=bool(reply.get("link")))
                if strict_aliases(row["skill"]) & strict_aliases(reply["skill"]) else dict(row) for row in rows]
        summary = "; ".join(f"{row['skill']}: {row['evidence_level']}" for row in rows) + ". Candidate evidence is not graded."
    # 3. Build the report without the private link
    report = {"job": ctx["job"]["title"], "skills": rows,
              "candidate_reply": {k: v for k, v in reply.items() if k != "link"} if reply else None,
              "summary": summary, "note": "Evidence report only. The recruiter makes the decision.",
              "private": {"link": reply.get("link")} if reply else {}}
    return report, f"report ready: {len(rows)} skills, reply {'included' if ctx.get('candidate_reply') else 'none'}"


RECRUIT_TOOLS = [
    Tool("read_application", "Read the job and the application.", NoArgs, read_application),
    Tool("read_resume", "Read the applicant's analysed resume: skills and years of experience.", NoArgs, read_resume),
    Tool("extract_job_skills", "Find the required and nice-to-have skills in the job description.", NoArgs, extract_job_skills,
         keep="requirements"),
    Tool("check_evidence", "For each skill, say whether the resume proves it at work, only lists it, or lacks it.",
         SkillList, check_evidence, keep="evidence"),
    Tool("request_evidence", "Ask the candidate for proof of one missing skill. A recruiter must approve first.",
         EvidenceRequest, None, "approval", check=check_request),
    Tool("build_report", "Finish with an evidence report for the recruiter.", Report, build_report, finishes=True,
         keep="report", check=check_report),
]
