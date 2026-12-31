import copy
import re
import socket
import uuid
from datetime import UTC, datetime, timedelta

import httpx
import jwt
import pytest

from app.agents import events, orchestrator, recruitment, store
from app.api import jobs
from app.db import supabase as db
from app.llm.client import BudgetExceeded, LLMUnavailable, ToolReply
from tests.conftest import make_token


def uid():
    return str(uuid.uuid4())


class Database:
    def __init__(self):
        self.tables = {t: [] for t in ("company_members", "companies", "jobs", "applications", "resumes", "resume_analyses",
                                     "application_requests", "request_approvals", "application_status_history", "agent_runs", "agent_checkpoints", "seeker_profiles",
                                     "profiles", "application_emails")}
        self.calls = []
        self.audit = []
        self.contact_rule = True
        self.pending_stale = False
        self.rule_notifications = 0
        self.clock = datetime(2026, 11, 1, tzinfo=UTC)

    def now(self):
        # The clock only moves forward, so history order never depends on the host.
        self.clock += timedelta(seconds=1)
        return self.clock.isoformat()

    def add(self, table, **fields):
        row = {"id": uid(), **fields}
        if table == "jobs":
            row.setdefault("draft_version", 1)
        self.tables[table].append(row)
        return row

    def one(self, table, **fields):
        return next((r for r in self.tables[table] if all(r.get(k) == v for k, v in fields.items())), None)

    def require(self, table, **fields):
        row = self.one(table, **fields)
        if row is None:
            raise db.Refused("not_found")
        return row

    def actor_application(self, a):
        row = self.require("applications", id=a["application"])
        j = self.require("jobs", id=row["job_id"])
        self.require("company_members", user_id=a["actor"], company_id=j["company_id"])
        return row

    def rpc(self, name, a):
        if name == "read_applicant_names":
            self.require("company_members", company_id=a["company"], user_id=a["actor"])
            result = []
            for row in self.tables["applications"]:
                job = self.require("jobs", id=row["job_id"])
                if row["id"] in a["selected"] and job["company_id"] == a["company"]:
                    profile = self.one("profiles", id=row["seeker_id"]) or {}
                    result.append({"id": row["id"], "applicant_name": profile.get("full_name") or "Applicant unavailable",
                                   "job_title": job["title"]})
            return result
        if name == "contact_preparation_allowed":
            self.actor_application(a)
            if not self.contact_rule:
                self.rule_notifications = 1
            return self.contact_rule
        if name == "recommended_jobs":
            p = self.one("seeker_profiles", user_id=a["actor"]) or {"skills": []}
            owned = {skill.strip().lower() for skill in p["skills"]}
            rows = []
            for r in self.tables["jobs"]:
                if r["status"] != "published" or any(
                    r.get("id" if key == "job_id" else key) != a[key]
                    for key in ("job_id", "location", "work_type", "experience_level", "industry") if key in a
                ):
                    continue
                salary = r.get("salary_max")
                if salary is None:
                    salary = r.get("salary_min")
                if "min_salary" in a and (salary is None or float(salary) < float(a["min_salary"])):
                    continue
                matched = [skill for skill in r["required_skills"] if skill.strip().lower() in owned]
                missing = [skill for skill in r["required_skills"] if skill.strip().lower() not in owned]
                rows.append(dict(r, coverage=len(matched) / max(len(r["required_skills"]), 1),
                                 matched_skills=matched, missing_skills=missing,
                                 applied=self.one("applications", job_id=r["id"], seeker_id=a["actor"]) is not None))
            return sorted(rows, key=lambda r: -r["coverage"])[a["page_offset"]:a["page_offset"] + a["page_size"]]
        if name == "save_company_profile":
            self.require("company_members", company_id=a["company"], user_id=a["actor"])
            row = self.require("companies", id=a["company"])
            row.update(a["fields"], verification_status="re_review")
            return row
        if name == "review_company":
            row = self.require("companies", id=a["company"])
            row.update(verification_status=a["decision"])
            return row
        if name == "save_company_job":
            self.require("company_members", company_id=a["company"], user_id=a["actor"])
            row = self.require("jobs", id=a["job"], company_id=a["company"]) if a["job"] else self.add("jobs", company_id=a["company"])
            if row.get("status", "draft") not in ("draft", "rejected"):
                raise db.Refused("invalid_job_state")
            row.update(a["fields"], status="draft")
            return row
        if name in ("submit_company_job", "review_checked_job", "manage_company_job"):
            row = self.require("jobs", id=a["job"])
            if name == "submit_company_job":
                if row["status"] not in ("draft", "rejected"):
                    raise db.Refused("invalid_job_state")
                row["status"] = "pending_review"
            elif name == "review_checked_job":
                if a["expected_version"] != row["draft_version"]:
                    raise db.Refused("job_review_changed")
                if row["status"] != "pending_review" or (a["decision"] == "rejected" and not a["note"]):
                    raise db.Refused("invalid_review")
                row.update(status=a["decision"], review_note=a["note"])
            elif a["action"] == "delete":
                if row["status"] not in ("draft", "rejected"):
                    raise db.Refused("invalid_job_state")
                self.tables["jobs"].remove(row)
            else:
                states = {"close": ("published", "closed"), "reopen": ("closed", "pending_review")}
                old, new = states[a["action"]]
                if row["status"] != old:
                    raise db.Refused("invalid_job_state")
                row["status"] = new
            return row
        if name == "apply_to_job":
            if self.one("applications", job_id=a["job"], seeker_id=a["actor"]):
                raise db.Refused("duplicate")
            self.require("jobs", id=a["job"], status="published")
            self.require("resumes", id=a["resume"], owner_id=a["actor"], upload_state="completed")
            row = self.add("applications", job_id=a["job"], seeker_id=a["actor"], resume_id=a["resume"], cover_note=a["note"],
                           status="applied", applied_at=self.now())
            self.add("application_status_history", id=len(self.tables["application_status_history"]) + 1,
                     application_id=row["id"], to_status="applied", changed_at=row["applied_at"], changed_by=str(a["actor"]))
            return row
        if name in ("withdraw_application", "change_application_status", "reject_application"):
            row = self.require("applications", id=a["application"], seeker_id=a["actor"]) if name == "withdraw_application" else self.actor_application(a)
            if row["status"] in ("withdrawn", "hired", "rejected"):
                raise db.Refused("invalid_application_state")
            next_status = "withdrawn" if name == "withdraw_application" else "rejected" if name == "reject_application" else a["next_status"]
            self.add("application_status_history", id=len(self.tables["application_status_history"]) + 1,
                     application_id=row["id"], from_status=row["status"], to_status=next_status, changed_at=self.now(),
                     changed_by=str(a["actor"]))
            if name == "reject_application":
                row["rejection_reason"] = a["reason"]
            row.update(status=next_status, **a.get("interview", {}))
            return row
        if name in ("set_company_auto_reports", "read_company_auto_reports"):
            self.require("company_members", user_id=a["actor"], company_id=a["company"])
            company = self.require("companies", id=a["company"])
            if name == "set_company_auto_reports":
                company["auto_reports_by"] = a["actor"] if a["enabled"] else None
                company["auto_reports_version"] = company.get("auto_reports_version", 0) + 1
            return {"enabled": company.get("auto_reports_by") is not None,
                    "by_me": company.get("auto_reports_by") == a["actor"], "version": company.get("auto_reports_version", 0)}
        if name == "auto_report_allowed":
            company = self.one("companies", id=a["company"])
            return bool(company and company.get("auto_reports_by") == a["actor"]
                        and self.one("company_members", user_id=a["actor"], company_id=a["company"]))
        if name == "pending_auto_reports":
            rows = []
            for company in self.tables["companies"]:
                actor = company.get("auto_reports_by")
                if not actor or not self.one("company_members", user_id=actor, company_id=company["id"]):
                    continue
                for job in (j for j in self.tables["jobs"] if j["company_id"] == company["id"]):
                    for row in self.tables["applications"]:
                        existing = self.one("agent_runs", application_id=row["id"], owner_id=actor)
                        # A half-done run counts as waiting once it is old enough.
                        open_run = existing and existing["status"] in ("preparing", "running") and self.pending_stale
                        if row["job_id"] == job["id"] and row["status"] not in ("withdrawn", "hired", "rejected") \
                                and (not existing or open_run):
                            rows.append({"application_id": row["id"], "company_id": company["id"], "actor": actor, "version": 1})
            return rows[:a["batch_size"]]
        if name == "queue_application_email":
            row = self.actor_application(a)
            latest = max(self.tables["application_status_history"], key=lambda h: h["id"])
            if latest["id"] != a["history"] or latest["to_status"] in ("applied", "withdrawn"):
                raise db.Refused("email_unavailable")
            if self.one("application_emails", history_id=a["history"]):
                raise db.Refused("email_already_sent")
            return self.add("application_emails", application_id=row["id"], recipient_id=row["seeker_id"], history_id=a["history"],
                            kind="interview_arranged" if latest["to_status"] == "interview" else "status_changed",
                            subject=a["exact_subject"], body=a["exact_body"], approved_by=a["actor"], state="queued")
        if name == "save_application_request":
            self.actor_application(a)
            if not a["request"]:
                return self.add("application_requests", application_id=a["application"], draft=a["content"], version=1, shared_at=None, reply=None)
            row = self.require("application_requests", id=a["request"], application_id=a["application"])
            if row["version"] != a["expected_version"] or row["shared_at"]:
                raise db.Refused("stale_request")
            row.update(draft=a["content"], version=row["version"] + 1)
            return row
        if name in ("approve_application_request", "share_application_request", "reply_application_request"):
            row = self.require("application_requests", id=a["request"])
            if name == "reply_application_request":
                self.require("applications", id=row["application_id"], seeker_id=a["actor"])
                if not row["shared_at"] or row["reply"]:
                    raise db.Refused("request_unavailable")
                row.update(reply=a["response"], replied_at=datetime.now(UTC).isoformat())
                return row
            self.actor_application({**a, "application": row["application_id"]})
            if name == "approve_application_request":
                expiry = datetime.fromisoformat(a["expiry"])
                if row["shared_at"] or row["draft"] != a["exact_draft"] or row["version"] != a["expected_version"] or not datetime.now(UTC) < expiry <= datetime.now(UTC) + timedelta(days=1):
                    raise db.Refused("invalid_approval")
                return self.add("request_approvals", request_id=row["id"], recruiter_id=a["actor"], draft=row["draft"], version=row["version"], expires_at=a["expiry"], consumed_at=None)
            approval = self.require("request_approvals", id=a["approval"], request_id=row["id"], recruiter_id=a["actor"])
            if row["shared_at"] or approval["consumed_at"] or approval["draft"] != row["draft"] or approval["version"] != row["version"] or datetime.fromisoformat(approval["expires_at"]) <= datetime.now(UTC):
                raise db.Refused("approval_refused")
            if row.get("run_id"):
                run = self.require("agent_runs", id=row["run_id"], owner_id=a["actor"], status="paused_for_approval")
                run.update(status="paused_for_user", version=run["version"] + 1)
                self.require("agent_checkpoints", run_id=run["id"])["state"]["waiting_for"] = "candidate"
            approval["consumed_at"] = datetime.now(UTC).isoformat()
            row["shared_at"] = approval["consumed_at"]
            return row
        if name == "draft_preparation_request":
            self.actor_application(a)
            run = self.require("agent_runs", id=a["run"], application_id=a["application"], owner_id=a["actor"])
            if run["version"] != a["expected_version"] or run["status"] != "paused_for_approval" or self.one("application_requests", run_id=run["id"]):
                raise db.Refused("stale_run")
            draft = self.require("agent_checkpoints", run_id=run["id"])["state"]["draft"]
            return self.add("application_requests", application_id=a["application"], run_id=run["id"], skill=draft["skill"], draft=draft["question"],
                            version=1, shared_at=None, reply=None)
        if name == "start_application_preparation":
            self.actor_application(a)
            old = self.one("agent_runs", application_id=a["application"], owner_id=a["actor"])
            return old or self.add("agent_runs", application_id=a["application"], owner_id=a["actor"], agent="recruitment", version=1,
                                   status="preparing", context={}, model_calls=0, goal=a["purpose"])
        if name == "save_recruitment_run":
            row = self.require("agent_runs", id=a["run"], owner_id=a["actor"])
            self.actor_application({**a, "application": row["application_id"]})
            if row["version"] != a["expected_version"]:
                raise db.Refused("stale_run")
            row.update(version=row["version"] + 1, status=a["new_status"], context=a["new_context"], reply=a["new_reply"], receipt=a["new_receipt"], model_calls=a["calls"])
            saved = self.one("agent_checkpoints", run_id=row["id"]) or self.add("agent_checkpoints", run_id=row["id"])
            saved["state"] = a["checkpoint"]
            return row["version"]
        raise AssertionError(name)

    def send(self, method, path, **kw):
        self.calls.append((method, path, copy.deepcopy(kw)))
        if path == "/rest/v1/admin_audit_events":
            assert method == "POST"
            row = kw["json"]
            assert set(row) == {"id", "event"}
            assert str(uuid.UUID(row["id"])) == row["id"]
            assert row["event"] in {"request_failed", "request_refused"}
            self.audit.append(copy.deepcopy(row))
            return httpx.Response(201, json=[row])
        if path.startswith("/rest/v1/rpc/"):
            before = copy.deepcopy(self.tables)
            try:
                result = self.rpc(path.rsplit("/", 1)[1], kw["json"])
            except db.Refused:
                self.tables = before
                raise
            return httpx.Response(200, json=copy.deepcopy(result))
        if path.startswith("/storage/"):
            return httpx.Response(200, content=b"synthetic resume")
        assert method == "GET"
        table = path.rsplit("/", 1)[1]
        filters = kw.get("params", {})
        rows = copy.deepcopy(self.tables[table])
        for key, value in filters.items():
            if key in ("select", "order", "limit", "offset"):
                continue
            if key == "jobs.company_id":
                rows = [r for r in rows if self.require("jobs", id=r["job_id"])["company_id"] == value[3:]]
            elif key == "or":
                condition = re.fullmatch(
                    r"\(salary_max\.gte\.([0-9.]+),and\(salary_max\.is\.null,salary_min\.gte\.\1\)\)", value)
                assert condition
                rows = [
                    r for r in rows
                    if (salary := r.get("salary_max") if r.get("salary_max") is not None else r.get("salary_min"))
                    is not None and float(salary) >= float(condition[1])
                ]
            elif value == "not.is.null":
                rows = [r for r in rows if r.get(key) is not None]
            elif value.startswith("eq."):
                rows = [r for r in rows if str(r.get(key)) == value[3:]]
            elif value.startswith("in.("):
                rows = [r for r in rows if str(r.get(key)) in value[4:-1].split(",")]
            elif value.startswith("ilike."):
                rows = [r for r in rows if value[7:-1].casefold() in r[key].casefold()]
            else:
                raise AssertionError((key, value))
        for order in reversed(filters.get("order", "").split(",")):
            if order:
                field, _, direction = order.partition(".")
                rows.sort(key=lambda r: str(r.get(field, "")), reverse=direction == "desc")
        offset = int(filters.get("offset", 0))
        rows = rows[offset:offset + int(filters.get("limit", 100))]
        projection = filters.get("select", "")
        if table == "company_members" and "companies(" in projection:
            rows = [{"companies": copy.deepcopy(self.one("companies", id=row["company_id"]))} for row in rows]
        if table == "jobs" and "companies(name" in projection:
            for row in rows:
                row["companies"] = self.one("companies", id=row["company_id"])
        if table == "applications" and "jobs(title,companies(name))" in projection:
            for row in rows:
                job = self.one("jobs", id=row["job_id"])
                company = self.one("companies", id=job["company_id"]) if job else None
                row["jobs"] = {"title": job["title"], "companies": {"name": company["name"]} if company else None} if job else None
        return httpx.Response(200, json=rows)


