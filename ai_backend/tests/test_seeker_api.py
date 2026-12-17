import copy
import json
import secrets
import socket
import uuid
from datetime import UTC, date, datetime, timedelta
from types import SimpleNamespace

import httpx
import pytest
from fastapi import FastAPI, HTTPException, Request
from fastapi.testclient import TestClient

from app.agents import activity, coach, orchestrator, practice, store, worker
from app.api import seeker, testing
from app.core import scope, security
from app.core.errors import register_error_handlers
from app.db import seeker_store
from app.db import supabase as db
from app.llm.client import LLMUnavailable, ToolReply
from app.llm.profile_extract import from_dict
from app.schemas.user import CurrentUser, UserRole
from app.services import logbook


def uid():
    return str(uuid.uuid4())


def now():
    return datetime.now(UTC)


class FakeSupabase:
    def __init__(self):
        self.tables = {name: [] for name in (
            "profiles", "seeker_profiles", "resumes", "resume_analyses", "agent_runs", "agent_checkpoints",
            "missions", "mission_steps", "domain_events", "agent_tasks")}
        self.objects = {}
        self.requests = []
        self.down = False
        self.failure = None

    def row(self, table, **fields):
        row = next((r for r in self.tables[table] if all(r.get(k) == v for k, v in fields.items())), None)
        if row is None:
            raise db.Refused("not_found")
        return row

    def add(self, table, values):
        row = {"id": uid(), "version": 1, "created_at": now().isoformat(), **copy.deepcopy(values)}
        if table == "missions":
            row.setdefault("steps_version", 1)
        if table == "agent_runs":
            row = {"started_at": now().isoformat(), "updated_at": now().isoformat(),
                   "finished_at": None, "model_calls": 0, **row}
            analysis = self.row("resume_analyses", id=row["source_analysis_id"], owner_id=row["owner_id"])
            assert analysis["state"] == "completed"
        if table == "resume_analyses":
            assert self.row("resumes", id=row["resume_id"], owner_id=row["owner_id"])["upload_state"] == "completed"
            assert not any(all(r[k] == row[k] for k in ("resume_id", "target_role", "level", "source_version"))
                           for r in self.tables[table])
        self.tables[table].append(row)
        return row

    def active(self, actor):
        row = next((r for r in self.tables["profiles"] if r["id"] == actor), {})
        if row.get("role") != "job_seeker" or row.get("account_status") != "active":
            raise db.Refused("inactive_seeker")

    def rpc(self, name, a):
        before = copy.deepcopy(self.tables)
        try:
            return copy.deepcopy(self.mutate(name, a))
        except db.Refused:
            self.tables = before
            raise

    def mutate(self, name, a):
        if "actor" in a:
            self.active(a["actor"])
        if name == "delete_seeker_resume":
            row = next((r for r in self.tables["resumes"] if r["id"] == a["resume"] and r["owner_id"] == a["actor"]), None)
            if row is None:
                return False
            analyses = {r["id"] for r in self.tables["resume_analyses"] if r["resume_id"] == row["id"]}
            if any(r.get("source_analysis_id") in analyses for table in ("agent_runs", "missions") for r in self.tables[table]):
                raise db.Refused("resume_in_use")
            self.tables["resumes"].remove(row)
            self.tables["resume_analyses"][:] = [r for r in self.tables["resume_analyses"] if r["id"] not in analyses]
            return True
        if name == "seeker_skill_coverage":
            row = next((r for r in self.tables["seeker_profiles"] if r["user_id"] == a["actor"]), {})
            owned = {name.strip(" ").lower() for name in row.get("skills", [])}
            return {
                "matched": [name for name in a["required"] if name.strip(" ").lower() in owned],
                "missing": [name for name in a["required"] if name.strip(" ").lower() not in owned],
            }
        if name == "save_seeker_profile":
            row = next((r for r in self.tables["seeker_profiles"] if r["user_id"] == a["actor"]), None)
            if row is None:
                row = self.add("seeker_profiles", {"user_id": a["actor"], **seeker_store._PROFILE_DEFAULTS})
            changes = copy.deepcopy(a["changes"])
            assert set(changes) <= set(seeker_store._PROFILE_DEFAULTS)
            if "language_levels" in changes:
                changes["languages"] = [item["name"] for item in changes["language_levels"] if item.get("name")]
            elif "languages" in changes:
                row["language_levels"] = [item for item in row.get("language_levels", [])
                                          if item.get("name") in changes["languages"]]
            row.update(changes)
            return True
        if name == "complete_mission_step":
            row = self.row("missions", id=a["mission"], owner_id=a["actor"])
            if row["steps_version"] != a["expected_version"] or row["status"] != "active":
                raise db.Refused("stale_mission")
            step = next((s for s in self.tables["mission_steps"] if s["mission_id"] == row["id"] and s["n"] == a["step"]), None)
            if step is None:
                raise db.Refused("unknown_step")
            step.update(status="done", done_at=step.get("done_at") or now().isoformat())
            row["steps_version"] += 1
            return True
        if name == "reserve_resume":
            if sum(r["owner_id"] == a["actor"] for r in self.tables["resumes"]) >= 5:
                raise db.Refused("resume_limit")
            rid = uid()
            return self.add("resumes", {"id": rid, "owner_id": a["actor"], "file_name": a["filename"],
                "mime_type": a["mime"], "file_size_bytes": a["size_bytes"], "upload_state": "pending",
                "storage_path": f"{a["actor"]}/{rid}", "parsed_data": {},
                "upload_slot": next(n for n in range(1, 6) if not any(
                    r["owner_id"] == a["actor"] and r["upload_slot"] == n for r in self.tables["resumes"]))})
        if name == "complete_resume_upload":
            row = self.row("resumes", id=a["resume"], owner_id=a["actor"])
            row["upload_state"] = "completed"
            return row
        if name == "create_resume_analysis":
            old = next((r for r in self.tables["resume_analyses"] if r["resume_id"] == a["resume"]
                and r["target_role"] == a["analysis_role"] and r["level"] == a["analysis_level"]
                and r["source_version"] == a["source"]), None)
            return old or self.add("resume_analyses", {"owner_id": a["actor"], "resume_id": a["resume"],
                "target_role": a["analysis_role"], "level": a["analysis_level"], "source_version": a["source"],
                "state": "pending", "result": {}, "corrected_profile": {}, "advice": {}, "feedback": {}})
        if name == "complete_resume_analysis":
            row = self.row("resume_analyses", id=a["analysis"], owner_id=a["actor"])
            if row["version"] != a["expected_version"] or row["state"] != "pending":
                raise db.Refused("stale_analysis")
            row.update(state="completed", version=row["version"] + 1, result=a["analysis_result"],
                corrected_profile=a["profile_corrections"], advice=a["analysis_advice"], feedback=a["analysis_feedback"])
            return row
        if name == "start_coach_run":
            self.row("resume_analyses", id=a["analysis"], owner_id=a["actor"],
                version=a["expected_version"], state="completed")
            return self.add("agent_runs", {"agent": "career_coach", "owner_id": a["actor"],
                "goal": a["run_goal"], "status": "preparing", "source_analysis_id": a["analysis"],
                "source_version": a["expected_version"], "context": {}, "reply": None, "receipt": {}})
        if name == "save_coach_run":
            row = self.row("agent_runs", id=a["run"], owner_id=a["actor"], agent="career_coach", application_id=None)
            if row["version"] != a["expected_version"] or row["status"] in {"done", "failed", "recovered"}:
                raise db.Refused("stale_run")
            if a["new_status"] not in {"preparing", "running", "paused_for_user", "failed"} or a["calls"] is None or a["calls"] < row["model_calls"] or not isinstance(a["checkpoint"], dict):
                raise db.Refused("invalid_run_state")
            row.update(version=row["version"] + 1, status=a["new_status"], context=a["new_context"],
                       reply=a["new_reply"], model_calls=a["calls"], receipt=a["new_receipt"],
                       finished_at=now().isoformat() if a["new_status"] == "failed" else None)
            if not any(c["run_id"] == row["id"] for c in self.tables["agent_checkpoints"]):
                self.add("agent_checkpoints", {"run_id": row["id"]})
            self.row("agent_checkpoints", run_id=row["id"]).update(
                state=a["checkpoint"], waiting_for=a["checkpoint"].get("waiting_for"))
            return row["version"]
        if name == "confirm_coach_plan":
            run = self.row("agent_runs", id=a["run"], owner_id=a["actor"], agent="career_coach", application_id=None)
            old = next((m for m in self.tables["missions"] if m["run_id"] == run["id"]), None)
            if old:
                if old["confirmed_run_version"] != a["expected_version"]:
                    raise db.Refused("stale_confirmation")
                return old
            if run["version"] != a["expected_version"] or run["status"] != "paused_for_user":
                raise db.Refused("stale_run")
            saved = self.row("agent_checkpoints", run_id=run["id"])
            draft = saved["state"].get("draft")
            if saved["waiting_for"] != "plan" or not isinstance(draft, dict) or not isinstance(draft.get("steps"), list) or not 1 <= len(draft["steps"]) <= 12 or not draft.get("role_id") or not draft.get("level"):
                raise db.Refused("invalid_plan")
            self.row("resume_analyses", id=run["source_analysis_id"], owner_id=a["actor"],
                     version=run["source_version"], state="completed")
            mission = self.add("missions", {"owner_id": a["actor"], "run_id": run["id"], "goal": run["goal"],
                "target_role": draft["role_id"], "level": draft["level"], "confirmed_run_version": run["version"],
                "source_analysis_id": run["source_analysis_id"], "source_version": run["source_version"],
                "status": "active", "practice": {"state": "preparing", "skills": [], "receipt": None}})
            due = date.today()
            for n, step in enumerate(draft["steps"], 1):
                if not step.get("task") or not isinstance(step.get("weeks"), int) or not 1 <= step["weeks"] <= 52:
                    raise db.Refused("invalid_plan_step")
                due += timedelta(weeks=step["weeks"])
                self.add("mission_steps", {"mission_id": mission["id"], "n": n, "task": step["task"],
                    "due": due.isoformat(), "status": "todo", "evidence": None, "evidence_level": None})
            mission["deadline"] = due.isoformat()
            event = self.add("domain_events", {"type": "mission_created", "entity_id": mission["id"], "user_id": a["actor"]})
            self.add("agent_tasks", {"event_id": event["id"], "owner_id": a["actor"], "mission_id": mission["id"],
                "source_version": 1, "action": "practice", "state": "pending", "attempts": 0,
                "next_at": now().isoformat(), "claim_token": None, "claim_expiry": None})
            run.update(status="done", finished_at=now().isoformat(), version=run["version"] + 1, context=run["context"] | {"mission_id": mission["id"]})
            saved["state"].pop("draft", None)
            saved["state"].pop("waiting_for", None)
            saved["waiting_for"] = None
            return mission
        if name == "claim_agent_task":
            task = next((r for r in self.tables["agent_tasks"] if r["id"] == a["task"]), None)
            if task is None:
                return []
            due = task["state"] == "pending" or (task["state"] == "running" and task["claim_expiry"] <= now().isoformat())
            if not due:
                return []
            if task["attempts"] >= 3:
                task.update(state="failed", claim_token=None, claim_expiry=None,
                            finished_at=now().isoformat(), safe_error_code="exhausted")
                return []
            owner = self.row("profiles", id=task["owner_id"])
            if owner["role"] != "job_seeker" or owner["account_status"] != "active" or task["next_at"] > now().isoformat():
                return []
            task.update(state="running", attempts=task["attempts"] + 1, claim_token=uid(),
                        claim_expiry=(now() + timedelta(minutes=5)).isoformat(), safe_error_code=None)
            return [task]
        if name in {"complete_agent_task", "retry_agent_task"}:
            if name == "retry_agent_task" and a.get("error_code") not in {
                "unavailable", "invalid_output", "stale_source", "inactive_owner"
            }:
                raise db.Refused("invalid_error_code")
            task = next((r for r in self.tables["agent_tasks"] if r["id"] == a["task"]), None)
            if task is None:
                return False
            if task["state"] != "running" or task["claim_token"] != a["token"] or task["claim_expiry"] <= now().isoformat():
                return False
            if name == "retry_agent_task":
                task.update(state="failed" if task["attempts"] >= 3 else "pending",
                            next_at=(now() + timedelta(minutes=task["attempts"])).isoformat(), safe_error_code=a["error_code"],
                            finished_at=now().isoformat() if task["attempts"] >= 3 else None)
            else:
                self.active(task["owner_id"])
                pack = a["result"]
                if not isinstance(pack, dict):
                    raise db.Refused("invalid_output")
                if task["action"] != "practice":
                    task.update(state="completed", output=pack, finished_at=now().isoformat(),
                                claim_token=None, claim_expiry=None)
                    return True
                skills = pack.get("skills")
                if pack.get("state") != "ready" or not isinstance(pack.get("receipt"), dict) or not isinstance(skills, list) or len(skills) > 5:
                    raise db.Refused("invalid_practice")
                seen = set()
                for row in skills:
                    name = row.get("skill") if isinstance(row, dict) else None
                    if not isinstance(name, str) or not 1 <= len(name.strip()) <= 120 or name in seen:
                        raise db.Refused("invalid_practice")
                    seen.add(name)
                    questions = row.get("questions")
                    if not isinstance(questions, list) or len(questions) != 3 or row.get("practised_at") is not None:
                        raise db.Refused("invalid_practice")
                    if not all(isinstance(q, str) and 1 <= len(q.strip()) <= 240 for q in questions):
                        raise db.Refused("invalid_practice")
                mission = self.row("missions", id=task["mission_id"], owner_id=task["owner_id"])
                if mission["version"] != task["source_version"] or mission["status"] != "active":
                    raise db.Refused("stale_mission")
                mission.update(practice=pack, version=mission["version"] + 1)
                task.update(state="completed", output=pack, finished_at=now().isoformat())
            task.update(claim_token=None, claim_expiry=None)
            return True
        if name == "complete_practice_skill":
            mission = self.row("missions", id=a["mission"], owner_id=a["actor"])
            if mission["version"] != a["expected_version"] or mission["status"] != "active" or mission["practice"]["state"] != "ready":
                raise db.Refused("stale_mission")
            row = next((s for s in mission["practice"]["skills"] if s["skill"] == a["skill"]), None)
            if row is None:
                raise db.Refused("unknown_skill")
            row["practised_at"] = row.get("practised_at") or now().isoformat()
            mission["version"] += 1
            return mission
        raise AssertionError(f"unexpected rpc: {name}")

    def handle(self, request):
        self.requests.append(request)
        if self.down:
            return httpx.Response(503, json={"message": request.headers["apikey"]})
        if self.failure:
            raise self.failure(request)
        path = request.url.path
        try:
            if path.startswith("/storage/v1/object/resumes/"):
                key = path.removeprefix("/storage/v1/object/resumes/")
                if request.method == "POST":
                    self.objects[key] = request.content
                elif request.method == "DELETE":
                    self.objects.pop(key, None)
                elif request.method == "GET":
                    return httpx.Response(200, content=self.objects[key])
                else:
                    raise AssertionError(request.method)
                return httpx.Response(200, json={})
            assert path.startswith("/rest/v1/")
            name = path.removeprefix("/rest/v1/")
            body = json.loads(request.content) if request.content else None
            if name.startswith("rpc/"):
                assert request.method == "POST"
                result = self.rpc(name.removeprefix("rpc/"), body)
            else:
                assert name in self.tables
                params = dict(request.url.params)
                rows = list(self.tables[name])
                for key, value in params.items():
                    if key in {"select", "order", "limit"}:
                        continue
                    op, target = value.split(".", 1)
                    assert op in {"eq", "lte", "in"}, value
                    if op == "in":
                        rows = [r for r in rows if str(r.get(key)) in target.strip("()").split(",")]
                        continue
                    rows = [r for r in rows if str(r.get(key)) == target] if op == "eq" else [
                        r for r in rows if r.get(key) is not None and str(r[key]) <= target]
                if "order" in params:
                    for order in reversed(params["order"].split(",")):
                        key, *direction = order.split(".")
                        rows.sort(key=lambda r: r[key], reverse=direction == ["desc"])
                if "limit" in params:
                    rows = rows[:int(params["limit"])]
                if request.method == "POST":
                    result = [self.add(name, r) for r in (body if isinstance(body, list) else [body])]
                elif request.method == "PATCH":
                    for row in rows:
                        row.update(copy.deepcopy(body))
                    result = rows
                elif request.method == "DELETE":
                    for row in rows:
                        self.tables[name].remove(row)
                        if name == "resumes":
                            self.tables["resume_analyses"][:] = [a for a in self.tables["resume_analyses"] if a["resume_id"] != row["id"]]
                    result = rows
                else:
                    assert request.method == "GET"
                    result = rows
                if params.get("select", "*") != "*":
                    result = [{k: r.get(k) for k in params["select"].split(",")} for r in result]
            return httpx.Response(200, json=result)
        except db.Refused as exc:
            return httpx.Response(400, json={"message": exc.code})


