import socket
from types import SimpleNamespace
from uuid import uuid4

import httpx
import pytest
from fastapi import FastAPI, HTTPException
from fastapi.testclient import TestClient

from app.agents import auto_reports, drafts, orchestrator, worker
from app.api import admin
from app.core import scope
from app.core.errors import register_error_handlers
from app.core.security import get_current_user
from app.db import supabase as db
from app.schemas.user import CurrentUser, UserRole
from tests.test_jobs_api import journey  # noqa: F401  the shared fake database

ENTRY = {"profile": {"skills": ["SQL", "Excel"]},
         "assessment": {"skills_detail": [{"name": "SQL", "found": "work"}, {"name": "Excel", "found": "listed"}]}}


def uid():
    return str(uuid4())


@pytest.fixture
def source(monkeypatch):
    rows = {"jobs": {"title": "Data analyst", "description": "Build reports", "required_skills": ["SQL", "Python"], "draft_version": 2},
            "resume_analyses": {"id": "analysis-1", "version": 1}, "seeker_profiles": {"version": 4},
            "draft": "Dear hiring team, I have used SQL at work and I have learned Excel."}
    seen = []

    def one(table, **params):
        seen.append((table, params))
        return rows.get(table)

    def prepare(entry_id, title, notes, user_id, chat=None):
        assert scope.current().user_id == user_id == "seeker-1"
        assert entry_id == "analysis-1" and title == "Data analyst" and "SQL, Python" in notes
        return {"draft": rows["draft"], "skills_used": rows.get("used", ["SQL", "Excel"]), "missing_skills": ["Python"],
                "receipt": {"model_used": rows.get("model", False)}}

    monkeypatch.setattr(db, "one", one)
    monkeypatch.setattr(drafts.seeker_store, "get_entry", lambda entry_id: ENTRY)
    monkeypatch.setattr(drafts.writing, "prepare", prepare)
    monkeypatch.setattr(drafts, "_skills", lambda: ["SQL", "Excel", "Python", "Kubernetes"])
    return SimpleNamespace(rows=rows, seen=seen)


def test_a_draft_names_where_each_skill_came_from_and_is_honest_about_the_model(source):
    task = {"id": uid(), "owner_id": "seeker-1", "job_id": "job-1", "source_version": 4}
    with scope.use(scope.Scope("seeker-1", "job_seeker")):
        result = drafts.run(task)
    assert result["analysis_id"] == "analysis-1"
    assert result["job_version"] == 2
    assert result["analysis_version"] == 1
    assert result["claims"] == [{"skill": "SQL", "evidence": "work", "source": "your resume analysis"},
                                {"skill": "Excel", "evidence": "listed", "source": "your resume analysis"}]
    assert result["missing_skills"] == ["Python"]
    assert result["marker"] == "Prepared automatically"
    assert ("jobs", {"id": "eq.job-1", "status": "eq.published", "select": "title,description,required_skills,draft_version"}) in source.seen
    # the profile and the analysis are always the owner's own
    assert source.seen[1][1]["user_id"] == "eq.seeker-1" and source.seen[2][1]["owner_id"] == "eq.seeker-1"
    source.rows["model"] = True
    with scope.use(scope.Scope("seeker-1", "job_seeker")):
        assert drafts.run(task)["marker"] == "AI-assisted preparation"


@pytest.mark.parametrize("missing", ["jobs", "resume_analyses", "seeker_profiles"])
def test_no_draft_for_a_closed_job_or_a_seeker_without_an_analysis(source, missing):
    source.rows[missing] = None
    with scope.use(scope.Scope("seeker-1", "job_seeker")):
        assert drafts.run({"id": uid(), "owner_id": "seeker-1", "job_id": "job-1", "source_version": 4}) is None


@pytest.mark.parametrize("change", [
    {"draft": "Dear hiring team, I have used SQL and Kubernetes at work."},
    {"draft": "Dear hiring team, I build Python services every day."},
    {"used": []},
    {"seeker_profiles": {"version": 5}},
])
def test_a_draft_that_claims_an_unowned_skill_or_comes_from_an_old_profile_is_dropped(source, change):
    source.rows.update(change)
    with scope.use(scope.Scope("seeker-1", "job_seeker")):
        assert drafts.run({"id": uid(), "owner_id": "seeker-1", "job_id": "job-1", "source_version": 4}) is None


def test_the_fallback_may_name_a_missing_skill_only_as_not_shown_yet(source):
    source.rows["draft"] = "Dear hiring team, I have used SQL at work.\n\nI have not yet shown Python in my resume."
    with scope.use(scope.Scope("seeker-1", "job_seeker")):
        assert drafts.run({"id": uid(), "owner_id": "seeker-1", "job_id": "job-1", "source_version": 4}) is not None