@pytest.fixture
def journey(monkeypatch, profiles, client, request):
    token_now = getattr(request, "param", datetime.now(UTC))
    database = Database()
    def no_network(*args, **kw):
        pytest.fail("network access is forbidden")
    monkeypatch.setattr(socket.socket, "connect", no_network)
    monkeypatch.setattr(socket, "create_connection", no_network)
    monkeypatch.setattr(db, "_send", database.send)
    actors = {role: uuid.uuid4() for role in ("recruiter", "job_seeker", "admin", "foreign", "other")}
    for role, actor in actors.items():
        profiles[actor] = {"role": {"foreign": "recruiter", "other": "job_seeker"}.get(role, role), "account_status": "active"}
    company = database.add("companies", name="Synthetic Company", verification_status="pending")
    database.add("company_members", user_id=str(actors["recruiter"]), company_id=company["id"])
    job = database.add("jobs", company_id=company["id"], title="Data analyst", description="Review data", location="Remote",
                       work_type="full_time", work_mode="remote", experience_level="entry", required_skills=["SQL"], education_requirement=None,
                       vacancy_count=1, application_deadline=None, status="published")
    resume = database.add("resumes", owner_id=str(actors["job_seeker"]), upload_state="completed", storage_path=uid(), mime_type="application/pdf")
    application = database.add("applications", job_id=job["id"], resume_id=resume["id"], seeker_id=str(actors["job_seeker"]), status="applied",
                               applied_at="2026-11-01T00:00:00Z", match_score=99)
    database.add("resume_analyses", resume_id=resume["id"], owner_id=str(actors["job_seeker"]), state="completed",
                 result={"profile": {"skills": ["SQL"]}, "assessment": {}, "markdown": "SQL", "clean_markdown": "SQL"})
    database.add("seeker_profiles", user_id=str(actors["job_seeker"]), skills=["SQL"])
    database.tables["profiles"].append({"id": str(actors["job_seeker"]), "full_name": "Aina Example"})
    request = database.add("application_requests", application_id=application["id"], draft="Please describe your SQL experience.", version=1, shared_at=None, reply=None)
    run_id = uid()
    tokens = {role: make_token(actor, issued_at=int(token_now.timestamp())) for role, actor in actors.items()}

    class TokenClock(datetime):
        @classmethod
        def now(cls, tz=None):
            return token_now.astimezone(tz)

    monkeypatch.setattr(jwt.api_jwt, "datetime", TokenClock)
    def call(method, path, role="recruiter", **kw):
        return client.request(method, path, headers={"Authorization": f"Bearer {tokens[role]}"}, **kw)
    def no_local(*a, **kw):
        raise AssertionError("local storage must not be used")
    monkeypatch.setattr(store, "_write", no_local)
    monkeypatch.setattr(events, "_load", no_local)
    monkeypatch.setattr(recruitment.logbook, "get_entry", no_local)
    return database, call, actors, company["id"], job["id"], application["id"], request["id"], run_id, profiles


