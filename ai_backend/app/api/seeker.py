"""The signed-in job seeker's routes: the testing-mode handlers again, saved in Supabase for that person."""

from typing import Annotated

from fastapi import APIRouter, Depends, HTTPException, status

from app.agents import worker
from app.api import agents, testing
from app.core import scope
from app.core.security import require_role
from app.db import seeker_store
from app.schemas.user import CurrentUser, UserRole


async def signed_in_seeker(user: Annotated[CurrentUser, Depends(require_role(UserRole.JOB_SEEKER))]) -> None:
    # async on purpose: the scope must be set in the request's own context
    scope.enter(scope.Scope(str(user.id), user.role))


async def signed_in_admin(user: Annotated[CurrentUser, Depends(require_role(UserRole.ADMIN))]) -> None:
    scope.enter(scope.Scope(str(user.id), user.role))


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


@router.get("/resumes")
def resumes() -> list[dict]:
    return seeker_store.list_resumes()


@router.delete("/resumes/{resume_id}")
def delete_resume(resume_id: str) -> dict:
    if not seeker_store.delete_resume(resume_id):
        raise HTTPException(status.HTTP_404_NOT_FOUND, "Resume not found.")
    return {"deleted": True}


admin_router = APIRouter(prefix="/admin/agents", tags=["admin"], dependencies=[Depends(signed_in_admin)])


@admin_router.post("/tick")
def tick() -> dict:
    return worker.run_due()