class LocalFilesForbidden:
    def __truediv__(self, name):
        pytest.fail("signed-in code touched local files")

    def __getattr__(self, name):
        pytest.fail("signed-in code touched local files")


class Script:
    def __init__(self, *turns):
        self.turns = list(turns)

    def __call__(self, messages, tools, **kwargs):
        assert scope.current() is not None
        turn = self.turns.pop(0)
        calls = turn if isinstance(turn, list) else []
        text = turn if isinstance(turn, str) else ""
        return ToolReply(text, calls, {"role": "assistant", "content": text}, 0.0)


def call(name, **args):
    return {"id": uid(), "name": name, "arguments": args}


@pytest.fixture
def api(monkeypatch, tmp_path, caplog):
    from app.matching import roles
    from app.services import resume_markdown
    from app.services import skills as skill_service

    catalog = tmp_path / "roles.json"
    catalog.write_text(json.dumps({"roles": [{
        "id": "data-analyst", "title": "Data Analyst", "field": "Data & Artificial Intelligence", "aka": [],
        "postings": {"total": 0}, "skills": {"essential": ["Python", "SQL", "Statistics"],
        "optional": ["Tableau"], "tools": ["Excel"], "soft": []}}]}), encoding="utf-8")
    monkeypatch.setattr(roles, "CATALOG_FILE", catalog)
    roles.load_roles.cache_clear()
    skill_service._catalog.cache_clear()
    monkeypatch.setattr(resume_markdown, "_catalog_names", lambda: {
        "data analyst", "python", "sql", "statistics", "tableau", "excel"})

    def no_network(*args, **kwargs):
        pytest.fail("network access is forbidden")

    monkeypatch.setattr(socket.socket, "connect", no_network)
    monkeypatch.setattr(socket, "create_connection", no_network)
    fixed_now = datetime(2026, 11, 10, 12, 0, 0, 500000, tzinfo=UTC)

    def tick():
        nonlocal fixed_now
        fixed_now += timedelta(microseconds=1)
        return fixed_now

    class WorkerClock:
        @staticmethod
        def now(tz):
            return tick()

    monkeypatch.setattr(worker, "datetime", WorkerClock)
    monkeypatch.setattr(__import__(__name__, fromlist=["now"]), "now", tick)
    fake = FakeSupabase()
    users = {}
    for role in [UserRole.JOB_SEEKER, UserRole.JOB_SEEKER, UserRole.RECRUITER, UserRole.ADMIN]:
        identity = uid()
        users[identity] = CurrentUser(id=identity, email=None, role=role, account_status="active",
                                      access_token=uid(), is_super_admin=role == UserRole.ADMIN)
        fake.add("profiles", {"id": identity, "role": role.value, "account_status": "active"})
    ids = list(users)
    key = secrets.token_urlsafe(32)
    transport = httpx.Client(base_url="https://database.example.test", transport=httpx.MockTransport(fake.handle),
                             headers={"apikey": key, "Authorization": f"Bearer {key}"})
    monkeypatch.setattr(db, "_client", transport)
    monkeypatch.setattr(logbook, "LOGBOOK_DIR", LocalFilesForbidden())
    monkeypatch.setattr(store, "RUNS_DIR", LocalFilesForbidden())
    monkeypatch.setattr(store, "MISSIONS_DIR", LocalFilesForbidden())
    monkeypatch.setattr(activity, "ACTIVITY_FILE", tmp_path / "activity.jsonl")
    monkeypatch.setattr(worker, "kick", lambda: None)
    testing._TASKS.clear()

    def unavailable(*args, **kwargs):
        raise AssertionError("external model calls are forbidden")

    monkeypatch.setattr("app.llm.client.chat_json", unavailable)
    monkeypatch.setattr(practice, "chat_json", unavailable)
    monkeypatch.setitem(orchestrator.advance.__kwdefaults__, "chat", unavailable)
    monkeypatch.setattr(testing, "extract_profile", lambda *a, **kw: from_dict({
        "headline": "Graduate", "skills": ["Python", "Excel"], "experience": [], "education": []}))
    monkeypatch.setattr(testing, "suggest_careers", lambda *a, **kw: ("example", []))
    application = FastAPI()
    register_error_handlers(application)
    application.include_router(seeker.router)
    application.include_router(seeker.agent_router)
    application.include_router(seeker.admin_router)

    def identity(request: Request):
        actor = request.headers.get("Authorization", "").removeprefix("Bearer ")
        if actor not in users:
            raise HTTPException(401, "Login required.")
        if users[actor].account_status != "active":
            raise HTTPException(403, "This account is not active.")
        return users[actor]

    application.dependency_overrides[security.get_current_user] = identity
    with TestClient(application) as client:
        yield SimpleNamespace(client=client, db=fake, users=users, a=ids[0], b=ids[1], recruiter=ids[2],
                              admin=ids[3], key=key, tmp=tmp_path, monkeypatch=monkeypatch)
    transport.close()
    roles.load_roles.cache_clear()
    skill_service._catalog.cache_clear()
    assert key not in caplog.text
    testing._TASKS.clear()
    assert not (tmp_path / "logbook").exists()
    assert not (tmp_path / "runs").exists()
    assert not (tmp_path / "missions").exists()