@pytest.mark.parametrize("journey", [datetime(2020, 1, 1, tzinfo=UTC), datetime(2040, 1, 1, tzinfo=UTC)], indirect=True)
def test_journey_token_clock_is_stable_and_rejects_invalid_times(journey, request):
    from app.core.config import get_settings
    from app.core.security import decode_access_token
    from fastapi import HTTPException

    actor = journey[2]["foreign"]
    now = request.node.callspec.params["journey"]
    issued_at = int(now.timestamp())
    assert decode_access_token(make_token(actor, issued_at=issued_at), get_settings())["sub"] == str(actor)
    with pytest.raises(HTTPException) as expired:
        decode_access_token(make_token(actor, expires_in=-60, issued_at=issued_at), get_settings())
    assert expired.value.status_code == 401
    with pytest.raises(HTTPException) as future:
        decode_access_token(make_token(actor, issued_at=issued_at + 300), get_settings())
    assert future.value.status_code == 401


def route_cases(j):
    _, _, _, c, job, a, r, run, _ = j
    values = {"company_id": c, "job_id": job, "application_id": a, "request_id": r, "run_id": run}
    for router, good, wrong in ((jobs.recruiter, "recruiter", "job_seeker"), (jobs.seeker, "job_seeker", "recruiter"), (jobs.admin, "admin", "recruiter")):
        for route in router.routes:
            path = route.path
            for key, value in values.items():
                path = path.replace("{" + key + "}", value)
            yield route, path, good, wrong


def test_every_protected_route_refuses_wrong_role_and_disabled_user(journey):
    database, call, actors, c, _, _, _, _, profiles = journey
    for route, path, good, wrong in route_cases(journey):
        for method in route.methods:
            assert call(method, path, wrong, params={"company_id": c}, json={}).status_code == 403, path
            profiles[actors[good]]["account_status"] = "disabled"
            assert call(method, path, good, params={"company_id": c}, json={}).status_code == 403, path
            profiles[actors[good]]["account_status"] = "active"
    assert database.audit
    assert all(path == "/rest/v1/admin_audit_events" for _, path, _ in database.calls)


JOB = {"title": "Data analyst", "description": "Review data", "work_type": "full_time", "work_mode": "remote", "experience_level": "entry"}


def body_for(path, j):
    if path.endswith("/request"):
        return {"expected_version": 1}
    if path.endswith("/continue"):
        return {"expected_version": 1, "request_id": j[6]}
    if path.endswith("/company"):
        return {"name": "Synthetic Company"}
    if path.endswith("/interview"):
        return {"interview_at": "2026-12-01T10:00:00Z", "interview_mode": "phone"}
    if path.endswith("/status"):
        return {"status": "shortlisted"}
    if path.endswith("/talent-pool"):
        return {"skills": ["SQL"]}
    if path.endswith("/ask"):
        return {"question": "Has this applicant used SQL?"}
    if path.endswith("/extract-skills"):
        return {"text": "SQL"}
    if path.endswith("/auto-reports"):
        return {"enabled": True}
    if path.endswith("/email"):
        return {"history_id": 1, "subject": "Subject", "body": "Body"}
    if path.endswith("/approve"):
        return {"expected_version": 1, "exact_draft": "Please describe your SQL experience.", "expiry": (datetime.now(UTC) + timedelta(hours=1)).isoformat()}
    if path.endswith("/share"):
        return {"approval_id": uid()}
    if "/requests" in path:
        return {"content": "Please share your evidence."}
    return JOB


def test_every_recruiter_route_refuses_other_company_before_sensitive_work(journey):
    database, call, _, c, _, _, _, _, _ = journey
    for route, path, good, _ in route_cases(journey):
        if good != "recruiter":
            continue
        for method in route.methods:
            response = call(method, path, "foreign", params={"company_id": c}, json=body_for(path, journey))
            if path == "/recruiter/companies":
                assert response.status_code == 200 and response.json() == []
            else:
                assert response.status_code == 404, (path, response.text)
    assert all((method == "GET" and path.startswith("/rest/v1/")) or
               (method == "POST" and path == "/rest/v1/admin_audit_events") for method, path, _ in database.calls)
    assert database.audit


def test_seeker_foreign_ids_are_hidden(journey):
    database, call, _, _, _, a, r, _, _ = journey
    for method, path, body in (("GET", f"/seeker/applications/{a}", {}), ("POST", f"/seeker/applications/{a}/withdraw", {}),
                               ("GET", f"/seeker/applications/{a}/history", {}), ("GET", f"/seeker/applications/{a}/requests", {}),
                               ("POST", f"/seeker/applications/{a}/requests/{r}/reply", {"response": "Evidence"})):
        assert call(method, path, "other", json=body).status_code == 404
    assert not any("/rpc/" in path for _, path, _ in database.calls)


def test_resume_download_rechecks_membership_and_hides_storage(journey):
    database, call, actors, c, _, a, _, _, _ = journey
    path = f"/recruiter/applications/{a}/resume?company_id={c}"
    response = call("GET", path)
    assert response.status_code == 200
    assert response.content == b"synthetic resume"
    assert response.headers["cache-control"] == "no-store"
    database.tables["company_members"].clear()
    database.calls.clear()
    assert call("GET", path).status_code == 404
    assert not any("/storage/" in p for _, p, _ in database.calls)


def test_an_application_whose_resume_was_deleted_still_opens(journey):
    database, call, actors, c, _, a, _, _, _ = journey
    row = next(r for r in database.tables["applications"] if r["id"] == a)
    row["resume_id"] = None
    database.calls.clear()
    response = call("GET", f"/recruiter/applications/{a}?company_id={c}")
    assert response.status_code == 200, response.text
    assert all(skill["evidence_level"] == "missing" for skill in response.json()["skills"])
    assert response.json()["match"] == 0
    # An empty resume id must not trigger any database lookup.
    assert not any("eq.None" in str(kw.get("params")) for _, _, kw in database.calls)
    assert call("GET", f"/recruiter/applications/{a}/resume?company_id={c}").status_code == 404
    assert not any("/storage/" in p for _, p, _ in database.calls)


def test_applicants_always_arrive_in_order_without_scores(journey):
    database, call, actors, c, job, a, _, _, _ = journey
    second = database.add("applications", job_id=job, seeker_id=str(actors["other"]), status="applied", applied_at="2026-11-02T00:00:00Z", match_score=0)
    response = call("GET", f"/recruiter/jobs/{job}/applicants", params={"company_id": c, "sort": "match_score", "min_score": 50})
    assert response.status_code == 200
    assert [r["id"] for r in response.json()] == [a, second["id"]]
    assert all("match_score" not in r for r in response.json())
    queries = [kw["params"] for method, path, kw in database.calls
               if method == "GET" and path == "/rest/v1/applications"]
    assert len(queries) == 1
    params = queries[0]
    assert params["order"] == "applied_at.asc,id.asc"
    assert "match_score" not in params["select"]
    assert call("GET", f"/recruiter/jobs/{job}/applicants", params={"company_id": c, "status": "high_score"}).status_code == 422


def test_apply_status_interview_history_withdraw_and_duplicates(journey):
    database, call, actors, c, job, a, _, _, _ = journey
    database.tables["applications"].clear()
    resume = database.tables["resumes"][0]["id"]
    body = {"job_id": job, "resume_id": resume}
    assert call("POST", "/seeker/applications", "other", json=body).status_code == 404
    response = call("POST", "/seeker/applications", "job_seeker", json=body)
    assert response.status_code == 200, response.text
    a = response.json()["id"]
    assert call("POST", "/seeker/applications", "job_seeker", json=body).status_code == 400
    assert call("PUT", f"/recruiter/applications/{a}/status?company_id={c}", json={"status": "shortlisted"}).json()["status"] == "shortlisted"
    assert call("PUT", f"/recruiter/applications/{a}/interview?company_id={c}", json=body_for("/interview", journey)).json()["status"] == "interview"
    history = call("GET", f"/seeker/applications/{a}/history", "job_seeker").json()
    assert [r["to_status"] for r in history] == ["applied", "shortlisted", "interview"]
    # History stores who moved it as a role name, never a user id.
    assert [r["changed_by"] for r in history] == ["candidate", "recruiter", "recruiter"]
    assert str(actors["recruiter"]) not in str(history)
    assert call("GET", "/seeker/applications", "job_seeker").json()[0]["id"] == a
    assert call("GET", f"/seeker/applications/{a}", "job_seeker").json()["id"] == a
    assert call("GET", "/seeker/applications", "other").json() == []
    assert call("POST", f"/seeker/applications/{a}/withdraw", "job_seeker").json()["status"] == "withdrawn"
    assert call("POST", f"/seeker/applications/{a}/withdraw", "job_seeker").status_code == 400


