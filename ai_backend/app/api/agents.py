"""Testing mode agent api (local only)."""

from datetime import UTC, date, datetime
from typing import Annotated, Literal

from fastapi import APIRouter, Body, Depends, HTTPException, status

from app.agents import (coach, digest, events, heartbeat, job_check, orchestrator, practice, recruitment, store,
                        worker, writing)
from app.agents.orchestrator import WrongState
from app.agents.store import StaleRun
from app.api.testing import TESTER_ID, local_only
from app.core import scope
from app.core.config import get_settings

router = APIRouter(prefix="/testing/agents", tags=["agents"], dependencies=[Depends(local_only)])


def _public(run: dict) -> dict:
    # tool results in the context stay on the server for signed-in users
    hidden = {"checkpoint", "context"} if scope.current() else {"checkpoint"}
    return {k: v for k, v in run.items() if k not in hidden} | {"waiting_for": run["checkpoint"]["waiting_for"],
                                                                 "draft": run["checkpoint"]["draft"]}


def _get(run_id: str) -> dict:
    run = store.get_run(run_id)
    if run is None:
        raise HTTPException(status.HTTP_404_NOT_FOUND, "Run not found.")
    return run


@router.post("/coach")
def start_coach(entry_id: Annotated[str, Body()], goal: Annotated[str, Body(min_length=3, max_length=300)],
                fail_once: Annotated[str | None, Body()] = None) -> dict:
    try:
        return _public(coach.start(entry_id, goal, scope.owner(), fail_once))
    except KeyError:
        raise HTTPException(status.HTTP_404_NOT_FOUND, "Resume not found in the logbook.")


def _conflict(exc: Exception) -> HTTPException:
    if isinstance(exc, StaleRun):
        return HTTPException(status.HTTP_409_CONFLICT, "This run was changed by another request. Reload it and try again.")
    return HTTPException(status.HTTP_409_CONFLICT, str(exc))


@router.post("/runs/{run_id}/reply")
def reply(run_id: str, text: Annotated[str, Body(embed=True, min_length=1, max_length=500)]) -> dict:
    _get(run_id)
    try:
        with store.locked(run_id):
            run = _get(run_id)
            answer = recruitment.reply if run["agent"] == "recruitment" else coach.reply
            return _public(answer(run, text))
    except (WrongState, StaleRun) as exc:
        raise _conflict(exc)


@router.post("/runs/{run_id}/revise")
def revise(run_id: str, text: Annotated[str, Body(embed=True, min_length=1, max_length=500)]) -> dict:
    _get(run_id)
    try:
        with store.locked(run_id):
            return _public(coach.revise(_get(run_id), text))
    except (WrongState, StaleRun) as exc:
        raise _conflict(exc)


@router.post("/runs/{run_id}/confirm")
def confirm(run_id: str) -> dict:
    _get(run_id)
    try:
        with store.locked(run_id):
            run = _get(run_id)
            if run["agent"] != "career_coach":
                raise WrongState("Only a coach run has a plan to confirm.")
            mission = orchestrator.confirm_plan(run)
    except (WrongState, StaleRun) as exc:
        raise _conflict(exc)
    if scope.current():
        worker.kick()
    return {"run": _public(run), "mission": mission}


@router.get("/runs")
def runs() -> list[dict]:
    return store.list_runs()


@router.get("/runs/{run_id}")
def run(run_id: str) -> dict:
    return _public(_get(run_id))


@router.post("/recruitment")
def start_recruitment(entry_id: Annotated[str, Body()], job_title: Annotated[str, Body(min_length=2, max_length=120)],
                      job_description: Annotated[str, Body(min_length=20, max_length=6000)],
                      skills: Annotated[list[str], Body(max_length=20)] = []) -> dict:
    # a recruiter starts this by hand; /events/apply is the event path
    job = {"title": job_title, "description": job_description, "skills": skills}
    try:
        return _public(recruitment.start(entry_id, job, TESTER_ID))
    except KeyError:
        raise HTTPException(status.HTTP_404_NOT_FOUND, "Resume not found in the logbook.")


@router.post("/runs/{run_id}/approve")
def approve(run_id: str, approve: Annotated[bool, Body(embed=True)]) -> dict:
    _get(run_id)
    try:
        with store.locked(run_id):
            return _public(recruitment.decide(_get(run_id), approve, "recruiter"))
    except (WrongState, StaleRun) as exc:
        raise _conflict(exc)