def request(api, method, path, actor=None, **kwargs):
    response = api.client.request(method, path, headers={"Authorization": f"Bearer {actor or api.a}"}, **kwargs)
    assert api.key not in response.text
    return response


def upload(api, content="Python Excel SQL", actor=None, poll=True):
    from io import BytesIO
    from docx import Document

    document = Document()
    document.add_paragraph("Example Candidate")
    document.add_paragraph(content)
    data = BytesIO()
    document.save(data)
    response = request(api, "POST", "/seeker/tasks", actor=actor,
        files={"file": ("example.docx", data.getvalue(), "application/vnd.openxmlformats-officedocument.wordprocessingml.document")},
        data={"role_id": "data-analyst", "level": "junior"})
    assert response.status_code == 200, response.text
    if not poll:
        return response.json()
    task = request(api, "GET", f"/seeker/tasks/{response.json()["id"]}", actor=actor)
    return task.json()


def start_plan(api, entry_id):
    script = Script([call("read_resume")], [call("ask_user", question="Which job would you like?")],
        [call("match_job", role_id="data-analyst", level="junior")],
        [call("propose_plan", role_id="data-analyst", level="junior", why="learn missing skills",
              steps=[{"task": "SQL project", "weeks": 2}], message="Try a small SQL project.")])
    api.monkeypatch.setitem(orchestrator.advance.__kwdefaults__, "chat", script)
    response = request(api, "POST", "/seeker/agents/coach", json={"entry_id": entry_id, "goal": "Help me plan my next role"})
    assert response.status_code == 200, response.text
    run = response.json()
    assert run["waiting_for"] == "user", run
    response = request(api, "POST", f"/seeker/agents/runs/{run["id"]}/reply", json={"text": "Data analyst"})
    assert response.status_code == 200, response.text
    assert response.json()["waiting_for"] == "plan", response.text
    assert script.turns == []
    return response.json()


def test_a_seeker_can_finish_the_saved_resume_and_practice_journey(api):
    task = upload(api)
    assert task["status"] == "completed", task
    entry_id = task["entry_id"]
    analysis = api.db.tables["resume_analyses"][0]
    analysis["state"] = "pending"
    assert request(api, "GET", "/seeker/logbook").json() == []
    analysis["state"] = "completed"
    assert request(api, "GET", "/seeker/logbook").json()[0]["id"] == entry_id
    assert request(api, "GET", f"/seeker/logbook/{entry_id}").json()["profile"]["skills"] == ["Python", "Excel"]
    edit = request(api, "PUT", f"/seeker/logbook/{entry_id}/profile", json={"profile": {"skills": ["Python", "Excel", "Python"]}})
    assert edit.status_code == 200, edit.text
    assert edit.json()["profile"]["skills"] == ["Python", "Excel"]
    assert request(api, "POST", f"/seeker/logbook/{entry_id}/feedback", json={"section": "skills", "helpful": True, "note": "Useful"}).json() == {"saved": 1}
    run = start_plan(api, entry_id)
    assert "context" not in run and "checkpoint" not in run
    path = f"/seeker/agents/runs/{run["id"]}/confirm"
    confirmed = request(api, "POST", path)
    assert confirmed.status_code == 200, confirmed.text
    mission = confirmed.json()["mission"]
    assert request(api, "POST", path).json()["mission"]["id"] == mission["id"]
    assert len(api.db.tables["missions"]) == len(api.db.tables["domain_events"]) == len(api.db.tables["agent_tasks"]) == 1
    progress = request(api, "POST", f"/seeker/missions/{mission["id"]}/steps/1/done", json={"version": 1})
    assert progress.status_code == 200
    assert progress.json()["version"] == mission["version"]
    assert progress.json()["steps_version"] == 2
    seen = []

    def questions(messages, **kwargs):
        seen.append((scope.owner(), kwargs["user_id"]))
        names = json.loads(messages[1]["content"])["skills"]
        return SimpleNamespace(data={"skills": [{"skill": name, "questions": ["How would you join two tables?"] * 3} for name in names]})

    assert worker.run_due(chat=questions) == {"claimed": 1, "done": 1, "retry": 0}
    assert seen == [(api.a, api.a)]
    assert scope.current() is None
    practice_path = f"/seeker/agents/missions/{mission["id"]}/practice"
    assert request(api, "GET", practice_path).json()["state"] == "ready"
    skill = request(api, "GET", practice_path).json()["skills"][0]["skill"]
    done = request(api, "POST", practice_path + f"/{skill}/done")
    assert done.status_code == 200, done.text
    stamp = done.json()["skills"][0]["practised_at"]
    assert stamp and request(api, "POST", practice_path + f"/{skill}/done").json()["skills"][0]["practised_at"] == stamp
    resumes = request(api, "GET", "/seeker/resumes").json()
    assert len(resumes) == 1 and "storage_path" not in resumes[0]
    response = request(api, "DELETE", f"/seeker/resumes/{resumes[0]["id"]}")
    assert response.status_code == 409
    assert response.json()["error"]["message"] == "This resume is used by a coach session or saved plan. Keep it while that preparation is saved."
    assert len(request(api, "GET", "/seeker/resumes").json()) == 1
    assert request(api, "GET", f"/seeker/logbook/{entry_id}").status_code == 200
    assert api.db.objects