def test_exact_draft_approval_changed_expired_foreign_replayed_and_candidate_reply(journey):
    database, call, actors, c, _, a, r, _, _ = journey
    root = f"/recruiter/applications/{a}/requests"
    params = {"company_id": c}
    assert call("GET", f"/seeker/applications/{a}/requests", "job_seeker").json() == []
    created = call("POST", root, params=params, json={"content": "Please share evidence."})
    assert created.status_code == 200
    r = created.json()["id"]
    root += f"/{r}"
    approval = {"expected_version": 1, "exact_draft": "Different draft", "expiry": (datetime.now(UTC) + timedelta(hours=1)).isoformat()}
    assert call("POST", root + "/approve", params=params, json=approval).status_code == 400
    approval["exact_draft"] = "Please share evidence."
    approved = call("POST", root + "/approve", params=params, json=approval).json()["id"]
    assert call("PUT", root, params=params, json={"content": "Changed draft", "expected_version": 1}).status_code == 200
    assert call("POST", root + "/share", params=params, json={"approval_id": approved}).status_code == 400
    approval.update(expected_version=2, exact_draft="Changed draft", expiry=(datetime.now(UTC) - timedelta(seconds=1)).isoformat())
    assert call("POST", root + "/approve", params=params, json=approval).status_code == 400
    approval["expiry"] = (datetime.now(UTC) + timedelta(hours=1)).isoformat()
    approved = call("POST", root + "/approve", params=params, json=approval).json()["id"]
    foreign = database.add("request_approvals", request_id=r, recruiter_id=str(actors["foreign"]), draft="Changed draft", version=2,
                           expires_at=approval["expiry"], consumed_at=None)
    assert call("POST", root + "/share", params=params, json={"approval_id": foreign["id"]}).status_code == 400
    assert call("POST", root + "/share", params=params, json={"approval_id": approved}).status_code == 200
    assert call("POST", root + "/share", params=params, json={"approval_id": approved}).status_code == 400
    path = f"/seeker/applications/{a}/requests/{r}/reply"
    assert call("POST", path, "other", json={"response": "Evidence"}).status_code == 404
    assert call("POST", path, "job_seeker", json={"response": "I used SQL in a project."}).status_code == 200
    assert call("POST", path, "job_seeker", json={"response": "Again"}).status_code == 400
    assert next(row for row in call("GET", f"/recruiter/applications/{a}/requests", params=params).json() if row["id"] == r)["reply"] == "I used SQL in a project."


def test_job_company_review_and_public_contracts(journey):
    database, call, _, c, job, _, _, _, _ = journey
    params = {"company_id": c}
    assert call("GET", "/recruiter/company", params=params).status_code == 200
    assert call("PUT", "/recruiter/company", params=params, json={"name": "Updated Company"}).status_code == 200
    assert call("GET", "/admin/companies", "admin").status_code == 200
    assert call("POST", f"/admin/companies/{c}/review", "admin", json={"decision": "verified"}).status_code == 200
    response = call("POST", "/recruiter/jobs", params=params, json=JOB)
    assert response.status_code == 200, response.text
    job = response.json()["id"]
    root = f"/recruiter/jobs/{job}"
    assert call("GET", root, params=params).status_code == 200
    assert call("GET", "/recruiter/jobs", params=params).status_code == 200
    assert call("GET", f"/jobs/{job}", "other").status_code == 404
    assert call("PUT", root, params=params, json={**JOB, "title": "Updated analyst"}).status_code == 200
    assert call("POST", root + "/submit", params=params).status_code == 200
    assert call("POST", root + "/submit", params=params).status_code == 400
    assert call("GET", "/admin/jobs", "admin").json()[0]["id"] == job
    assert call("POST", f"/admin/jobs/{job}/review", "admin", json={"decision": "rejected", "category": "Job description", "note": "Clarify duties"}).status_code == 200
    assert call("PUT", root, params=params, json=JOB).status_code == 200
    assert call("POST", root + "/submit", params=params).status_code == 200
    assert call("POST", f"/admin/jobs/{job}/review", "admin", json={"decision": "published", "note": "Checked the job duties."}).status_code == 200
    assert call("GET", f"/jobs/{job}", "other").status_code == 200
    assert call("GET", "/jobs?search=Data&work_mode=remote", "other").status_code == 200
    assert call("POST", root + "/close", params=params).status_code == 200
    assert call("POST", root + "/reopen", params=params).json()["status"] == "pending_review"
    assert call("GET", f"/jobs/{job}", "other").status_code == 404
    draft = call("POST", "/recruiter/jobs", params=params, json=JOB).json()["id"]
    assert call("DELETE", f"/recruiter/jobs/{draft}", params=params).json() == {"deleted": True}
    mine = call("GET", "/seeker/jobs/recommended", "job_seeker").json()[0]
    assert mine["coverage"] == 1 and mine["source"] == "careerbridge"
    for path in ("/jobs?limit=101", "/jobs?offset=-1", "/jobs?work_mode=anything", "/jobs?search=x,or(status.eq.draft)"):
        assert call("GET", path, "other").status_code == 422


@pytest.mark.parametrize("status", ["pending", "re_review", "rejected"])
def test_unverified_company_cannot_submit_or_reopen_but_can_edit_profile(journey, status):
    database, call, _, company, job, *_ = journey
    database.require("companies", id=company)["verification_status"] = status
    row = database.require("jobs", id=job)
    row["status"] = "draft"
    params = {"company_id": company}
    refused = call("POST", f"/recruiter/jobs/{job}/submit", params=params)
    assert refused.status_code == 403
    assert refused.json()["error"]["message"] == "Your company must be verified before you can submit a job for review."
    assert row["status"] == "draft"
    row["status"] = "closed"
    assert call("POST", f"/recruiter/jobs/{job}/reopen", params=params).status_code == 403
    assert row["status"] == "closed"
    assert not any(path.endswith(("/rpc/submit_company_job", "/rpc/manage_company_job")) for _, path, _ in database.calls)
    assert call("PUT", "/recruiter/company", params=params, json={"name": "Updated Company"}).status_code == 200


def test_verified_company_can_submit_and_reopen(journey):
    database, call, _, company, job, *_ = journey
    database.require("companies", id=company)["verification_status"] = "verified"
    row = database.require("jobs", id=job)
    row["status"] = "draft"
    params = {"company_id": company}
    submitted = call("POST", f"/recruiter/jobs/{job}/submit", params=params)
    assert submitted.status_code == 200
    assert submitted.json()["status"] == "pending_review"
    row["status"] = "closed"
    reopened = call("POST", f"/recruiter/jobs/{job}/reopen", params=params)
    assert reopened.status_code == 200
    assert reopened.json()["status"] == "pending_review"


def test_real_recruitment_loop_persists_restores_and_never_uses_local_files(journey, monkeypatch):
    database, call, _, c, _, a, _, _, _ = journey
    monkeypatch.setattr("app.agents.recruit_tools._skills", lambda: ["SQL"])
    replies = iter([
        ("check_evidence", {"skills": ["SQL"], "why": "Check the submitted skill."}),
        ("build_report", {"summary": "SQL is listed in the submitted resume.", "why": "Prepare the evidence report."}),
    ])
    def chat(*args, **kw):
        name, arguments = next(replies)
        return ToolReply("", [{"id": uid(), "name": name, "arguments": arguments}], {"role": "assistant", "content": ""}, 0.0)
    advance = orchestrator.advance
    monkeypatch.setattr(orchestrator, "advance", lambda *args, **kw: advance(*args, chat=chat, **kw))
    root = f"/recruiter/applications/{a}/report"
    response = call("POST", root, params={"company_id": c})
    assert response.status_code == 200, response.text
    assert response.json()["status"] == "done"
    assert response.json()["report"]["skills"][0]["evidence_level"] == "self_reported"
    assert response.json()["marker"] == "AI-assisted preparation"
    run_id = response.json()["id"]
    assert call("GET", root + f"/{run_id}", params={"company_id": c}).json() == response.json()
    assert call("POST", root, params={"company_id": c}).json() == response.json()
    assert len(database.tables["agent_runs"]) == 1
    assert call("GET", f"/recruiter/applications/{a}", params={"company_id": c}).json()["skills"][0]["evidence_level"] == "self_reported"
    assert call("POST", f"/recruiter/jobs/{database.tables['jobs'][0]['id']}/check", params={"company_id": c}).status_code == 200


