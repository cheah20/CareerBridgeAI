"""Typed agent tools. Numbers come from here, never from the model."""

from collections.abc import Callable
from dataclasses import dataclass
from typing import Literal

from pydantic import BaseModel, Field

from app.llm.profile_extract import from_dict
from app.llm.redact import clean_profile
from app.services.resume_markdown import candidate_names
from app.matching.assess import assess
from app.matching.fit import LEVEL_LABELS
from app.matching.roles import UnknownRole, find_role, load_roles
from app.services import logbook

Level = Literal["entry", "junior", "mid", "senior", "lead"]


class ToolError(Exception):
    pass


class Args(BaseModel):
    why: str = Field("", description="One short sentence: why this tool is the right next step.")


class NoArgs(Args):
    pass


class FindRole(Args):
    query: str = Field(description="The job the user named, for example 'data analyst'.")


class MatchJob(Args):
    role_id: str = Field(description="A role id returned by find_role.")
    level: Level


class SkillGrowth(Args):
    role_id: str
    level: Level
    skills: list[str] = Field(min_length=1, max_length=6, description="Missing skills to try, one at a time.")


class AskUser(Args):
    question: str = Field(description="One short question.")


class PlanStep(BaseModel):
    task: str = Field(description="A concrete task, for example 'Build one SQL project on sales data'.")
    weeks: int = Field(ge=1, le=12)


class ProposePlan(Args):
    role_id: str
    level: Level
    steps: list[PlanStep] = Field(min_length=1, max_length=5)
    message: str = Field(description="Two short, kind sentences for the user: the coverage now, the skill to start with, "
                                     "and a closer role if the career model suggests one.")


@dataclass(frozen=True)
class Tool:
    name: str
    description: str
    args: type[Args]
    # None means the run pauses here.
    run: Callable[[dict, Args], tuple[dict, str]] | None
    pauses: str | None = None
    # Runs before a pause.
    check: Callable[[dict, Args], None] | None = None
    # False for tools that change data.
    retry_safe: bool = True
    # The run ends after this tool.
    finishes: bool = False
    # The brain saves the result under this context key.
    keep: str | None = None

    def schema(self) -> dict:
        return {"type": "function", "function": {"name": self.name, "description": self.description,
                                                  "parameters": self.args.model_json_schema()}}


def _entry(ctx: dict) -> dict:
    from app.core import scope
    from app.db import recruiter_store

    if scope.current() and scope.current().role == "recruiter":
        entry = recruiter_store.entry_for_application(ctx["application_id"], ctx["company_id"])
    else:
        entry = logbook.get_entry(ctx["entry_id"])
    if entry is None:
        raise ToolError("The resume could not be found.")
    if not entry.get("profile"):
        raise ToolError("This resume was read without AI, so its skills are not available. Ask the user to analyse it again.")
    names = candidate_names(entry.get("markdown", ""))
    return dict(entry, profile=clean_profile(entry["profile"], names))


def _role(role_id: str) -> dict:
    role = next((r for r in load_roles() if r["id"] == role_id), None)
    if role is None:
        raise ToolError(f"Unknown role id '{role_id}'. Call find_role first.")
    return role


def read_resume(ctx: dict, a: NoArgs) -> tuple[dict, str]:
    e = _entry(ctx)
    p = e["profile"]
    skills = p.get("skills", [])
    out = {"skills": skills, "soft_skills": p.get("soft_skills", []), "total_years": e["assessment"].get("total_years")}
    return out, f"{len(skills)} skills found"


def classify_career(ctx: dict, a: NoArgs) -> tuple[dict, str]:
    items = _entry(ctx)["directions"].get("items", [])[:3]
    if not items:
        raise ToolError("The career model gave no directions for this resume.")
    out = {"directions": [{"name": i["name"], "probability": round(i["probability"], 2)} for i in items]}
    return out, f"Top direction: {items[0]['name']} ({items[0]['probability']:.2f})"


def find_role_tool(ctx: dict, a: FindRole) -> tuple[dict, str]:
    try:
        role = find_role(a.query)
        matches = [role]
    except UnknownRole:
        words = [w for w in a.query.lower().split() if len(w) > 2]
        matches = [r for r in load_roles() if all(w in (r["title"] + " " + " ".join(r["aka"])).lower() for w in words)][:5]
    if not matches:
        raise ToolError(f"No role matches '{a.query}'. Ask the user for another job title.")
    out = {"roles": [{"id": r["id"], "title": r["title"], "field": r["field"]} for r in matches]}
    return out, ", ".join(r["title"] for r in matches[:3])


def match_job(ctx: dict, a: MatchJob) -> tuple[dict, str]:
    e, role = _entry(ctx), _role(a.role_id)
    r = assess(from_dict(e["profile"]), e["clean_markdown"], role, a.level)
    out = {"role": role["title"], "level": LEVEL_LABELS[a.level], "coverage": r.score, "label": r.label,
           "have": r.core_found, "missing": r.core_missing[:8], "note": "Skill coverage, not a chance of being hired."}
    missing = ", ".join(r.core_missing[:2])
    return out, f"{r.score}% coverage" + (f", missing {missing}" if missing else "")


def skill_growth(ctx: dict, a: SkillGrowth) -> tuple[dict, str]:
    e, role = _entry(ctx), _role(a.role_id)
    base = assess(from_dict(e["profile"]), e["clean_markdown"], role, a.level).score
    gains = []
    for skill in a.skills:
        profile = dict(e["profile"], skills=list(e["profile"].get("skills", [])) + [skill])
        gains.append({"skill": skill, "gain": assess(from_dict(profile), e["clean_markdown"], role, a.level).score - base})
    gains.sort(key=lambda g: -g["gain"])
    out = {"now": base, "gains": gains, "note": "Hypothetical skills. Nothing is added to the real profile."}
    return out, ", ".join(f"{g['skill']} +{g['gain']}" for g in gains[:3])


def check_plan(ctx: dict, a: ProposePlan) -> None:
    _role(a.role_id)


def coverage(ctx: dict, role_id: str, level: str) -> int:
    e = _entry(ctx)
    return assess(from_dict(e["profile"]), e["clean_markdown"], _role(role_id), level).score


COACH_TOOLS = [
    Tool("read_resume", "Read the user's analysed resume: skills, soft skills and years of experience.", NoArgs, read_resume),
    Tool("classify_career", "The career model's top three directions for this resume, with probabilities.", NoArgs, classify_career),
    Tool("find_role", "Turn a job the user named into role ids from the CareerBridge catalogue.", FindRole, find_role_tool),
    Tool("match_job", "Skill coverage of the resume for a role and level, with the missing skills.", MatchJob, match_job),
    Tool("simulate_skill_growth", "Try adding missing skills one at a time and see how much each raises the coverage.",
         SkillGrowth, skill_growth),
    Tool("ask_user", "Ask the user one short question when essential information is missing.", AskUser, None, "user"),
    Tool("propose_plan", "Propose a short weekly plan. The user must confirm it before it is saved.", ProposePlan, None, "plan",
         check=check_plan),
]