def routes(task_id, entry_id, run_id, mission_id, resume_id):
    return [
        ("GET", "/seeker/catalog", None),
        ("GET", "/seeker/twin/data-analyst", None),
        ("POST", "/seeker/tasks", None),
        ("GET", f"/seeker/tasks/{task_id}", None),
        ("GET", "/seeker/usage", None),
        ("GET", "/seeker/logbook", None),
        ("GET", f"/seeker/logbook/{entry_id}", None),
        ("GET", f"/seeker/logbook/{entry_id}/xray", None),
        ("POST", f"/seeker/logbook/{entry_id}/advice", None),
        ("POST", f"/seeker/logbook/{entry_id}/whatif", {"level": "junior", "skills": []}),
        ("PUT", f"/seeker/logbook/{entry_id}/profile", {"profile": {"skills": ["SQL"]}}),
        ("POST", f"/seeker/logbook/{entry_id}/feedback", {"section": "skills", "helpful": False}),
        ("POST", "/seeker/agents/coach", {"entry_id": entry_id, "goal": "Help me plan"}),
        ("GET", f"/seeker/agents/entries/{entry_id}/coach", None),
        ("GET", f"/seeker/agents/runs/{run_id}", None),
        ("POST", f"/seeker/agents/runs/{run_id}/reply", {"text": "Hello"}),
        ("POST", f"/seeker/agents/runs/{run_id}/revise", {"text": "Change the plan"}),
        ("POST", f"/seeker/agents/runs/{run_id}/confirm", None),
        ("GET", f"/seeker/agents/missions/{mission_id}/practice", None),
        ("POST", f"/seeker/agents/missions/{mission_id}/practice/SQL/done", None),
        ("POST", f"/seeker/agents/entries/{entry_id}/draft", {}),
        ("GET", "/seeker/resumes", None),
        ("DELETE", f"/seeker/resumes/{resume_id}", None),
        ("GET", "/seeker/missions", None),
        ("POST", f"/seeker/missions/{mission_id}/steps/1/done", {"version": 1}),
        ("GET", "/seeker/profile", None),
        ("GET", "/seeker/skills", None),
        ("PUT", "/seeker/profile", {"headline": "Graduate"}),
        ("GET", "/seeker/profile/diff", None),
    ]


def test_every_seeker_route_requires_a_seeker_login(api):
    paths = routes(uid(), uid(), uid(), uid(), uid())
    registered = {(method, route.path) for router in (seeker.router, seeker.agent_router)
                  for route in router.routes for method in route.methods}
    assert len(paths) == len(registered)
    for method, path, body in paths:
        for actor in (api.recruiter, api.admin):
            response = request(api, method, path, actor=actor, json=body)
            assert response.status_code == 403, (method, path, response.text)
        assert api.client.request(method, path, json=body).status_code == 401, path
    assert api.db.requests == []


def test_every_foreign_id_is_missing_and_other_users_lists_are_empty(api):
    task = upload(api)
    assert task["status"] == "completed"
    run = start_plan(api, task["entry_id"])
    confirmed = request(api, "POST", f"/seeker/agents/runs/{run["id"]}/confirm").json()
    mission = confirmed["mission"]
    resume = api.db.tables["resumes"][0]
    before = copy.deepcopy(api.db.tables)
    for method, path, body in routes(task["id"], task["entry_id"], run["id"], mission["id"], resume["id"]):
        if path in {"/seeker/catalog", "/seeker/tasks", "/seeker/usage", "/seeker/logbook", "/seeker/resumes", "/seeker/missions", "/seeker/profile",
                    "/seeker/skills", "/seeker/twin/data-analyst"}:
            continue
        response = request(api, method, path, actor=api.b, json=body)
        assert response.status_code == 404, (method, path, response.text)
    assert request(api, "GET", "/seeker/logbook", actor=api.b).json() == []
    assert request(api, "GET", "/seeker/resumes", actor=api.b).json() == []
    assert api.db.tables == before
    assert not any("/storage/" in r.url.path and r.method == "DELETE" for r in api.db.requests)


def test_sixth_resume_has_the_plain_limit_message_and_duplicates_reuse_the_file(api):
    first = upload(api, "Example resume zero")
    assert first["status"] == "completed"
    data = next(iter(api.db.objects.values()))
    response = request(api, "POST", "/seeker/tasks", files={"file": ("again.docx", data)},
                       data={"role_id": "data-analyst", "level": "junior"})
    assert request(api, "GET", f"/seeker/tasks/{response.json()["id"]}").json()["status"] == "completed"
    assert len(api.db.tables["resumes"]) == 1
    for n in range(1, 5):
        assert upload(api, f"Example resume {n}")["status"] == "completed"
    sixth = upload(api, "Example resume six")
    assert sixth["status"] == "failed"
    assert sixth["error"] == "You already have 5 resumes saved. Remove one on the Resume profile page, then try again."
    assert len(api.db.tables["resumes"]) == len(api.db.objects) == 5
    assert upload(api, "Other person's resume", actor=api.b)["status"] == "completed"


def test_store_outage_returns_503_without_local_fallback_or_secret_logs(api, caplog):
    task = upload(api)
    assert task["status"] == "completed"
    run = start_plan(api, task["entry_id"])
    mission = request(api, "POST", f"/seeker/agents/runs/{run["id"]}/confirm").json()["mission"]
    resume_id = api.db.tables["resumes"][0]["id"]
    api.db.down = True
    for method, path, body in routes(task["id"], task["entry_id"], run["id"], mission["id"], resume_id):
        if path in {"/seeker/catalog", "/seeker/tasks", "/seeker/usage", "/seeker/skills", f"/seeker/tasks/{task["id"]}"}:
            continue
        response = request(api, method, path, json=body)
        assert response.status_code == 503, (method, path, response.text)
        assert api.key not in response.text
    failed = upload(api, "Another resume during outage", poll=False)
    assert request(api, "GET", f"/seeker/tasks/{failed["id"]}").status_code == 503
    assert api.key not in json.dumps(failed)
    assert api.key not in caplog.text


@pytest.mark.parametrize("failure", [httpx.ConnectError, httpx.ReadTimeout])
def test_transport_errors_never_echo_the_backend_key(api, failure, caplog):
    def fail(request):
        return failure(request.headers["apikey"], request=request)

    api.db.failure = fail
    response = request(api, "GET", "/seeker/resumes")
    assert response.status_code == 503
    assert api.key not in response.text + caplog.text


def test_database_refusal_never_echoes_the_backend_key(api, monkeypatch, caplog):
    monkeypatch.setattr(api.db, "handle", lambda request: httpx.Response(400, json={"message": api.key}))
    monkeypatch.setattr(db, "_client", httpx.Client(base_url="https://database.example.test",
        transport=httpx.MockTransport(api.db.handle)))
    response = request(api, "GET", "/seeker/resumes")
    assert response.status_code == 400
    assert api.key not in response.text + caplog.text
    db._client.close()


def test_an_expired_claim_cannot_complete_or_retry_after_reclaim(api):
    task = upload(api)
    run = start_plan(api, task["entry_id"])
    request(api, "POST", f"/seeker/agents/runs/{run["id"]}/confirm")
    queued = api.db.tables["agent_tasks"][0]
    first = db.rpc("claim_agent_task", task=queued["id"])[0]
    queued["claim_expiry"] = (now() - timedelta(seconds=1)).isoformat()
    assert db.rpc("complete_agent_task", task=queued["id"], token=first["claim_token"], result={}) is False
    second = db.rpc("claim_agent_task", task=queued["id"])[0]
    assert second["claim_token"] != first["claim_token"]
    assert db.rpc("complete_agent_task", task=queued["id"], token=first["claim_token"], result={}) is False
    assert db.rpc("retry_agent_task", task=queued["id"], token=first["claim_token"], error_code="unavailable") is False
    assert queued["state"] == "running" and queued["claim_token"] == second["claim_token"]
    assert api.db.tables["missions"][0]["practice"]["state"] == "preparing"