def test_report_question_exact_approval_candidate_response_and_private_continuation(journey, monkeypatch):
    database, call, _, c, _, a, _, _, _ = journey
    monkeypatch.setattr("app.agents.recruit_tools._skills", lambda: ["SQL"])
    replies = iter([
        ("check_evidence", {"skills": ["SQL"], "why": "Check evidence."}),
        ("request_evidence", {"skill": "SQL", "question": "Please describe your SQL project.", "why": "Ask for evidence."}),
        ("build_report", {"summary": "The candidate shared evidence.", "why": "Prepare the report."}),
    ])
    def chat(*args, **kw):
        name, arguments = next(replies)
        return ToolReply("", [{"id": uid(), "name": name, "arguments": arguments}], {"role": "assistant", "content": ""}, 0.0)
    advance = orchestrator.advance
    monkeypatch.setattr(orchestrator, "advance", lambda *args, **kw: advance(*args, chat=chat, **kw))
    params = {"company_id": c}
    root = f"/recruiter/applications/{a}/report"
    report = call("POST", root, params=params).json()
    assert report["status"] == "paused_for_approval"
    root += "/" + report["id"]
    draft = call("POST", root + "/request", params=params, json={"expected_version": report["version"]})
    assert draft.status_code == 200, draft.text
    request = draft.json()
    assert call("POST", root + "/request", params=params, json={"expected_version": report["version"]}).status_code == 400
    request_root = f"/recruiter/applications/{a}/requests/{request['id']}"
    approval = call("POST", request_root + "/approve", params=params, json={"expected_version": 1, "exact_draft": request["draft"],
                    "expiry": (datetime.now(UTC) + timedelta(hours=1)).isoformat()}).json()
    database.contact_rule = False
    assert call("POST", request_root + "/share", params=params, json={"approval_id": approval["id"]}).status_code == 409
    assert database.require("request_approvals", id=approval["id"])["consumed_at"] is None
    database.contact_rule = True
    assert call("POST", request_root + "/share", params=params, json={"approval_id": approval["id"]}).status_code == 200
    assert call("POST", f"/seeker/applications/{a}/requests/{request['id']}/reply", "job_seeker", json={"response": "I built a SQL project."}).status_code == 200
    report = call("GET", root, params=params).json()
    body = {"request_id": request["id"], "expected_version": report["version"]}
    response = call("POST", root + "/continue", params=params, json=body)
    assert response.status_code == 200, response.text
    assert response.json()["status"] == "done"
    assert response.json()["report"]["skills"][0]["proof_source"] == "candidate_reply"
    assert call("POST", root + "/continue", params=params, json=body).status_code == 409
    assert call("GET", root, "job_seeker", params=params).status_code == 403


def test_foreign_resource_ids_fail_even_with_valid_membership(journey):
    database, call, _, c, _, _, _, _, _ = journey
    foreign_job = database.add("jobs", company_id=uid())
    foreign = database.add("applications", job_id=foreign_job["id"], seeker_id=uid(), resume_id=uid())
    for suffix in ("", "/resume", "/requests"):
        assert call("GET", f"/recruiter/applications/{foreign['id']}" + suffix, params={"company_id": c}).status_code == 404
    assert call("POST", f"/recruiter/applications/{foreign['id']}/report", params={"company_id": c}).status_code == 404
    assert call("GET", f"/recruiter/jobs/{foreign_job['id']}/applicants", params={"company_id": c}).status_code == 404
    assert not any("/storage/" in path or "/rpc/" in path for _, path, _ in database.calls)


def test_expired_approval_cannot_be_shared(journey):
    database, call, actors, c, _, a, r, _, _ = journey
    approval = database.add("request_approvals", request_id=r, recruiter_id=str(actors["recruiter"]), draft=database.tables["application_requests"][0]["draft"],
                            version=1, expires_at=(datetime.now(UTC) - timedelta(seconds=1)).isoformat(), consumed_at=None)
    assert call("POST", f"/recruiter/applications/{a}/requests/{r}/share", params={"company_id": c}, json={"approval_id": approval["id"]}).status_code == 400
    assert database.tables["application_requests"][0]["shared_at"] is None


def test_no_contact_draft_without_active_rule_notifies_admin(journey, monkeypatch):
    database, call, _, c, _, a, _, _, _ = journey
    database.contact_rule = False
    def chat(messages, schemas, **kw):
        assert "request_evidence" not in {s["function"]["name"] for s in schemas}
        return ToolReply("Please review the available evidence.", [], {"role": "assistant", "content": "Please review the available evidence."}, 0.0)
    advance = orchestrator.advance
    monkeypatch.setattr(orchestrator, "advance", lambda *args, **kw: advance(*args, chat=chat, **kw))
    response = call("POST", f"/recruiter/applications/{a}/report", params={"company_id": c})
    assert response.status_code == 200, response.text
    assert response.json()["draft"] is None
    assert database.rule_notifications == 1
    assert not database.tables["application_requests"][0]["shared_at"]


def test_completed_resume_without_analysis_has_honest_skill_evidence(journey):
    database, call, _, c, _, a, _, _, _ = journey
    database.tables["resume_analyses"].clear()
    response = call("GET", f"/recruiter/applications/{a}", params={"company_id": c})
    assert response.status_code == 200, response.text
    assert response.json()["skills"] == [{"skill": "SQL", "evidence_level": "missing", "proof": None, "source": None}]
    database.tables["resumes"][0]["parsed_markdown"] = "## Skills\nSQL"
    response = call("GET", f"/recruiter/applications/{a}", params={"company_id": c})
    assert response.json()["skills"][0]["evidence_level"] == "self_reported"


def test_recommendations_use_only_callers_profile_and_admin_missing_ids_are_hidden(journey):
    database, call, actors, _, _, _, _, _, _ = journey
    database.add("seeker_profiles", user_id=str(actors["other"]), skills=["Python"])
    assert call("GET", "/seeker/jobs/recommended", "job_seeker").json()[0]["coverage"] == 1
    assert call("GET", "/seeker/jobs/recommended", "other").json()[0]["coverage"] == 0
    assert call("POST", f"/admin/jobs/{uid()}/review", "admin", json={"decision": "published"}).status_code == 404
    assert call("POST", f"/admin/companies/{uid()}/review", "admin", json={"decision": "verified"}).status_code == 404


@pytest.mark.parametrize("failure", [LLMUnavailable, BudgetExceeded])
def test_unavailable_model_never_claims_assisted_preparation(journey, monkeypatch, failure):
    database, call, _, c, _, a, _, _, _ = journey
    def chat(*args, **kw):
        raise failure("unavailable")
    monkeypatch.setattr(orchestrator, "MODEL_RETRY_WAIT", 0)
    advance = orchestrator.advance
    monkeypatch.setattr(orchestrator, "advance", lambda *args, **kw: advance(*args, chat=chat, **kw))
    response = call("POST", f"/recruiter/applications/{a}/report", params={"company_id": c})
    assert response.status_code == 200, response.text
    result = response.json()
    assert result["status"] == "done"
    assert result["marker"] == "Prepared automatically"
    assert result["report"]["skills"][0]["evidence_level"] == "self_reported"
    # A skill that is only listed counts half, and keeps its resume section as source.
    assert result["report"]["match"] == 50
    assert result["report"]["skills"][0]["source"] == "Resume"
    run = database.require("agent_runs", id=result["id"])
    assert run["receipt"]["model_used"] is False
    assert run["reply"] == "The evidence report is ready for recruiter review."
    assert call("POST", f"/recruiter/applications/{a}/report", params={"company_id": c}).json() == result
    assert len(database.tables["agent_runs"]) == 1



def test_rules_report_failure_uses_recruiter_wording(journey, monkeypatch):
    database, call, _, c, job_id, a, _, _, _ = journey
    job = database.require("jobs", id=job_id)
    job.update(description="", required_skills=[])

    def chat(*args, **kw):
        raise BudgetExceeded("unavailable")

    advance = orchestrator.advance
    monkeypatch.setattr(orchestrator, "advance", lambda *args, **kw: advance(*args, chat=chat, **kw))
    response = call("POST", f"/recruiter/applications/{a}/report", params={"company_id": c})
    assert response.status_code == 200, response.text
    result = response.json()
    assert result["status"] == "failed" and result["report"] is None
    run = database.require("agent_runs", id=result["id"])
    assert run["reply"] == "The evidence report could not be prepared. Check the job requirements and try again."


