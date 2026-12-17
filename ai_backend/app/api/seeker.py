from typing import Annotated, Literal

from fastapi import APIRouter, Depends, HTTPException, Response, status

from pydantic import BaseModel, ConfigDict, Field

from app.agents import worker
from app.api import agents, testing
from app.core import scope
from app.core.security import require_role, require_super_admin
from app.db import seeker_store
from app.matching.fit import requirements_for
from app.matching.roles import load_roles
from app.schemas.user import CurrentUser, UserRole
from app.services import skills


async def signed_in_seeker(user: Annotated[CurrentUser, Depends(require_role(UserRole.JOB_SEEKER))]):
    with scope.use(scope.Scope(str(user.id), user.role)):
        yield


async def signed_in_admin(user: Annotated[CurrentUser, Depends(require_role(UserRole.ADMIN))]):
    with scope.use(scope.Scope(str(user.id), user.role)):
        yield


async def signed_in_super_admin(user: Annotated[CurrentUser, Depends(require_super_admin)]):
    with scope.use(scope.Scope(str(user.id), user.role)):
        yield


_ANALYSIS = {"/catalog", "/tasks", "/tasks/{task_id}", "/usage", "/logbook", "/logbook/{entry_id}",
             "/logbook/{entry_id}/advice", "/logbook/{entry_id}/whatif", "/logbook/{entry_id}/profile",
             "/logbook/{entry_id}/feedback"}
_AGENTS = {"/coach", "/runs/{run_id}", "/runs/{run_id}/reply", "/runs/{run_id}/revise", "/runs/{run_id}/confirm",
           "/missions/{mission_id}/practice", "/missions/{mission_id}/practice/{skill:path}/done",
           "/entries/{entry_id}/draft"}


def _mirror(source: APIRouter, keep: set[str], prefix: str) -> APIRouter:
    out = APIRouter(prefix=prefix, tags=["seeker"], dependencies=[Depends(signed_in_seeker)])
    for route in source.routes:
        path = route.path[len(source.prefix):]
        if path in keep:
            out.add_api_route(path, route.endpoint, methods=sorted(route.methods))
    return out


router = _mirror(testing.router, _ANALYSIS, "/seeker")
agent_router = _mirror(agents.router, _AGENTS, "/seeker/agents")


@agent_router.get("/entries/{entry_id}/coach")
def restore_coach(entry_id: str) -> dict:
    try:
        run = seeker_store.latest_coach(entry_id)
    except KeyError:
        raise HTTPException(status.HTTP_404_NOT_FOUND, "Analysis not found.") from None
    mission_id = run["context"].get("mission_id") if run else None
    return {"run": agents._public(run) if run else None,
            "mission": seeker_store.get_mission(mission_id) if mission_id else None}


@router.get("/resumes")
def resumes() -> list[dict]:
    return seeker_store.list_resumes()


@router.delete("/resumes/{resume_id}")
def delete_resume(resume_id: str) -> dict:
    try:
        deleted = seeker_store.delete_resume(resume_id)
    except seeker_store.ResumeInUse:
        raise HTTPException(409, "This resume is used by a coach session or saved plan. Keep it while that preparation is saved.") from None
    if not deleted:
        raise HTTPException(status.HTTP_404_NOT_FOUND, "Resume not found.")
    return {"deleted": True}


admin_router = APIRouter(prefix="/admin/agents", tags=["admin"], dependencies=[Depends(signed_in_super_admin)])


@admin_router.post("/tick")
def tick() -> dict:
    return worker.run_due()


class LanguageLevel(BaseModel):
    model_config = ConfigDict(extra="forbid")

    name: str = Field(min_length=1, max_length=60)
    level: Literal["Basic", "Conversational", "Professional", "Native"] | None = None


class Certification(BaseModel):
    model_config = ConfigDict(extra="forbid")

    name: str = Field(min_length=1, max_length=120)
    issuer: str | None = Field(default=None, max_length=120)
    year: int | None = Field(default=None, ge=1900, le=2100)


class SavedProfile(BaseModel):
    model_config = ConfigDict(extra="forbid")

    headline: str | None = Field(default=None, max_length=200)
    summary: str | None = Field(default=None, max_length=5000)
    skills: list[str] = Field(default_factory=list, max_length=100)
    languages: list[str] = Field(default_factory=list, max_length=15)
    language_levels: list[LanguageLevel] = Field(default_factory=list, max_length=15)
    education: list[dict] = Field(default_factory=list, max_length=20)
    experience: list[dict] = Field(default_factory=list, max_length=50)
    certifications: list[Certification] = Field(default_factory=list, max_length=30)
    open_to_work: bool = False
    years_experience: float | None = Field(default=None, ge=0, le=999)
    preferred_locations: list[str] = Field(default_factory=list, max_length=30)


class StepDone(BaseModel):
    version: int = Field(ge=1)


@router.get("/missions")
def missions() -> list[dict]:
    return seeker_store.list_missions()


@router.post("/missions/{mission_id}/steps/{n}/done")
def step_done(mission_id: str, n: int, body: StepDone) -> dict:
    return seeker_store.step_done(mission_id, n, body.version)


@router.get("/profile")
def profile() -> dict:
    return seeker_store.get_profile()


@router.get("/skills")
def skill_catalog(response: Response) -> dict:
    response.headers["Cache-Control"] = "private, max-age=86400"
    return skills.catalog()


@router.get("/twin/{role_id}")
def twin(role_id: str) -> dict:
    role = next((item for item in load_roles() if item["id"] == role_id), None)
    if role is None:
        raise HTTPException(404, "Target job not found.")
    required = [name for name, _, _ in requirements_for(role, "junior")]
    return seeker_store.skill_coverage(required)


@router.put("/profile")
def save_profile(body: SavedProfile) -> dict:
    return seeker_store.save_profile(body.model_dump(exclude_unset=True))


@router.get("/profile/diff")
def profile_diff(analysis_id: str | None = None) -> dict:
    return seeker_store.profile_diff(analysis_id)


@router.get("/logbook/{entry_id}/xray")
def xray(entry_id: str, response: Response) -> dict:
    from app.db import supabase as db
    from app.services.xray import prepare

    entry = seeker_store.get_entry(entry_id)
    if entry is None:
        raise HTTPException(404, "Analysis not found.")
    resume = db.one("resumes", id=db.eq(entry["resume_id"]), owner_id=db.eq(seeker_store._uid()),
                    upload_state="eq.completed", select="storage_path,parsed_data")
    if resume is None or (resume.get("parsed_data") or {}).get("file_removed"):
        raise HTTPException(404, "Resume not found.")
    response.headers["Cache-Control"] = "no-store"
    return prepare(db.download(resume["storage_path"]), entry)