def test_worker_retries_then_uses_fallback_and_restores_the_callers_scope(api):
    task = upload(api)
    run = start_plan(api, task["entry_id"])
    mission = request(api, "POST", f"/seeker/agents/runs/{run["id"]}/confirm").json()["mission"]

    def unavailable(*args, **kwargs):
        assert scope.owner() == api.a
        raise LLMUnavailable("unavailable")

    queued = api.db.tables["agent_tasks"][0]
    with scope.use(scope.Scope(api.admin, "admin")):
        for attempt in range(1, 4):
            queued["next_at"] = (now() - timedelta(seconds=1)).isoformat()
            assert worker.run_due(chat=unavailable) == {"claimed": 1, "done": int(attempt == 3), "retry": int(attempt < 3)}
            assert scope.owner() == api.admin
    assert scope.current() is None
    pack = request(api, "GET", f"/seeker/agents/missions/{mission["id"]}/practice").json()
    assert pack["state"] == "ready" and pack["receipt"]["model_used"] is False
    assert worker.run_due(chat=unavailable) == {"claimed": 0, "done": 0, "retry": 0}


def test_worker_skips_disabled_owners_and_non_admins_cannot_tick(api):
    task = upload(api)
    run = start_plan(api, task["entry_id"])
    request(api, "POST", f"/seeker/agents/runs/{run["id"]}/confirm")
    api.db.row("profiles", id=api.a)["account_status"] = "disabled"
    assert worker.run_due() == {"claimed": 0, "done": 0, "retry": 0}
    for actor in (api.a, api.b, api.recruiter):
        assert request(api, "POST", "/admin/agents/tick", actor=actor).status_code == 403
    assert api.client.post("/admin/agents/tick").status_code == 401
    assert request(api, "POST", "/admin/agents/tick", actor=api.admin).status_code == 200


def test_stale_run_updates_and_confirmations_are_refused(api):
    task = upload(api)
    run = start_plan(api, task["entry_id"])
    with scope.use(scope.Scope(api.a, "job_seeker")):
        stale = seeker_store.get_run(run["id"])
        current = copy.deepcopy(stale)
        seeker_store.save_run(current)
        with pytest.raises(store.StaleRun):
            seeker_store.save_run(stale)
        with pytest.raises(store.StaleRun):
            seeker_store.confirm_plan(stale)
        assert api.db.tables["missions"] == []
        first = seeker_store.confirm_plan(current)
        assert seeker_store.confirm_plan(stale | {"version": current["version"] - 1})["id"] == first["id"]
        with pytest.raises(store.StaleRun):
            seeker_store.confirm_plan(stale | {"version": current["version"]})


def test_store_queries_apply_owner_filters_and_invalid_ids_do_not_query(api):
    with scope.use(scope.Scope(api.b, "job_seeker")):
        for value in ("not-an-id", "../private", ""):
            assert seeker_store.get_entry(value) is None
            assert seeker_store.get_run(value) is None
            assert seeker_store.get_mission(value) is None
            assert seeker_store.delete_resume(value) is False
    assert api.db.requests == []


def test_tool_threads_keep_the_request_scope_and_never_read_local_storage(api):
    with scope.use(scope.Scope(api.a, "job_seeker")):
        assert orchestrator._call_with_deadline(scope.owner) == api.a
    assert scope.current() is None


def test_signed_in_dependency_restores_scope_after_success_and_failure(api):
    import asyncio

    async def check():
        with scope.use(scope.Scope(api.b, "job_seeker")):
            dependency = seeker.signed_in_seeker(api.users[api.a])
            await anext(dependency)
            assert scope.owner() == api.a
            await dependency.aclose()
            assert scope.owner() == api.b
            dependency = seeker.signed_in_admin(api.users[api.admin])
            await anext(dependency)
            assert scope.owner() == api.admin
            with pytest.raises(RuntimeError):
                await dependency.athrow(RuntimeError("request failed"))
            assert scope.owner() == api.b

    asyncio.run(check())


def test_worker_keeps_processing_when_one_mission_is_stale(api):
    task = upload(api)
    run = start_plan(api, task["entry_id"])
    request(api, "POST", f"/seeker/agents/runs/{run["id"]}/confirm")
    api.db.tables["missions"][0]["version"] += 1
    other = start_plan(api, task["entry_id"])
    request(api, "POST", f"/seeker/agents/runs/{other["id"]}/confirm")

    def questions(messages, **kwargs):
        return SimpleNamespace(data={"skills": [{"skill": name, "questions": ["Describe a query."] * 3}
            for name in json.loads(messages[1]["content"])["skills"]]})

    assert worker.run_due(chat=questions) == {"claimed": 2, "done": 1, "retry": 1}
    assert api.db.tables["agent_tasks"][0]["safe_error_code"] == "stale_source"
    assert api.db.tables["agent_tasks"][1]["state"] == "completed"


def test_a_new_coach_run_uses_the_saved_analysis_version(api):
    task = upload(api)
    analysis = api.db.tables["resume_analyses"][0]
    analysis["version"] = 3
    run = start_plan(api, task["entry_id"])
    stored = api.db.row("agent_runs", id=run["id"])
    assert stored["source_version"] == 3
    assert request(api, "POST", f"/seeker/agents/runs/{run["id"]}/confirm").status_code == 200


def test_the_remaining_analysis_routes_use_the_saved_entry(api):
    task = upload(api)
    entry_id = task["entry_id"]
    assert request(api, "GET", "/seeker/catalog").status_code == 200
    api.monkeypatch.setattr(testing, "budget_status", lambda: {"used": 0, "alert": False, "limited": False})
    api.monkeypatch.setattr(testing, "user_status", lambda actor: {"owner": actor})
    assert request(api, "GET", "/seeker/usage").json()["owner"] == api.a
    api.monkeypatch.setattr(testing, "coach", lambda *a, **kw: SimpleNamespace(data={"summary": "Practise SQL"}))
    response = request(api, "POST", f"/seeker/logbook/{entry_id}/advice")
    assert response.status_code == 200 and response.json()["advice"] == {"summary": "Practise SQL"}
    preview = request(api, "POST", f"/seeker/logbook/{entry_id}/whatif", json={"level": "junior", "skills": ["SQL"]})
    assert preview.status_code == 200 and "score" in preview.json()
    saved = request(api, "GET", f"/seeker/logbook/{entry_id}").json()
    assert saved["profile"]["skills"] == ["Python", "Excel"]
    from app.agents import writing

    def unavailable(*args, **kwargs):
        raise LLMUnavailable("unavailable")

    api.monkeypatch.setattr(writing, "chat_json", unavailable)
    draft = request(api, "POST", f"/seeker/agents/entries/{entry_id}/draft", json={})
    assert draft.status_code == 200, draft.text
    assert draft.json()["receipt"]["model_used"] is False
    run = start_plan(api, entry_id)
    script = Script([call("propose_plan", role_id="data-analyst", level="junior", why="smaller step",
                        steps=[{"task": "SQL queries", "weeks": 1}], message="Try a smaller SQL project.")])
    api.monkeypatch.setitem(orchestrator.advance.__kwdefaults__, "chat", script)
    revised = request(api, "POST", f"/seeker/agents/runs/{run["id"]}/revise", json={"text": "One week please"})
    assert revised.status_code == 200 and revised.json()["draft"]["steps"][0]["weeks"] == 1
    assert api.db.tables["missions"] == []
    assert api.key not in json.dumps([saved, draft.json(), revised.json()])


def test_worker_does_not_count_a_retry_after_its_claim_is_replaced(api):
    task = upload(api)
    run = start_plan(api, task["entry_id"])
    request(api, "POST", f"/seeker/agents/runs/{run["id"]}/confirm")
    queued = api.db.tables["agent_tasks"][0]

    def unavailable(*args, **kwargs):
        queued["claim_expiry"] = (now() - timedelta(seconds=1)).isoformat()
        assert db.rpc("claim_agent_task", task=queued["id"])
        raise LLMUnavailable("unavailable")

    assert worker.run_due(chat=unavailable) == {"claimed": 1, "done": 0, "retry": 0}
    assert queued["state"] == "running" and queued["attempts"] == 2


@pytest.mark.parametrize("method,path,body", [
    ("GET", "/seeker/missions", None),
    ("POST", "/seeker/missions/00000000-0000-0000-0000-000000000001/steps/1/done", {"version": 1}),
    ("GET", "/seeker/profile", None),
    ("GET", "/seeker/skills", None),
    ("PUT", "/seeker/profile", {"headline": "Graduate"}),
    ("GET", "/seeker/profile/diff", None),
])
def test_new_pages_require_a_signed_in_seeker(api, method, path, body):
    assert api.client.request(method, path, json=body).status_code == 401
    for actor in [api.recruiter, api.admin]:
        assert request(api, method, path, actor=actor, json=body).status_code == 403