def test_report_resumes_checkpoint_after_process_restart_without_duplicate_run(journey, monkeypatch):
    from app.db import recruiter_store

    database, call, _, c, _, a, _, _, _ = journey
    advance = orchestrator.advance
    monkeypatch.setattr(orchestrator, "advance", lambda run, *args, **kw: run)
    root = f"/recruiter/applications/{a}/report"
    first = call("POST", root, params={"company_id": c}).json()
    assert first["status"] == "running"
    assert call("POST", root, params={"company_id": c}).json() == first
    monkeypatch.setattr(recruiter_store, "EXECUTOR_ID", uid())
    def chat(*args, **kw):
        return ToolReply("Review the saved evidence.", [], {"role": "assistant", "content": "Review the saved evidence."}, 0.0)
    monkeypatch.setattr(orchestrator, "advance", lambda *args, **kw: advance(*args, chat=chat, **kw))
    response = call("POST", root, params={"company_id": c})
    assert response.status_code == 200, response.text
    assert response.json()["id"] == first["id"]
    assert response.json()["status"] == "paused_for_user"
    assert len(database.tables["agent_runs"]) == 1


def test_default_daily_limit_is_zero_without_changing_monthly_limit(monkeypatch):
    from app.core.config import Settings

    monkeypatch.delenv("LLM_DAILY_REQUESTS_PER_USER", raising=False)
    monkeypatch.delenv("LLM_MONTHLY_BUDGET_USD", raising=False)
    settings = Settings(_env_file=None)
    assert settings.llm_daily_requests_per_user == 0
    assert settings.llm_monthly_budget_usd == 0


def test_rejection_requires_fixed_reason_and_stays_with_owner(journey):
    from app.services.rejection import ADVICE

    database, call, _, c, _, a, _, _, _ = journey
    path = f"/recruiter/applications/{a}/status?company_id={c}"
    for body in ({"status": "rejected"}, {"status": "rejected", "rejection_reason": "unapproved words"},
                 {"status": "rejected", "rejection_reason": "skills", "note": "private recruiter text"},
                 {"status": "hired", "rejection_reason": "skills"}):
        assert call("PUT", path, json=body).status_code == 422
    body = {"status": "rejected", "rejection_reason": "skills"}
    assert call("PUT", path, "foreign", json=body).status_code == 404
    assert call("PUT", path, "job_seeker", json=body).status_code == 403
    assert call("PUT", path, json=body).status_code == 200
    response = call("GET", f"/seeker/applications/{a}", "job_seeker")
    assert response.json()["rejection_advice"] == ADVICE["skills"]
    assert response.json()["rejection_reason"] == "skills"
    listing = call("GET", "/seeker/applications", "job_seeker").json()
    assert [(row["rejection_reason"], row["rejection_advice"]) for row in listing] == [
        ("skills", ADVICE["skills"])]
    assert call("GET", f"/seeker/applications/{a}", "other").status_code == 404
    assert call("PUT", path, json=body).status_code == 400
    history = database.tables["application_status_history"]
    assert len(history) == 1 and history[0]["to_status"] == "rejected"


def test_trends_uses_admin_only_backend_function(journey, monkeypatch):
    database, call, actors, _, _, _, _, _, _ = journey
    original = database.rpc

    def rpc(name, args):
        if name == "rejection_trends":
            assert args == {"actor": str(actors["admin"])}
            return [{"month": "2026-11", "reason": "skills", "count": "Fewer than 5",
                     "name": "Synthetic Name", "id": "unused"}]
        return original(name, args)

    monkeypatch.setattr(database, "rpc", rpc)
    assert call("GET", "/admin/rejection-trends", "job_seeker").status_code == 403
    assert call("GET", "/admin/rejection-trends", "recruiter").status_code == 403
    response = call("GET", "/admin/rejection-trends", "admin")
    assert response.status_code == 200
    assert response.json() == [{"month": "2026-11", "reason": "skills", "count": "Fewer than 5"}]


def test_memberships_only_and_role_refusal(journey):
    database, call, actors, company, job, application, *_ = journey
    foreign = database.add("companies", name="Foreign Company", verification_status="verified")
    database.add("company_members", user_id=str(actors["foreign"]), company_id=foreign["id"])
    response = call("GET", "/recruiter/companies")
    assert response.status_code == 200
    assert response.json() == [{"id": company, "name": "Synthetic Company", "verification_status": "pending"}]
    assert call("GET", "/recruiter/companies", "job_seeker").status_code == 403
    assert call("GET", "/recruiter/company?company_id=" + foreign["id"]).status_code == 404
    database.tables["company_members"] = []
    assert call("GET", "/recruiter/companies").json() == []
    for row in (foreign, database.tables["companies"][0]):
        database.add("company_members", user_id=str(actors["recruiter"]), company_id=row["id"])
    assert [row["name"] for row in call("GET", "/recruiter/companies").json()] == ["Foreign Company", "Synthetic Company"]
    # Refused reads leave audit rows with ids and events only, never names.
    assert all(set(row) == {"id", "event"} and row["event"] == "request_refused" for row in database.audit)


def test_owned_application_names_preserve_missing_relations(journey):
    database, call, actors, company, job, application, *_ = journey
    for path in ("/seeker/applications", "/seeker/applications/" + application):
        response = call("GET", path, "job_seeker")
        assert response.status_code == 200
        row = response.json()[0] if isinstance(response.json(), list) else response.json()
        assert row["job_title"] == "Data analyst"
        assert row["company_name"] == "Synthetic Company"
    assert call("GET", "/seeker/applications/" + application, "other").status_code == 404
    assert call("GET", "/seeker/applications", "recruiter").status_code == 403
    database.tables["companies"] = []
    row = call("GET", "/seeker/applications/" + application, "job_seeker").json()
    assert row["company_name"] == "Company unavailable"
    assert row["job_title"] == "Data analyst"
    database.tables["jobs"] = []
    row = call("GET", "/seeker/applications", "job_seeker").json()[0]
    assert row["id"] == application
    assert row["job_title"] == "Job unavailable"
    assert row["company_name"] == "Company unavailable"
    # Refused reads leave audit rows with ids and events only, never names.
    assert all(set(row) == {"id", "event"} and row["event"] == "request_refused" for row in database.audit)


def test_two_owned_applications_keep_distinct_closed_job_labels(journey):
    database, call, actors, company, job, application, *_ = journey
    second_company = database.add("companies", name="Synthetic Cedar", verification_status="verified")
    second_job = database.add("jobs", title="Closed designer", company_id=second_company["id"], status="closed")
    second = database.add("applications", job_id=second_job["id"], seeker_id=str(actors["job_seeker"]),
                          status="applied", applied_at="2026-11-02T00:00:00Z")
    response = call("GET", "/seeker/applications", "job_seeker")
    assert response.status_code == 200
    labels = {row["id"]: (row["job_title"], row["company_name"]) for row in response.json()}
    assert labels[application] == ("Data analyst", "Synthetic Company")
    assert labels[second["id"]] == ("Closed designer", "Synthetic Cedar")
    assert call("GET", "/seeker/applications/" + second["id"], "other").status_code == 404
    # Refused reads leave audit rows with ids and events only, never names.
    assert all(set(row) == {"id", "event"} and row["event"] == "request_refused" for row in database.audit)


def test_read_projections_keep_rows_and_names_without_extra_queries(monkeypatch):
    from fastapi import HTTPException
    from app.core import scope
    from app.db import recruiter_store
    from app.schemas.jobs import Application, CompanyMembership
    from app.schemas.user import UserRole

    database = Database()
    monkeypatch.setattr(db, "_send", database.send)
    actor = uid()
    company = database.add("companies", name="Synthetic Birch", verification_status="pending")
    foreign = database.add("companies", name="Synthetic Foreign", verification_status="verified")
    database.add("company_members", user_id=actor, company_id=company["id"])
    database.add("company_members", user_id=uid(), company_id=foreign["id"])
    job = database.add("jobs", title="Closed role", company_id=company["id"], status="closed")
    application = database.add("applications", job_id=job["id"], seeker_id=actor, status="applied", applied_at="2026-11-12T00:00:00Z")
    with scope.use(scope.Scope(actor, UserRole.RECRUITER)):
        rows = recruiter_store.companies()
        assert [CompanyMembership.model_validate(row).name for row in rows] == ["Synthetic Birch"]
        assert len(database.calls) == 1
    database.calls.clear()
    with scope.use(scope.Scope(actor, UserRole.JOB_SEEKER)):
        row = recruiter_store.application(application["id"])
        result = Application.model_validate(row).model_dump()
        assert result["job_title"] == "Closed role"
        assert result["company_name"] == "Synthetic Birch"
        assert len(database.calls) == 1
        database.tables["jobs"] = []
        result = Application.model_validate(recruiter_store.application(application["id"])).model_dump()
        assert result["id"].hex == application["id"].replace("-", "")
        assert result["job_title"] == "Job unavailable"
    with scope.use(scope.Scope(uid(), UserRole.JOB_SEEKER)):
        with pytest.raises(HTTPException) as refused:
            recruiter_store.application(application["id"])
        assert refused.value.status_code == 404