def test_the_worker_hands_a_draft_to_the_database_check(monkeypatch):
    actor, task_id, token = uid(), uid(), uid()
    task = {"id": task_id, "owner_id": actor, "action": "draft", "job_id": uid(), "claim_token": token, "attempts": 1}
    completed = []

    def send(method, path, **kwargs):
        if path == "/rest/v1/agent_tasks":
            assert kwargs["params"]["action"] == "in.(practice,scout,draft)"
            return httpx.Response(200, json=[{"id": task_id}] if kwargs["params"]["state"] == "eq.pending" else [])
        if path.endswith("claim_agent_task"):
            return httpx.Response(200, json=[task])
        if path.endswith("complete_agent_task"):
            completed.append(kwargs["json"])
            return httpx.Response(200, json=True)
        if path.endswith("retry_agent_task"):
            completed.append(("retry", kwargs["json"]["error_code"]))
            return httpx.Response(200, json=True)
        raise AssertionError(path)

    monkeypatch.setattr(db, "_send", send)
    monkeypatch.setitem(worker._HANDLERS, "draft", lambda t, chat=None: {"draft": "x", "owner": scope.current().user_id})
    try:
        assert worker.run_due() == {"claimed": 1, "done": 1, "retry": 0}
        assert completed == [{"task": task_id, "token": token, "result": {"draft": "x", "owner": actor}}]
        # the database refuses a claim outside the analysis or over the daily limit; the task is retried
        def refuse(method, path, **kwargs):
            if path.endswith("complete_agent_task"):
                raise db.Refused("invalid_output")
            return send(method, path, **kwargs)
        monkeypatch.setattr(db, "_send", refuse)
        completed.clear()
        assert worker.run_due() == {"claimed": 1, "done": 0, "retry": 1}
        assert completed == [("retry", "invalid_output")]
    finally:
        monkeypatch.undo()
    assert scope.current() is None


@pytest.fixture
def seeker_api(monkeypatch):
    users = {role: uid() for role in ("seeker", "other", "recruiter")}
    drafts_by_owner = {users["seeker"]: [{"id": uid(), "state": "ready", "draft": "Dear hiring team"}]}
    calls = []

    def send(method, path, **kwargs):
        calls.append(path)
        assert path == "/rest/v1/rpc/read_helper_drafts"
        body = kwargs["json"]
        rows = drafts_by_owner.get(body["actor"], [])
        if body["dismiss"]:
            row = next((r for r in rows if r["id"] == body["dismiss"]), None)
            if row is None:
                raise db.Refused("draft_missing")
            row["state"] = "dismissed"
        return httpx.Response(200, json=[r for r in rows if r["state"] != "dismissed"])

    current = [None]

    async def user():
        if current[0] is None:
            raise HTTPException(401, "Login required.")
        role = UserRole.RECRUITER if current[0] == users["recruiter"] else UserRole.JOB_SEEKER
        return CurrentUser(id=current[0], email=None, role=role, account_status="active", access_token="")

    monkeypatch.setattr(socket.socket, "connect", lambda *a, **kw: pytest.fail("external connection"))
    monkeypatch.setattr(db, "_send", send)
    application = FastAPI()
    application.include_router(admin.router)
    register_error_handlers(application)
    application.dependency_overrides[get_current_user] = user
    client = TestClient(application)

    def request(method, path, who=None):
        current[0] = users.get(who)
        return client.request(method, path)
    return SimpleNamespace(request=request, users=users, drafts=drafts_by_owner, calls=calls)


def test_drafts_are_private_to_their_seeker_and_dismissing_is_owner_only(seeker_api):
    mine = seeker_api.drafts[seeker_api.users["seeker"]][0]["id"]
    assert seeker_api.request("GET", "/seeker/drafts", "seeker").json()[0]["id"] == mine
    assert seeker_api.request("GET", "/seeker/drafts", "other").json() == []
    assert seeker_api.request("POST", f"/seeker/drafts/{mine}/dismiss", "other").status_code == 404
    assert seeker_api.request("POST", f"/seeker/drafts/{mine}/dismiss", "seeker").json() == []
    calls = len(seeker_api.calls)
    assert seeker_api.request("GET", "/seeker/drafts", "recruiter").status_code == 403
    assert seeker_api.request("GET", "/seeker/drafts").status_code == 401
    assert seeker_api.request("POST", "/seeker/drafts/not-an-id/dismiss", "seeker").status_code == 422
    assert len(seeker_api.calls) == calls