def test_saved_profiles_are_private_and_only_explicit_changes_are_saved(api):
    assert request(api, "GET", "/seeker/profile").json()["headline"] is None
    assert request(api, "PUT", "/seeker/profile", json={"headline": "Graduate", "skills": ["SQL"]}).status_code == 200
    assert request(api, "GET", "/seeker/profile", actor=api.b).json()["skills"] == []
    assert request(api, "PUT", "/seeker/profile", actor=api.b, json={"headline": "Analyst"}).status_code == 200
    saved = request(api, "GET", "/seeker/profile").json()
    assert saved["headline"] == "Graduate"
    assert saved["skills"] == ["SQL"]
    assert request(api, "PUT", "/seeker/profile", json={"user_id": api.b}).status_code == 422
    assert request(api, "PUT", "/seeker/profile", json={"years_experience": -1}).status_code == 422
    entry = {"id": upload(api)["entry_id"]}
    diff = request(api, "GET", "/seeker/profile/diff").json()
    assert diff["analysis_id"] == entry["id"]
    assert any(row["field"] == "skills" for row in diff["fields"])
    assert request(api, "GET", "/seeker/profile").json() == saved
    assert request(api, "GET", f"/seeker/profile/diff?analysis_id={entry["id"]}", actor=api.b).status_code == 404
    assert request(api, "GET", "/seeker/profile/diff", actor=api.b).status_code == 404
    assert request(api, "PUT", "/seeker/profile", json={"headline": "Confirmed"}).json()["skills"] == ["SQL"]


def test_saved_languages_are_private_and_require_an_explicit_patch(api):
    path = "/seeker/profile"
    assert request(api, "GET", path).json()["languages"] == []
    saved = request(api, "PUT", path, json={"languages": ["Malay"]})
    assert saved.status_code == 200
    assert saved.json()["languages"] == ["Malay"]
    assert request(api, "GET", path, actor=api.b).json()["languages"] == []
    assert request(api, "PUT", path, actor=api.recruiter, json={"languages": ["English"]}).status_code == 403
    patched = request(api, "PUT", path, json={"headline": "Analyst"})
    assert patched.json()["languages"] == ["Malay"]
    assert request(api, "PUT", path, json={"languages": ["Malay"] * 16}).status_code == 422
    assert request(api, "GET", path).json()["languages"] == ["Malay"]
    assert request(api, "PUT", path, json={"languages": []}).json()["languages"] == []


def test_skill_catalog_returns_names_and_aliases(api):
    response = request(api, "GET", "/seeker/skills")
    assert response.status_code == 200
    body = response.json()
    assert set(body) == {"names", "aliases"}
    assert body["names"] == sorted(body["names"], key=str.lower)
    assert len(body["names"]) == len(set(body["names"]))
    assert "React" in body["names"] and body["aliases"]["reactjs"] == "React"
    assert "Power BI" in body["names"] and body["aliases"]["powerbi"] == "Power BI"
    assert "max-age" in response.headers["cache-control"]
    assert request(api, "GET", "/seeker/skills", actor=api.recruiter).status_code == 403
    assert api.client.get("/seeker/skills").status_code == 401


def test_profile_skills_are_canonicalised_deduped_and_unknown_words_kept(api):
    response = request(api, "PUT", "/seeker/profile", json={
        "skills": ["PowerBI", "power-bi", "SQL", "sql", "ReactJS", "Basket weaving", " "]})
    assert response.status_code == 200, response.text
    assert response.json()["skills"] == ["Power BI", "SQL", "React", "Basket weaving"]


def test_profile_saves_language_levels_certifications_and_open_to_work(api):
    path = "/seeker/profile"
    response = request(api, "PUT", path, json={
        "language_levels": [
            {"name": " Malay ", "level": "Native"},
            {"name": "malay", "level": "Basic"},
            {"name": "English", "level": "Professional"},
        ],
        "certifications": [
            {"name": " AWS Certified ", "issuer": " Amazon ", "year": 2025},
            {"name": " ", "issuer": "", "year": None},
        ],
        "open_to_work": True,
    })
    assert response.status_code == 200, response.text
    saved = response.json()
    assert saved["language_levels"] == [
        {"name": "Malay", "level": "Native"},
        {"name": "English", "level": "Professional"},
    ]
    assert saved["languages"] == ["Malay", "English"]
    assert saved["certifications"] == [{"name": "AWS Certified", "issuer": "Amazon", "year": 2025}]
    assert saved["open_to_work"] is True
    patched = request(api, "PUT", path, json={"headline": "Analyst"}).json()
    assert patched["language_levels"] == saved["language_levels"]
    assert patched["certifications"] == saved["certifications"]
    assert patched["open_to_work"] is True
    assert request(api, "PUT", path, json={"language_levels": [{"name": "Malay", "level": "Fluent"}]}).status_code == 422
    assert request(api, "PUT", path, json={"certifications": [{"name": "X", "year": "soon"}]}).status_code == 422
    synced = request(api, "PUT", path, json={"languages": ["English"]}).json()
    assert synced["languages"] == ["English"]
    assert synced["language_levels"] == [{"name": "English", "level": "Professional"}]


def test_old_profile_rows_read_new_fields_with_defaults(api):
    api.db.row("profiles", id=api.a).update(full_name="Aina Rahman", location="Kuala Lumpur")
    api.db.add("seeker_profiles", {"user_id": api.a, "headline": "Old", "skills": ["SQL"],
                                   "languages": ["Malay"], "preferred_locations": []})
    saved = request(api, "GET", "/seeker/profile").json()
    assert saved["name"] == "Aina Rahman"
    assert saved["location"] == "Kuala Lumpur"
    assert saved["languages"] == ["Malay"]
    assert saved["language_levels"] == []
    assert saved["certifications"] == []
    assert saved["open_to_work"] is False


def test_garbage_resume_names_are_replaced_and_old_rows_cleaned(api):
    from app.services.resume_text import ExtractedText, FileKind

    garbage = "aHR0cHM6Ly9jZG4uZXhhbXBsZS5jb20vb2xkLXBob3Rv"
    assert len(garbage) > 40
    api.monkeypatch.setattr(seeker_store, "_today", lambda: date(2026, 12, 11))
    api.monkeypatch.setattr(testing, "extract_text", lambda data: ExtractedText(
        text="Example Candidate\nPython Excel SQL projects and experience", kind=FileKind.PNG, method="image-ocr"))
    response = request(api, "POST", "/seeker/tasks", files={"file": (garbage + ".png", b"\x89PNG\r\n\x1a\n", "image/png")},
                       data={"role_id": "data-analyst", "level": "junior"})
    assert response.status_code == 200, response.text
    task = request(api, "GET", f"/seeker/tasks/{response.json()['id']}").json()
    assert task["status"] == "completed", task
    assert task["entry"]["file"]["name"] == "Photo resume 11 Dec 2026.png"
    assert api.db.tables["resumes"][0]["file_name"] == "Photo resume 11 Dec 2026.png"
    assert request(api, "GET", "/seeker/resumes").json()[0]["file_name"] == "Photo resume 11 Dec 2026.png"
    api.db.add("resumes", {"owner_id": api.a, "file_name": garbage, "mime_type": "image/jpeg",
                           "file_size_bytes": 10, "upload_state": "completed", "storage_path": "old/photo",
                           "created_at": "2026-12-11T08:00:00+00:00", "parsed_data": {}})
    names = [row["file_name"] for row in request(api, "GET", "/seeker/resumes").json()]
    assert "Photo resume 11 Dec 2026.jpg" in names
    assert seeker_store.clean_file_name("my resume.pdf", "pdf", "2026-12-11") == "my resume.pdf"
    assert seeker_store.clean_file_name(garbage, "pdf", "2026-12-11") == "Resume 11 Dec 2026.pdf"


def test_mission_steps_check_owner_and_the_displayed_version(api):
    mission = api.db.add("missions", {"owner_id": api.a, "goal": "Learn SQL", "status": "active", "steps_version": 1,
        "practice": {"state": "preparing", "skills": []}})
    step = api.db.add("mission_steps", {"mission_id": mission["id"], "n": 1, "task": "Practise SQL", "due": None,
        "status": "todo", "evidence": None, "evidence_level": None})
    rows = request(api, "GET", "/seeker/missions").json()
    assert rows[0]["steps"][0]["id"] == step["id"]
    assert rows[0]["steps"][0]["task"] == "Practise SQL"
    assert rows[0]["practice"]["state"] == "preparing"
    assert request(api, "GET", "/seeker/missions", actor=api.b).json() == []
    path = f"/seeker/missions/{mission["id"]}/steps/1/done"
    assert request(api, "POST", path, actor=api.b, json={"version": 1}).status_code == 404
    assert request(api, "POST", path, json={"version": 2}).status_code == 409
    assert api.db.tables["mission_steps"][0]["status"] == "todo"
    result = request(api, "POST", path, json={"version": 1})
    assert result.status_code == 200
    assert result.json()["steps_version"] == 2
    assert result.json()["steps"][0]["status"] == "done"
    assert request(api, "POST", path, json={"version": 1}).status_code == 409
    assert request(api, "POST", path.replace("/1/done", "/9/done"), json={"version": 2}).status_code == 404