@router.post("/runs/{run_id}/candidate")
def candidate(run_id: str, reply: Annotated[str, Body(max_length=1000)] = "",
              link: Annotated[str | None, Body(max_length=300)] = None,
              declined: Annotated[bool, Body()] = False) -> dict:
    _get(run_id)
    try:
        with store.locked(run_id):
            return _public(recruitment.candidate_reply(_get(run_id), reply, link, declined))
    except (WrongState, StaleRun) as exc:
        raise _conflict(exc)
    except ValueError as exc:
        raise HTTPException(status.HTTP_422_UNPROCESSABLE_ENTITY, str(exc))


@router.post("/runs/{run_id}/expire")
def expire(run_id: str) -> dict:
    _get(run_id)
    try:
        with store.locked(run_id):
            return _public(recruitment.expire(_get(run_id)))
    except (WrongState, StaleRun) as exc:
        raise _conflict(exc)



@router.post("/events/tick")
def tick(today: Annotated[date | None, Body(embed=True)] = None) -> dict:
    now = datetime.combine(today, datetime.min.time(), UTC) if today else datetime.now(UTC)
    # waits for a running heartbeat cycle instead of overlapping it
    return heartbeat.tick(now, expire=True, wait=True)


@router.get("/heartbeat")
def heartbeat_status() -> dict:
    return heartbeat.status()


@router.put("/heartbeat")
def heartbeat_switch(on: Annotated[bool, Body(embed=True)]) -> dict:
    was = heartbeat.status()["on"]
    if on:
        heartbeat.start(heartbeat.status()["interval"] or get_settings().agent_heartbeat_seconds or 30)
    else:
        heartbeat.stop()
    # only a real change by the admin goes in the digest, not server restarts
    if heartbeat.status()["on"] != was:
        heartbeat.record_switch(heartbeat.status()["on"])
    return heartbeat.status()


@router.get("/notifications")
def notifications() -> list[dict]:
    return events.notifications(TESTER_ID)


@router.put("/settings")
def settings(coach_on: Annotated[bool | None, Body()] = None,
             job_alerts: Annotated[bool | None, Body()] = None) -> dict:
    return events.save_settings(TESTER_ID, coach_on, job_alerts)


@router.post("/events/apply")
def apply(entry_id: Annotated[str, Body()], job_title: Annotated[str, Body(min_length=2, max_length=120)],
          skills: Annotated[list[str], Body(min_length=1, max_length=20)],
          job_description: Annotated[str, Body(max_length=6000)] = "") -> dict:
    job = {"title": job_title, "description": job_description, "skills": skills}
    try:
        result = events.apply(entry_id, job, TESTER_ID)
        result["run"] = _public(result["run"])
        return result
    except KeyError:
        raise HTTPException(status.HTTP_404_NOT_FOUND, "Resume not found in the logbook.")


@router.get("/recruitment/ready")
def ready() -> list[dict]:
    return events.ready(TESTER_ID)


@router.get("/missions/{mission_id}/practice")
def practice_pack(mission_id: str) -> dict:
    try:
        pack = practice.get(mission_id)
        if scope.current() and pack.get("state") == "preparing":
            worker.kick()
        return pack
    except KeyError:
        raise HTTPException(404, "Practice pack not found.")


@router.post("/missions/{mission_id}/practice/{skill:path}/done")
def practice_done(mission_id: str, skill: str) -> dict:
    try:
        return practice.done(mission_id, skill)
    except KeyError:
        raise HTTPException(404, "Practice skill not found.")


@router.get("/digest")
def away_digest(viewer: Literal["seeker", "admin"]) -> dict:
    return digest.get(viewer, TESTER_ID)


@router.post("/digest/read")
def read_digest(viewer: Literal["seeker", "admin"]) -> dict:
    return digest.mark_read(viewer)


@router.post("/jobs/check")
def check_job(draft: job_check.JobDraft) -> dict:
    return job_check.check(draft)


@router.post("/entries/{entry_id}/draft")
def writing_draft(entry_id: str, job_title: Annotated[str, Body(max_length=120)] = "",
                  job_notes: Annotated[str, Body(max_length=1500)] = "") -> dict:
    try:
        return writing.prepare(entry_id, job_title, job_notes, scope.owner())
    except KeyError:
        raise HTTPException(404, "Resume not found in the logbook.")


@router.post("/jobs/publish")
def publish_job(title: Annotated[str, Body(min_length=2, max_length=120)],
                description: Annotated[str, Body(min_length=20, max_length=6000)],
                required_skills: Annotated[list[str], Body(max_length=20)]) -> dict:
    return events.publish(title, description, required_skills)