def test_a_member_turns_on_reports_and_every_application_gets_a_rules_report(journey, monkeypatch):  # noqa: F811
    database, call, actors, c, _, a, _, _, _ = journey
    monkeypatch.setattr("app.agents.recruit_tools._skills", lambda: ["SQL"])

    def no_model(*args, **kwargs):
        raise AssertionError("the rules report never calls the model")

    monkeypatch.setattr(orchestrator, "advance", no_model)
    path = "/recruiter/company/auto-reports"
    assert call("GET", path, params={"company_id": c}).json()["enabled"] is False
    assert auto_reports.run() == 0
    assert call("PUT", path, "foreign", params={"company_id": c}, json={"enabled": True}).status_code == 404
    assert call("PUT", path, "job_seeker", params={"company_id": c}, json={"enabled": True}).status_code == 403
    assert call("PUT", path, params={"company_id": c}, json={"enabled": "yes"}).status_code == 422
    assert call("PUT", path, params={"company_id": c}, json={"enabled": True}).json()["by_me"] is True
    assert auto_reports.run() == 1
    run = database.tables["agent_runs"][0]
    assert run["application_id"] == a and run["owner_id"] == str(actors["recruiter"]) and run["status"] == "done"
    assert run["model_calls"] == 0
    assert auto_reports.run() == 0
    report = call("POST", f"/recruiter/applications/{a}/report", params={"company_id": c}).json()
    assert report["status"] == "done" and report["marker"] == "Prepared automatically"
    assert report["report"]["skills"][0]["skill"] == "SQL"
    assert len(database.tables["agent_runs"]) == 1
    assert call("GET", f"/recruiter/applications/{a}/report/{run['id']}", "foreign", params={"company_id": c}).status_code == 404


def test_a_member_who_left_the_company_stops_the_reports(journey, monkeypatch):  # noqa: F811
    database, call, actors, c, _, _, _, _, _ = journey
    monkeypatch.setattr("app.agents.recruit_tools._skills", lambda: ["SQL"])
    assert call("PUT", "/recruiter/company/auto-reports", params={"company_id": c}, json={"enabled": True}).status_code == 200
    database.tables["company_members"].clear()
    assert auto_reports.run() == 0
    assert database.tables["agent_runs"] == []


def test_an_unauthorized_actor_is_refused_and_logged_without_details(journey, monkeypatch, caplog):  # noqa: F811
    database, _, actors, c, _, a, _, _, _ = journey
    rpc = db.rpc
    monkeypatch.setattr(db, "rpc", lambda name, **kw: [{"application_id": a, "company_id": c,
                                                       "actor": str(actors["foreign"]), "version": 1}]
                        if name == "pending_auto_reports" else True if name == "auto_report_allowed" else rpc(name, **kw))
    assert auto_reports.run() == 0
    assert "auto_report_failed count=1" in caplog.text
    assert a not in caplog.text and str(actors["foreign"]) not in caplog.text
    assert database.tables["agent_runs"] == []


def test_turning_reports_off_while_one_runs_keeps_no_report(journey, monkeypatch):  # noqa: F811
    database, call, _, c, _, a, _, _, _ = journey
    monkeypatch.setattr("app.agents.recruit_tools._skills", lambda: ["SQL"])
    assert call("PUT", "/recruiter/company/auto-reports", params={"company_id": c}, json={"enabled": True}).status_code == 200
    answers = iter([True, False])
    rpc = db.rpc
    monkeypatch.setattr(db, "rpc", lambda name, **kw: next(answers) if name == "auto_report_allowed" else rpc(name, **kw))
    assert auto_reports.run() == 1
    run = database.tables["agent_runs"][0]
    assert run["status"] == "failed" and "report" not in run["context"].get("ctx", {})


def test_a_report_left_half_done_is_finished_on_the_next_tick(journey, monkeypatch):  # noqa: F811
    database, call, actors, c, _, a, _, _, _ = journey
    monkeypatch.setattr("app.agents.recruit_tools._skills", lambda: ["SQL"])
    assert call("PUT", "/recruiter/company/auto-reports", params={"company_id": c}, json={"enabled": True}).status_code == 200
    from app.agents import recruitment
    real = recruitment._rules_report
    monkeypatch.setattr(recruitment, "_rules_report", lambda run: (_ for _ in ()).throw(ValueError("crash")))
    assert auto_reports.run() == 0
    assert database.tables["agent_runs"][0]["status"] in ("preparing", "running")
    monkeypatch.setattr(recruitment, "_rules_report", real)
    database.pending_stale = True
    assert auto_reports.run() == 1
    assert len(database.tables["agent_runs"]) == 1 and database.tables["agent_runs"][0]["status"] == "done"


@pytest.mark.parametrize("claim", [
    "I have five years of experience with SQL.",
    "I have not yet shown Python in my resume, but I use Kubernetes at work.",
    "I have not yet shown Python in my resume and I have used Kubernetes at work.",
    "I led a team of ten people.",
    "I worked for Acme.",
    "I have used Kubernetes at work.",
])
def test_real_validators_refuse_unsupported_claims(claim):
    from app.agents import writing

    text = ("I would like to apply for this role and discuss my experience with your team. " * 8
            + claim + " [your name]")
    with pytest.raises(ValueError):
        writing.validate({"draft": text, "skills_used": []}, ["SQL"], ["Python"], [],
                         job_text="Acme Kubernetes Python", proven=["SQL"])
    assert drafts.unsupported(claim, ["SQL"], ["SQL", "Python", "Kubernetes"])