def queued_plan(api):
    task = upload(api)
    run = start_plan(api, task["entry_id"])
    response = request(api, "POST", f"/seeker/agents/runs/{run["id"]}/confirm")
    assert response.status_code == 200
    return api.db.tables["agent_tasks"][0]


def test_reservations_use_the_first_free_slot_and_the_owner_storage_path(api):
    rows = [db.rpc("reserve_resume", actor=api.a, filename="example.pdf", mime="application/pdf", size_bytes=10)
            for _ in range(5)]
    assert [r["upload_slot"] for r in rows] == [1, 2, 3, 4, 5]
    assert all(r["storage_path"] == f"{api.a}/{r["id"]}" and r["upload_state"] == "pending" for r in rows)
    with pytest.raises(db.Refused, match="resume_limit"):
        db.rpc("reserve_resume", actor=api.a, filename="six.pdf", mime="application/pdf", size_bytes=10)
    db.delete("resumes", id=db.eq(rows[1]["id"]), owner_id=db.eq(api.a))
    row = db.rpc("reserve_resume", actor=api.a, filename="new.pdf", mime="application/pdf", size_bytes=10)
    assert row["upload_slot"] == 2
    with pytest.raises(db.Refused):
        db.rpc("complete_resume_upload", actor=api.b, resume=row["id"])
    assert api.db.row("resumes", id=row["id"])["upload_state"] == "pending"
    assert db.rpc("complete_resume_upload", actor=api.a, resume=row["id"])["upload_state"] == "completed"


@pytest.mark.parametrize("change", [
    {"state": "preparing"}, {"receipt": None}, {"skills": None},
    {"skills": [{"skill": "SQL", "questions": ["Question?"] * 2}]},
    {"skills": [{"skill": "x" * 121, "questions": ["Question?"] * 3}]},
    {"skills": [{"skill": "SQL", "questions": [" "] * 3}]},
    {"skills": [{"skill": "SQL", "questions": [3] * 3}]},
    {"skills": [{"skill": "SQL", "questions": ["Question?"] * 3, "practised_at": "already"}]},
    {"skills": [{"skill": "SQL", "questions": ["Question?"] * 3}] * 2},
])
def test_invalid_practice_output_leaves_the_task_and_mission_unchanged(api, change):
    queued = queued_plan(api)
    claimed = db.rpc("claim_agent_task", task=queued["id"])[0]
    before = copy.deepcopy(api.db.tables)
    pack = {"state": "ready", "receipt": {}, "skills": []} | change
    with pytest.raises(db.Refused, match="invalid_practice"):
        db.rpc("complete_agent_task", task=queued["id"], token=claimed["claim_token"], result=pack)
    assert api.db.tables == before


def test_invalid_confirmation_rolls_back_the_mission_steps_and_event(api):
    task = upload(api)
    run = start_plan(api, task["entry_id"])
    saved = api.db.row("agent_checkpoints", run_id=run["id"])
    saved["state"]["draft"]["steps"].append({"task": "Invalid step", "weeks": 0})
    before = copy.deepcopy(api.db.tables)
    with pytest.raises(db.Refused, match="invalid_plan_step"):
        db.rpc("confirm_coach_plan", actor=api.a, run=run["id"], expected_version=run["version"])
    assert api.db.tables == before


def test_retry_backoff_and_exhaustion_clear_the_claim(api):
    queued = queued_plan(api)
    task_id = queued["id"]
    for attempt in range(1, 4):
        queued = api.db.row("agent_tasks", id=task_id)
        queued["next_at"] = (now() - timedelta(seconds=1)).isoformat()
        claimed = db.rpc("claim_agent_task", task=task_id)[0]
        assert claimed["attempts"] == attempt
        before = now()
        assert db.rpc("retry_agent_task", task=task_id, token=claimed["claim_token"], error_code="unavailable")
        queued = api.db.row("agent_tasks", id=task_id)
        assert datetime.fromisoformat(queued["next_at"]) >= before + timedelta(minutes=attempt)
        assert queued["claim_token"] is queued["claim_expiry"] is None
        assert queued["state"] == ("failed" if attempt == 3 else "pending")
        assert bool(queued["finished_at"]) == (attempt == 3)
        assert not db.rpc("claim_agent_task", task=task_id)
    assert not db.rpc("complete_agent_task", task=uid(), token=uid(), result={})
    with pytest.raises(db.Refused, match="invalid_error_code"):
        db.rpc("retry_agent_task", task=task_id, token=uid(), error_code="raw error")


def test_an_expired_third_claim_is_finished_without_running_again(api):
    queued = queued_plan(api)
    queued.update(attempts=2)
    claimed = db.rpc("claim_agent_task", task=queued["id"])[0]
    queued["claim_expiry"] = (now() - timedelta(seconds=1)).isoformat()
    assert not db.rpc("claim_agent_task", task=queued["id"])
    assert queued["state"] == "failed" and queued["safe_error_code"] == "exhausted"
    assert queued["finished_at"] and queued["claim_token"] is None
    assert not db.rpc("retry_agent_task", task=queued["id"], token=claimed["claim_token"], error_code="unavailable")


def test_practice_completion_rejects_foreign_stale_and_unknown_skills(api):
    queued = queued_plan(api)
    claim = db.rpc("claim_agent_task", task=queued["id"])[0]
    pack = {"state": "ready", "receipt": {}, "skills": [{"skill": "SQL", "questions": ["Question?"] * 3}]}
    assert db.rpc("complete_agent_task", task=queued["id"], token=claim["claim_token"], result=pack)
    mission = api.db.row("missions", id=queued["mission_id"])
    for actor, version, skill in [(api.b, 2, "SQL"), (api.a, 1, "SQL"), (api.a, 2, "Unknown")]:
        before = copy.deepcopy(api.db.tables)
        with pytest.raises(db.Refused):
            db.rpc("complete_practice_skill", actor=actor, mission=mission["id"], expected_version=version, skill=skill)
        assert api.db.tables == before
    result = db.rpc("complete_practice_skill", actor=api.a, mission=mission["id"], expected_version=2, skill="SQL")
    assert result["version"] == 3 and result["practice"]["skills"][0]["practised_at"]


@pytest.mark.parametrize("field,value", [("checkpoint", None), ("calls", None), ("calls", -1), ("new_status", "done")])
def test_invalid_coach_saves_do_not_change_the_run_or_checkpoint(api, field, value):
    task = upload(api)
    run = start_plan(api, task["entry_id"])
    row = api.db.row("agent_runs", id=run["id"])
    args = {"actor": api.a, "run": run["id"], "expected_version": row["version"], "new_status": row["status"],
        "new_context": row["context"], "new_reply": row["reply"], "new_receipt": {},
        "checkpoint": api.db.row("agent_checkpoints", run_id=run["id"])["state"], "calls": row["model_calls"]}
    before = copy.deepcopy(api.db.tables)
    with pytest.raises(db.Refused, match="invalid_run_state"):
        db.rpc("save_coach_run", **(args | {field: value}))
    assert api.db.tables == before


def test_the_http_boundary_applies_filters_order_and_limit(api):
    for n in range(3):
        api.db.add("resumes", {"owner_id": api.a, "file_name": str(n)})
    api.db.add("resumes", {"owner_id": api.b, "file_name": "foreign"})
    rows = db.select("resumes", owner_id=db.eq(api.a), order="file_name.desc", limit="2", select="file_name")
    assert rows == [{"file_name": "2"}, {"file_name": "1"}]
    assert db.update("resumes", {"file_name": "changed"}, owner_id=db.eq(api.b))[0]["owner_id"] == api.b
    assert [r["file_name"] for r in db.select("resumes", owner_id=db.eq(api.a), order="file_name")] == ["0", "1", "2"]


def saved_coach(api, actor=None, analysis=None):
    owner = actor or api.a
    if analysis is None:
        resume = api.db.add("resumes", {"owner_id": owner, "upload_state": "completed"})
        analysis = api.db.add("resume_analyses", {"owner_id": owner, "resume_id": resume["id"],
                                               "state": "completed", "result": {}})
    run = api.db.add("agent_runs", {"owner_id": owner, "source_analysis_id": analysis["id"],
        "source_version": 1, "agent": "career_coach", "status": "paused_for_user", "goal": "Learn SQL",
        "reply": "Which project?", "context": {"ctx": {"entry_id": analysis["id"], "private": "internal"}},
        "receipt": {"model_used": False}})
    api.db.add("agent_checkpoints", {"run_id": run["id"],
        "state": {"waiting_for": "user", "messages": [{"role": "system", "content": "internal"}], "draft": None}})
    return analysis, run