def test_recruiter_names_are_scoped_and_missing_profile_keeps_application(journey):
    database, call, actors, c, job, application, request, run, profiles = journey
    database.require("profiles", id=str(actors["job_seeker"]))["full_name"] = "Synthetic Rowan"
    paths = (f"/recruiter/jobs/{job}/applicants", f"/recruiter/applications/{application}")
    for path in paths:
        response = call("GET", path, params={"company_id": c})
        assert response.status_code == 200
        payload = response.json()
        row = payload[0] if isinstance(payload, list) else payload["application"]
        assert row["applicant_name"] == "Synthetic Rowan"
        assert row["job_title"] == database.require("jobs", id=job)["title"]
        assert call("GET", path, "foreign", params={"company_id": c}).status_code == 404
        assert call("GET", path, "job_seeker", params={"company_id": c}).status_code == 403
    foreign_company = database.add("companies", name="Foreign company")
    database.add("company_members", company_id=foreign_company["id"], user_id=str(actors["recruiter"]))
    for path in paths:
        assert call("GET", path, params={"company_id": foreign_company["id"]}).status_code == 404
    database.tables["profiles"].clear()
    payload = call("GET", paths[0], params={"company_id": c}).json()
    assert payload[0]["id"] == application
    assert payload[0]["applicant_name"] == "Applicant unavailable"


def test_admin_job_review_has_company_name_and_role_guard(journey):
    database, call, actors, c, job, application, request, run, profiles = journey
    database.require("jobs", id=job)["status"] = "pending_review"
    response = call("GET", "/admin/jobs", "admin")
    assert response.status_code == 200
    assert response.json()[0]["company_name"] == database.require("companies", id=c)["name"]
    for role in ("recruiter", "job_seeker", "other"):
        assert call("GET", "/admin/jobs", role).status_code == 403
    database.tables["companies"].clear()
    assert call("GET", "/admin/jobs", "admin").json()[0]["company_name"] == "Company unavailable"


def test_admin_queues_all_statuses_dates_findings_and_role_counterexamples(journey):
    database, call, actors, company, job, *_ = journey
    row = database.require("jobs", id=job)
    row["created_at"] = "2026-11-01T00:00:00Z"
    row["published_at"] = "2026-11-02T00:00:00Z"
    company_row = database.require("companies", id=company)
    company_row.update(verification_status="rejected", rejection_reason="Incomplete proof: Add the missing page.",
                       created_at="2026-10-01T00:00:00Z")
    assert call("GET", "/admin/jobs", "admin").json() == []
    response = call("GET", "/admin/jobs?status=all", "admin")
    assert response.status_code == 200
    result = response.json()[0]
    assert result["created_at"].startswith("2026-11-01")
    assert result["published_at"].startswith("2026-11-02")
    assert any(f["field"] == "description" for f in result["check_findings"])
    params = next(q["params"] for m, path, q in reversed(database.calls) if path == "/rest/v1/jobs")
    assert params["order"] == "created_at.asc,id.asc"
    assert "status" not in params
    assert call("GET", "/admin/companies", "admin").json() == []
    result = call("GET", "/admin/companies?status=all", "admin").json()[0]
    assert result["rejection_reason"] == company_row["rejection_reason"]
    assert result["created_at"].startswith("2026-10-01")
    for role in ("recruiter", "job_seeker", "foreign", "other"):
        for path in ("/admin/jobs?status=all", "/admin/companies?status=all"):
            assert call("GET", path, role).status_code == 403
    for path in (f"/admin/jobs/{job}/review", f"/admin/companies/{company}/review"):
        assert call("POST", path, "admin", json={"decision": "rejected"}).status_code == 422


def test_admin_job_check_returns_zero_without_an_assurance_label(journey):
    database, call, _, _, job, *_ = journey
    row = database.require("jobs", id=job)
    row.update(description=" ".join(["Review records and prepare reports for the team."] * 5),
               application_deadline="2099-12-31")
    response = call("GET", "/admin/jobs?status=all", "admin")
    assert response.status_code == 200
    assert response.json()[0]["check_findings"] == []
    assert "safe" not in response.json()[0]
    assert "risk" not in response.json()[0]
    for path, field in ((f"/admin/jobs/{job}/review", "note"),
                        (f"/admin/companies/{row['company_id']}/review", "reason")):
        assert call("POST", path, "admin", json={"decision": "rejected", field: "   "}).status_code == 422


def test_recruiter_history_requires_membership_and_the_selected_company(journey):
    database, call, actors, company, job, application, *_ = journey
    database.add("application_status_history", id=1, application_id=application, from_status=None,
                 to_status="applied", changed_at="2026-11-01T00:00:00Z")
    path = f"/recruiter/applications/{application}/history"
    params = {"company_id": company}
    assert call("GET", path, params=params).json()[0]["to_status"] == "applied"
    assert call("GET", path, "foreign", params=params).status_code == 404
    assert call("GET", path, "job_seeker", params=params).status_code == 403
    foreign_company = database.add("companies", name="Other company", verification_status="verified")
    database.add("company_members", user_id=str(actors["recruiter"]), company_id=foreign_company["id"])
    assert call("GET", path, params={"company_id": foreign_company["id"]}).status_code == 404
    assert call("GET", f"/recruiter/applications/{uid()}/history", params=params).status_code == 404


@pytest.mark.parametrize("verified,has_findings", [(False, False), (True, True), (True, False)])
def test_approval_note_depends_on_company_and_findings(journey, verified, has_findings):
    database, call, _, company, job, *_ = journey
    company_row = database.require("companies", id=company)
    company_row["verification_status"] = "verified" if verified else "pending"
    row = database.require("jobs", id=job)
    row.update(status="pending_review", application_deadline="2099-12-31",
               description="Short" if has_findings else "Review records and prepare reports for the team. " * 5)
    listed = call("GET", "/admin/jobs", "admin").json()[0]
    assert listed["company_verified"] is verified
    assert bool(listed["check_findings"]) is has_findings
    path = f"/admin/jobs/{job}/review"
    for role in ("recruiter", "job_seeker"):
        assert call("POST", path, role, json={"decision": "published", "note": "Checked the job duties."}).status_code == 403
    assert call("POST", path, "admin", json={"decision": "rejected", "note": "Add details"}).status_code == 422
    if not verified or has_findings:
        for note in (None, "  short  "):
            assert call("POST", path, "admin", json={"decision": "published", "note": note}).status_code == 422
            assert row["status"] == "pending_review"
    note = "Checked the job duties." if not verified or has_findings else None
    approval = {"decision": "published", "note": note, "expected_version": listed["draft_version"]}
    row["draft_version"] += 1
    assert call("POST", path, "admin", json=approval).status_code == 409
    assert row["status"] == "pending_review"
    approval["expected_version"] = row["draft_version"]
    assert call("POST", path, "admin", json=approval).status_code == 200
    assert row["review_note"] == note


def test_public_and_seeker_job_filters_use_salary_max_then_min(journey):
    database, call, actors, company, job, _, _, _, _ = journey
    row = database.require("jobs", id=job)
    row.update(location="Kuala Lumpur", industry="Software", salary_min=2800, salary_max=3800)
    alternatives = [
        ("minimum", {"salary_min": 3500, "salary_max": None}),
        ("under", {"salary_min": 2800, "salary_max": 3400}),
        ("unknown", {"salary_min": None, "salary_max": None}),
        ("industry", {"industry": "Design"}),
        ("location", {"location": "Penang"}),
        ("experience", {"experience_level": "junior"}),
        ("type", {"work_type": "contract"}),
        ("draft", {"status": "draft"}),
    ]
    ids = {}
    for key, fields in alternatives:
        ids[key] = database.add("jobs", **{**row, "id": uid(), **fields})["id"]
    params = {"location": "Kuala Lumpur", "industry": "Software", "work_type": "full_time",
              "experience_level": "entry", "min_salary": "3500.00"}
    for path in ("/jobs", "/seeker/jobs/recommended"):
        response = call("GET", path, "job_seeker", params=params)
        assert response.status_code == 200, response.text
        assert {item["id"] for item in response.json()} == {job, ids["minimum"]}
        response = call("GET", path, "job_seeker", params={k: v for k, v in params.items() if k != "min_salary"})
        assert {item["id"] for item in response.json()} == {job, ids["minimum"], ids["under"], ids["unknown"]}
        for value in ("-1", "Infinity", "123.456"):
            assert call("GET", path, "job_seeker", params={"min_salary": value}).status_code == 422
    assert call("GET", f"/jobs/{job}", "job_seeker").json()["company_name"] == "Synthetic Company"


def test_seeker_detail_uses_owned_skills_and_application(journey):
    database, call, actors, _, job, _, _, _, _ = journey
    row = database.require("jobs", id=job)
    row["required_skills"] = ["sql", "Dart"]
    path = f"/seeker/jobs/{job}"
    mine = call("GET", path, "job_seeker").json()
    other = call("GET", path, "other").json()
    assert (mine["matched_skills"], mine["missing_skills"], mine["coverage"], mine["applied"]) == (
        ["sql"], ["Dart"], 0.5, True)
    assert (other["matched_skills"], other["missing_skills"], other["coverage"], other["applied"]) == (
        [], ["sql", "Dart"], 0, False)
    assert call("GET", path, "recruiter").status_code == 403
    row["status"] = "draft"
    assert call("GET", path, "job_seeker").status_code == 404