def test_negation_exemption_is_only_the_exact_clause():
    assert drafts.unsupported("I have not yet shown Python in my resume.", ["SQL"], ["Python"]) == []
    assert drafts.unsupported("I have not yet shown Python in my resume, and I use Python.", ["SQL"], ["Python"])
    assert drafts.unsupported("I have not yet shown Python at work.", ["SQL"], ["Python"])


def test_owned_skill_does_not_claim_the_shorter_skill_inside_it():
    owned = ["Data Visualization"]
    assert drafts.unsupported("I have used Data Visualization.", owned, ["Visualization"]) == []
    assert drafts.unsupported("I have used Visualization.", owned, ["Visualization"])


@pytest.mark.parametrize("claim", ["I have five years of SQL experience.", "I led a team of ten people.",
                                  "I have used Kubernetes at work.", "I worked for Acme."])
def test_real_preparation_falls_back_for_unsupported_model_claims(monkeypatch, claim):
    from app.agents import writing

    entry = dict(ENTRY, role={"title": "Analyst"}, level="junior", markdown="")
    monkeypatch.setattr(writing.logbook, "get_entry", lambda _: entry)
    monkeypatch.setattr(writing, "_skills", lambda: ["SQL", "Excel", "Kubernetes"])
    text = ("I would like to apply for this role and discuss my experience with your team. " * 8 + claim)
    result = writing.prepare("analysis", chat=lambda *a, **kw: SimpleNamespace(
        data={"draft": text, "skills_used": ["SQL"]}))
    assert result["receipt"]["model_used"] is False
    assert "I have used SQL at work." in result["draft"]
    assert claim not in result["draft"]


def test_a_complete_report_left_running_is_finalized_on_recovery(journey, monkeypatch):
    database, call, _, company, _, _, _, _, _ = journey
    monkeypatch.setattr("app.agents.recruit_tools._skills", lambda: ["SQL"])
    assert call("PUT", "/recruiter/company/auto-reports", params={"company_id": company},
                json={"enabled": True}).status_code == 200
    assert auto_reports.run() == 1
    row = database.tables["agent_runs"][0]
    report = row["context"]["ctx"]["report"]
    row["status"] = "running"
    database.pending_stale = True

    def no_tools(run):
        raise AssertionError("a complete report must be finalized without rerunning tools")

    monkeypatch.setattr("app.agents.recruitment._rules_report", no_tools)
    assert auto_reports.run() == 1
    assert row["status"] == "done" and row["context"]["ctx"]["report"] == report


def test_real_deterministic_text_passes_the_draft_guard():
    from app.agents import writing

    text, _ = writing.fallback(["SQL", "Excel"], ["SQL"], ["Python"])
    assert drafts.unsupported(text, ["SQL", "Excel"], ["SQL", "Excel", "Python"]) == []


def test_real_preparation_accepts_only_the_supported_skill_clause(monkeypatch):
    from app.agents import writing

    entry = dict(ENTRY, role={"title": "Analyst"}, level="junior", markdown="")
    monkeypatch.setattr(writing.logbook, "get_entry", lambda _: entry)
    monkeypatch.setattr(writing, "_skills", lambda: ["SQL", "Excel"])
    text = ("I would like to apply for this role. I have used SQL at work and would welcome a conversation "
            "about the tasks your team needs help with. " +
            "I am interested in the role and would like to discuss my experience with your team. " * 6 + "[your name]")
    result = writing.prepare("analysis", chat=lambda *a, **kw: SimpleNamespace(
        data={"draft": text, "skills_used": ["SQL"]}))
    assert result["receipt"]["model_used"] is True and result["draft"] == text


def test_real_preparation_keeps_work_wording_tied_to_the_exact_claim_evidence(monkeypatch):
    from app.agents import writing
    from app.llm.client import LLMUnavailable

    entry = {"profile": {"skills": ["Excel"]}, "role": {"title": "Analyst"}, "level": "junior",
             "assessment": {"skills_detail": [{"name": "Microsoft Excel", "found": "work"}]}}
    monkeypatch.setattr(writing.logbook, "get_entry", lambda _: entry)
    monkeypatch.setattr(writing, "_skills", lambda: ["Excel"])

    def unavailable(*args, **kwargs):
        raise LLMUnavailable("unavailable")

    result = writing.prepare("analysis", chat=unavailable)
    assert drafts._evidence(entry, "Excel") == "listed"
    assert "I have also learned Excel." in result["draft"]
    assert "I have used Excel at work" not in result["draft"]