def test_reopening_an_analysis_restores_only_its_latest_coach(api):
    analysis, old = saved_coach(api)
    _, latest = saved_coach(api, analysis=analysis)
    old["started_at"] = "2026-01-01T00:00:00+00:00"
    saved_coach(api)
    response = request(api, "GET", f"/seeker/agents/entries/{analysis["id"]}/coach")
    assert response.status_code == 200
    body = response.json()
    assert body["run"]["id"] == latest["id"]
    assert body["run"]["waiting_for"] == "user"
    assert body["run"]["receipt"] == {"model_used": False}
    assert body["mission"] is None
    assert "internal" not in response.text
    assert "checkpoint" not in body["run"] and "context" not in body["run"]
    assert api.db.tables["missions"] == []


def test_restore_denies_foreign_missing_and_invalid_analyses(api):
    analysis, _ = saved_coach(api)
    path = f"/seeker/agents/entries/{analysis["id"]}/coach"
    foreign = request(api, "GET", path, actor=api.b)
    missing = request(api, "GET", f"/seeker/agents/entries/{uid()}/coach", actor=api.b)
    assert foreign.status_code == missing.status_code == 404
    assert foreign.json() == missing.json()
    assert request(api, "GET", "/seeker/agents/entries/invalid/coach").status_code == 404
    for actor in (api.recruiter, api.admin):
        assert request(api, "GET", path, actor=actor).status_code == 403
    assert api.client.get(path).status_code == 401


def test_restore_returns_no_run_until_one_exists_and_reloads_confirmed_mission(api):
    analysis, run = saved_coach(api)
    path = f"/seeker/agents/entries/{analysis["id"]}/coach"
    api.db.tables["agent_runs"].clear()
    assert request(api, "GET", path).json() == {"run": None, "mission": None}
    api.db.tables["agent_runs"].append(run)
    mission = api.db.add("missions", {"owner_id": api.a, "goal": "Learn SQL"})
    run["context"]["mission_id"] = mission["id"]
    run["status"] = "done"
    restored = request(api, "GET", path).json()
    assert restored["mission"]["id"] == mission["id"]
    assert len(api.db.tables["missions"]) == 1
    mission["owner_id"] = api.b
    assert request(api, "GET", path).json()["mission"] is None


def test_unused_resume_delete_removes_analysis_and_file(api):
    task = upload(api)
    resume = api.db.tables["resumes"][0]
    assert request(api, "DELETE", f"/seeker/resumes/{resume['id']}", actor=api.b).status_code == 404
    assert api.db.objects
    assert request(api, "DELETE", f"/seeker/resumes/{resume['id']}").json() == {"deleted": True}
    assert request(api, "GET", f"/seeker/logbook/{task['entry_id']}").status_code == 404
    assert api.db.objects == {}


def test_coach_session_alone_protects_resume(api):
    task = upload(api)
    start_plan(api, task["entry_id"])
    before = copy.deepcopy(api.db.tables)
    response = request(api, "DELETE", f"/seeker/resumes/{api.db.tables['resumes'][0]['id']}")
    assert response.status_code == 409
    assert api.db.tables == before
    assert api.db.objects


def test_worker_batch_orders_ties_and_recovers_expired_claims(api):
    due = (now() - timedelta(seconds=1)).isoformat()
    future = (now() + timedelta(seconds=1)).isoformat()
    for n in [4, 2, 1, 3, 6, 5, 7, 8]:
        mission = api.db.add("missions", {"owner_id": api.a, "goal": "Learn SQL", "status": "active"})
        api.db.add("agent_tasks", {"id": str(uuid.UUID(int=n)), "owner_id": api.a,
            "mission_id": mission["id"], "action": "practice", "source_version": 1, "attempts": 0,
            "state": "pending" if n <= 4 or n == 7 else "running",
            "next_at": future if n == 7 else due,
            "claim_expiry": future if n == 8 else due, "claim_token": None})
    api.monkeypatch.setattr(practice, "build", lambda *args, **kwargs: {"state": "ready", "skills": [], "receipt": {}})
    claimed = []
    original = api.db.mutate

    def record(name, args):
        if name == "claim_agent_task":
            claimed.append(uuid.UUID(args["task"]).int)
        return original(name, args)

    api.monkeypatch.setattr(api.db, "mutate", record)
    assert worker.run_due() == {"claimed": 3, "done": 3, "retry": 0}
    assert claimed == [1, 2, 3]
    assert worker.run_due() == {"claimed": 3, "done": 3, "retry": 0}
    assert claimed == [1, 2, 3, 4, 5, 6]
    assert worker.run_due() == {"claimed": 0, "done": 0, "retry": 0}


def test_xray_private_document_and_owner_only(api):
    import base64

    task = upload(api, "Skills: Python Excel SQL")
    entry_id = task["entry_id"]
    path = f"/seeker/logbook/{entry_id}/xray"
    response = request(api, "GET", path)
    assert response.status_code == 200, response.text
    body = response.json()
    assert "Python" in body["pages"][0]["text"]
    assert base64.b64decode(body["document"]) == next(iter(api.db.objects.values()))
    assert body["proofs"][0]["page"] == 1
    assert response.headers["cache-control"] == "no-store"
    assert "storage_path" not in response.text and "https://" not in response.text
    before = len([r for r in api.db.requests if "/storage/" in r.url.path])
    assert request(api, "GET", path, actor=api.b).status_code == 404
    assert request(api, "GET", path, actor=api.recruiter).status_code == 403
    assert request(api, "GET", path, actor=api.admin).status_code == 403
    assert len([r for r in api.db.requests if "/storage/" in r.url.path]) == before


def test_photo_analysis_removes_only_the_photo_and_keeps_private_result(api):
    from app.services.resume_text import ExtractedText, FileKind

    api.monkeypatch.setattr(testing, "extract_text", lambda data: ExtractedText(
        text="Example Candidate\nPython Excel SQL projects and experience", kind=FileKind.PNG, method="image-ocr"))
    response = request(api, "POST", "/seeker/tasks", files={"file": ("photo.png", b"\x89PNG\r\n\x1a\n", "image/png")},
                       data={"role_id": "data-analyst", "level": "junior"})
    assert response.status_code == 200, response.text
    task = request(api, "GET", f"/seeker/tasks/{response.json()['id']}").json()
    assert task["status"] == "completed", task
    row = api.db.tables["resumes"][0]
    assert row["storage_path"] not in api.db.objects
    assert row["parsed_data"]["file_removed"] is True
    path = f"/seeker/logbook/{task['entry_id']}"
    assert request(api, "GET", path).status_code == 200
    assert request(api, "GET", path, actor=api.b).status_code == 404
    assert request(api, "GET", path + "/xray").status_code == 404
    assert request(api, "GET", path + "/xray", actor=api.b).status_code == 404
    assert request(api, "GET", path + "/xray", actor=api.recruiter).status_code == 403
    assert request(api, "GET", "/seeker/resumes").json()[0]["file_removed"] is True


def test_delete_dependency_is_a_store_exception_not_an_http_error(api):
    task = upload(api)
    start_plan(api, task["entry_id"])
    resume = api.db.tables["resumes"][0]
    with scope.use(scope.Scope(api.a, "job_seeker")):
        with pytest.raises(seeker_store.ResumeInUse):
            seeker_store.delete_resume(resume["id"])
    assert request(api, "DELETE", f"/seeker/resumes/{resume['id']}").status_code == 409
    def refused(name, **args):
        raise db.Refused("unrelated_refusal")

    api.monkeypatch.setattr(db, "rpc", refused)
    with scope.use(scope.Scope(api.a, "job_seeker")):
        with pytest.raises(db.Refused):
            seeker_store.delete_resume(resume["id"])


def test_twin_uses_only_the_signed_in_seekers_saved_skills(api):
    api.db.add("seeker_profiles", {"user_id": api.b, "skills": ["Python"]})
    api.db.add("seeker_profiles", {"user_id": api.a, "skills": [" sql ", "SQL", "unlisted"]})
    path = "/seeker/twin/data-analyst"
    assert request(api, "GET", path).json() == {
        "matched": ["SQL"], "missing": ["Python", "Statistics", "Excel", "Tableau"],
    }
    assert request(api, "GET", path, api.b).json()["matched"] == ["Python"]
    assert request(api, "GET", path, api.recruiter).status_code == 403
    assert api.client.get(path).status_code == 401
    assert request(api, "GET", "/seeker/twin/unknown").status_code == 404
    api.db.down = True
    assert request(api, "GET", path).status_code == 503