def test_salary_order_validates_before_saving(journey):
    database, call, _, company, _, _, _, _, _ = journey
    params = {"company_id": company}
    refused = call("POST", "/recruiter/jobs", params=params, json={**JOB, "salary_min": 5000, "salary_max": 4000})
    assert refused.status_code == 422
    assert not any(path.endswith("/save_company_job") for _, path, _ in database.calls)
    valid = call("POST", "/recruiter/jobs", params=params, json={**JOB, "salary_min": "3500.50", "salary_max": 4000})
    assert valid.status_code == 200
    assert valid.json()["salary_min"] == "3500.50"
    assert valid.json()["currency"] == "MYR"
    job_path = "/recruiter/jobs/" + valid.json()["id"]
    edit = call("PUT", job_path, params=params, json={**JOB, "title": "Edited draft"})
    assert edit.status_code == 200
    assert edit.json()["salary_min"] == "3500.50"
    cleared = call("PUT", job_path, params=params, json={**JOB, "salary_min": None})
    assert cleared.status_code == 200
    assert cleared.json()["salary_min"] is None


def test_extract_skills_returns_required_and_nice_to_have(journey):
    _, call, _, company, _, _, _, _, _ = journey
    path = "/recruiter/jobs/extract-skills"
    params = {"company_id": company}
    body = {"text": "We use SQL and Excel. Python is a plus."}
    ok = call("POST", path, params=params, json=body)
    assert ok.status_code == 200
    assert ok.json() == {"required": ["Excel", "SQL"], "nice_to_have": ["Python"]}
    assert call("POST", path, "job_seeker", params=params, json=body).status_code == 403
    assert call("POST", path, "foreign", params=params, json=body).status_code == 404
    assert call("POST", path, params=params, json={"text": "x" * 20_000}).status_code == 200
    assert call("POST", path, params=params, json={"text": "x" * 20_001}).status_code == 422
    assert call("POST", path, params=params, json={"text": "  "}).status_code == 422


def test_talent_pool_rpc_is_company_scoped_and_returns_only_aggregates(journey, monkeypatch):
    database, call, actors, company, _, _, _, _, _ = journey
    real_rpc = database.rpc
    result = {"pool": {"count": 8, "hidden": False}, "matching": {"count": None, "hidden": True},
              "per_requirement": [{"kind": "skill", "value": "SQL", "count": 5, "hidden": False}],
              "breakdown": [{"kind": "skill", "value": "SQL", "shut_out_alone": {"count": 5, "hidden": False},
                             "fit_without": {"count": None, "hidden": True},
                             "unlocked": {"count": None, "hidden": True}}]}

    def rpc(name, args):
        assert name == "talent_pool"
        assert args == {"actor": str(actors["recruiter"]), "company": company, "skills": ["SQL"],
                        "experience_level": "mid", "location": "Kuala Lumpur"}
        return {**result, "internal_id": uid()}

    monkeypatch.setattr(database, "rpc", rpc)
    params = {"company_id": company}
    body = {"skills": ["SQL"], "experience_level": "mid", "location": "Kuala Lumpur"}
    path = "/recruiter/talent-pool"
    response = call("POST", path, params=params, json=body)
    assert response.status_code == 200
    assert response.json() == result
    monkeypatch.setattr(database, "rpc", real_rpc)
    assert call("POST", path, "foreign", params=params, json=body).status_code == 404
    assert call("POST", path, "job_seeker", params=params, json=body).status_code == 403
    assert call("POST", path, params=params, json={"skills": ["SQL"] * 31}).status_code == 422
    assert sum(path.endswith("/rpc/talent_pool") for _, path, _ in database.calls) == 1


def test_talent_pool_matches_skill_spellings_and_keeps_requested_names(journey, monkeypatch):
    database, call, _, company, _, _, _, _, _ = journey
    sent = []

    def rpc(name, args):
        sent.append(args["skills"])
        row = {"shut_out_alone": {"count": 5, "hidden": False}, "fit_without": {"count": 9, "hidden": False},
               "unlocked": {"count": 6, "hidden": False}}
        return {"pool": {"count": 20, "hidden": False}, "matching": {"count": 3, "hidden": True},
                "per_requirement": [{"kind": "skill", "value": item, "count": 5, "hidden": False}
                                    for item in args["skills"]],
                "breakdown": [{"kind": "skill", "value": item, **row} for item in args["skills"]]}

    monkeypatch.setattr(database, "rpc", rpc)
    response = call("POST", "/recruiter/talent-pool", params={"company_id": company},
                    json={"skills": ["PowerBI", "Power BI", "sql"]})
    assert response.status_code == 200
    assert sent == [["Power BI", "Power BI", "SQL"]]
    data = response.json()
    assert [row["value"] for row in data["per_requirement"]] == ["PowerBI", "Power BI", "sql"]
    assert [row["value"] for row in data["breakdown"]] == ["PowerBI", "Power BI", "sql"]


def test_applicant_match_scores_without_touching_arrival_order(journey):
    database, call, actors, c, job, a, _, _, _ = journey
    path = f"/recruiter/jobs/{job}/applicant-match"
    second = database.add("applications", job_id=job, seeker_id=str(actors["other"]), resume_id=None, status="shortlisted",
                          applied_at="2026-11-02T00:00:00Z")
    rows = call("GET", path, params={"company_id": c}).json()
    assert [r["id"] for r in rows] == [a, second["id"]]
    assert (rows[0]["match"], rows[0]["education"], rows[0]["years_experience"]) == (50, None, None)
    assert rows[0]["profile_skills"] == ["SQL"] and rows[0]["skills"][0]["evidence_level"] == "self_reported"
    assert rows[1]["match"] is None and rows[1]["skills"] == []
    profile = {"skills": ["SQL"], "education": [{"level": "Bachelor", "field": "Statistics"}],
               "experience": [{"title": "Analyst", "organisation": "Synthetic Co", "start": "2022-01", "end": "2023-12",
                               "type": "full_time", "highlights": ["Wrote SQL reports"]}]}
    database.tables["resume_analyses"][0]["result"]["profile"] = profile
    first = call("GET", path, params={"company_id": c}).json()[0]
    assert (first["match"], first["education"], first["years_experience"]) == (100, "bachelor", 2.0)
    assert first["skills"][0]["source"] == "Synthetic Co"
    only = call("GET", path, params={"company_id": c, "status": "shortlisted"}).json()
    assert [r["id"] for r in only] == [second["id"]]
    assert call("GET", path, params={"company_id": c, "limit": 101}).status_code == 422


def test_applicant_match_is_scoped_to_the_recruiters_company(journey):
    database, call, _, c, job, _, _, _, _ = journey
    path = f"/recruiter/jobs/{job}/applicant-match"
    assert call("GET", path, "foreign", params={"company_id": c}).status_code == 404
    assert call("GET", path, "job_seeker", params={"company_id": c}).status_code == 403
    foreign_job = database.add("jobs", company_id=uid())
    assert call("GET", f"/recruiter/jobs/{foreign_job['id']}/applicant-match", params={"company_id": c}).status_code == 404


def test_resume_text_serves_extracted_text_for_every_file_type(journey):
    database, call, _, c, _, a, _, _, _ = journey
    path = f"/recruiter/applications/{a}/resume/text"
    resume = database.tables["resumes"][0]
    resume.update(parsed_markdown="## Skills\nSQL", mime_type="application/vnd.openxmlformats-officedocument.wordprocessingml.document")
    body = call("GET", path, params={"company_id": c}).json()
    assert body == {"text": "## Skills\nSQL", "mime_type": resume["mime_type"], "file_removed": False}
    resume["parsed_data"] = {"file_removed": True}
    again = call("GET", path, params={"company_id": c}).json()
    assert again["file_removed"] is True and again["text"] == "## Skills\nSQL"
    assert not any("/storage/" in p for _, p, _ in database.calls)


def test_resume_text_after_the_resume_was_deleted_and_for_other_companies(journey):
    database, call, _, c, _, a, _, _, _ = journey
    path = f"/recruiter/applications/{a}/resume/text"
    assert call("GET", path, "foreign", params={"company_id": c}).status_code == 404
    assert call("GET", path, "job_seeker", params={"company_id": c}).status_code == 403
    database.tables["applications"][0]["resume_id"] = None
    assert call("GET", path, params={"company_id": c}).json() == {"text": "", "mime_type": None, "file_removed": True}


def test_missing_certificate_is_a_fixed_rejection_reason(journey):
    from app.services.rejection import ADVICE, RejectionReason

    _, call, _, c, _, a, _, _, _ = journey
    assert set(ADVICE) == {reason.value for reason in RejectionReason}
    body = {"status": "rejected", "rejection_reason": "missing_certificate"}
    assert call("PUT", f"/recruiter/applications/{a}/status", params={"company_id": c}, json=body).status_code == 200
    seen = call("GET", f"/seeker/applications/{a}", "job_seeker").json()
    assert seen["rejection_reason"] == "missing_certificate"
    assert seen["rejection_advice"] == ADVICE["missing_certificate"]
