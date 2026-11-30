from datetime import UTC, datetime
from threading import Lock
from typing import Annotated, Literal
from uuid import UUID

from fastapi import APIRouter, Depends, HTTPException, Path, Query
from pydantic import AwareDatetime, BaseModel, ConfigDict, Field, StrictBool

from app.agents import admin_patrol, recruit_tools
from app.api.seeker import signed_in_admin, signed_in_seeker
from app.core.security import get_current_user, require_role
from app.db import admin_alerts, admin_store
from app.db import supabase as db
from app.ml import registry
from app.services.rejection import ADVICE
from app.schemas.jobs import ReviewList
from app.schemas.user import CurrentUser, UserRole

Admin = Annotated[CurrentUser, Depends(require_role(UserRole.ADMIN))]
User = Annotated[CurrentUser, Depends(get_current_user)]
Seeker = Annotated[CurrentUser, Depends(require_role(UserRole.JOB_SEEKER))]
Recruiter = Annotated[CurrentUser, Depends(require_role(UserRole.RECRUITER))]
router = APIRouter(tags=["account controls"])


class Input(BaseModel):
    model_config = ConfigDict(extra="forbid")


class UserChange(Input):
    action: Literal["disable", "enable", "role"]
    role: UserRole | None = None


class BugReport(Input):
    severity: Literal["low", "medium", "high", "critical"]
    description: str = Field(min_length=1, max_length=4000)
    subject: str | None = Field(default=None, min_length=1, max_length=160)


class Triage(Input):
    status: Literal["open", "investigating", "resolved", "closed"]
    category: Literal["frontend", "backend", "preparation", "duplicate", "cannot_reproduce"] | None = None
    note: str = Field(default="", max_length=2000)
    confirmed: StrictBool = False


class AlertChange(Input):
    status: Literal["investigating", "resolved"]
    expected: Literal["open", "investigating"]
    category: Literal["fixed", "mitigated", "rolled_back", "transient"] | None = None
    note: str = Field(default="", max_length=2000)
    confirmed: StrictBool = False


class RuleEdit(Input):
    expected_version: int = Field(ge=0)
    duty: Literal["stuck", "failed", "approval", "candidate", "role_guard", "request_errors", "data_size", "prep_late"]
    enabled: bool
    actions: list[Literal["create_incident", "prepare_evidence_request"]] = Field(default_factory=list, max_length=2)
    expires_at: AwareDatetime | None = None


class ReminderSettings(Input):
    enabled: bool
    daily_cap: int = Field(ge=0, le=20)


class EmailSettings(Input):
    enabled: bool


class ModelChange(Input):
    current_version: str | None = Field(max_length=40)
    target_version: str = Field(max_length=40)
    reason: str = Field(default="", max_length=3000)


_model_change_lock = Lock()
Version = Annotated[str, Path(pattern=r"^[A-Za-z0-9._-]{1,40}$")]


class AdminUser(BaseModel):
    id: UUID
    full_name: str | None = None
    role: UserRole
    account_status: str
    deletion_requested_at: datetime | None = None
    created_at: datetime | None = None


class DeletionRequest(BaseModel):
    id: UUID
    full_name: str | None = None
    account_status: str
    deletion_requested_at: datetime
    disable_after: datetime


@router.get("/admin/dashboard")
def dashboard(user: Admin):
    result = admin_store.read(user.id, "stats")
    return {**result, "ai_usage": admin_store.usage_this_month()}


@router.get("/admin/alerts")
def alerts(user: Admin):
    return admin_alerts.list_alerts()


@router.post("/admin/alerts/{alert}")
def change_alert(alert: UUID, body: AlertChange, user: Admin):
    if body.status == "resolved" and (body.category is None or len(body.note.strip()) < 10 or not body.confirmed):
        raise HTTPException(422, "Choose a resolution category, enter at least 10 characters and confirm.")
    row = next((row for row in admin_alerts.list_alerts() if row["id"] == str(alert)), None)
    if row is None:
        raise HTTPException(404, "Alert not found.")
    if row["status"] != body.expected:
        raise HTTPException(409, "This alert changed. Refresh and check its status.")
    try:
        return db.rpc("change_admin_alert", actor=str(user.id), alert=str(alert), alert_kind=row["kind"],
                      observed=row["observed_at"], expected=body.expected,
                      next_status=body.status, category=body.category)
    except db.Refused as exc:
        if exc.code == "stale_alert":
            raise HTTPException(409, "This alert changed. Refresh and check its status.") from None
        raise


@router.get("/admin/users", response_model=list[AdminUser])
def users(
    user: Admin,
    limit: int = Query(50, ge=1, le=100),
    offset: int = Query(0, ge=0, le=2147483647),
    q: str | None = Query(None, max_length=160),
    role: UserRole | None = None,
):
    return db.rpc("search_admin_users", actor=str(user.id), page_size=limit, page_offset=offset,
                  query=q, selected_role=role)


@router.post("/admin/users/{target}/change")
def change_user(target: UUID, body: UserChange, user: Admin):
    return db.rpc("admin_change_user", actor=str(user.id), target=str(target), action=body.action, new_role=body.role)


@router.post("/bug-reports")
def report_bug(body: BugReport, user: User):
    fields = {"actor": str(user.id), "severity": body.severity, "description": body.description}
    if body.subject is not None:
        if not body.subject.strip() or not body.description.strip():
            raise HTTPException(422, "Enter a subject and message.")
        return db.rpc("file_bug_report_with_subject", **fields, subject=body.subject.strip())
    return db.rpc("file_bug_report", **fields)


@router.get("/bug-reports")
def my_bugs(user: User):
    return db.select("bug_reports", owner_id=db.eq(user.id), select="id,severity,subject,description,status,created_at",
                     order="created_at.desc,id", limit="100")


@router.get("/admin/bug-reports")
def bug_reports(user: Admin, limit: int = Query(50, ge=1, le=100), offset: int = Query(0, ge=0, le=10000)):
    return admin_store.read(user.id, "bugs", limit, offset)


@router.post("/admin/bug-reports/{report}/triage")
def triage(report: UUID, body: Triage, user: Admin):
    if body.status == "resolved" and (body.category is None or len(body.note.strip()) < 10 or not body.confirmed):
        raise HTTPException(422, "Choose a resolution category, enter at least 10 characters and confirm.")
    return db.rpc("triage_bug_report", actor=str(user.id), report=str(report), new_status=body.status)


@router.get("/admin/standing-rules")
def rules(user: Admin, limit: int = Query(50, ge=1, le=100), offset: int = Query(0, ge=0, le=10000)):
    return admin_store.read(user.id, "rules", limit, offset)


@router.put("/admin/standing-rules/{rule}")
def edit_rule(rule: UUID, body: RuleEdit, user: Admin):
    return db.rpc("edit_admin_rule", actor=str(user.id), rule=str(rule), expected_version=body.expected_version,
                  duty=body.duty, enabled=body.enabled, actions=body.actions,
                  expiry=body.expires_at.isoformat() if body.expires_at else None)


@router.get("/admin/reviews", response_model=ReviewList)
def reviews(user: Admin, limit: int = Query(50, ge=1, le=100), offset: int = Query(0, ge=0, le=10000)):
    return admin_store.read(user.id, "reviews", limit, offset)


@router.get("/admin/audit")
def audit(user: Admin, limit: int = Query(50, ge=1, le=100), offset: int = Query(0, ge=0, le=10000)):
    return admin_store.read(user.id, "audit", limit, offset)


@router.get("/admin/deletion-requests", response_model=list[DeletionRequest])
def deletions(user: Admin, limit: int = Query(50, ge=1, le=100), offset: int = Query(0, ge=0, le=10000)):
    return admin_store.read(user.id, "deletions", limit, offset)


@router.get("/account/deletion-request")
def deletion_status(user: User):
    row = db.one("profiles", id=db.eq(str(user.id)), select="deletion_requested_at")
    if row is None:
        raise HTTPException(404, "Account not found.")
    return {"requested": row.get("deletion_requested_at") is not None}


@router.post("/account/deletion-request")
def request_deletion(user: User):
    return db.rpc("request_account_deletion", actor=str(user.id), cancel=False)


@router.delete("/account/deletion-request")
def cancel_deletion(user: User):
    return db.rpc("request_account_deletion", actor=str(user.id), cancel=True)


@router.get("/admin/notifications", dependencies=[Depends(signed_in_admin)])
def admin_notifications(user: Admin):
    return db.select("notifications", user_id=db.eq(user.id),
                     select="id,kind,title,body,link,read_at,created_at", order="created_at.desc,id.asc", limit="100")


@router.post("/admin/notifications/{notification}/read", dependencies=[Depends(signed_in_admin)])
def admin_mark_read(notification: UUID, user: Admin):
    row = db.one("notifications", id=db.eq(notification), user_id=db.eq(user.id), select="id,read_at")
    if row is None:
        raise HTTPException(404, "Notification not found.")
    if row["read_at"] is None:
        db.update("notifications", {"read_at": datetime.now(UTC).isoformat()}, id=db.eq(notification), user_id=db.eq(user.id), read_at="is.null")
    return {"read": True}


@router.get("/seeker/notifications")
def notifications(user: Seeker):
    return db.rpc("read_seeker_notifications", actor=str(user.id), notification=None)


@router.post("/seeker/notifications/{notification}/read")
def mark_read(notification: UUID, user: Seeker):
    return db.rpc("read_seeker_notifications", actor=str(user.id), notification=str(notification))


@router.put("/seeker/reminders")
def reminders(body: ReminderSettings, user: Seeker):
    return db.rpc("seeker_reminder_settings", actor=str(user.id), enabled=body.enabled, daily_cap=body.daily_cap)


@router.get("/seeker/reminders")
def reminder_settings(user: Seeker):
    return db.one("user_agent_settings", user_id=db.eq(user.id), select="reminders_on,daily_alert_limit") or {
        "reminders_on": False, "daily_alert_limit": 3}


@router.get("/seeker/emails")
def email_settings(user: Seeker):
    row = db.one("user_agent_settings", user_id=db.eq(user.id), select="application_emails")
    return {"application_emails": True if row is None else row["application_emails"]}


@router.put("/seeker/emails")
def set_emails(body: EmailSettings, user: Seeker):
    return db.rpc("seeker_email_settings", actor=str(user.id), enabled=body.enabled)


@router.get("/admin/models")
def models(user: Admin):
    admin_store.read(user.id, "rules", 1)
    return registry.summary()


@router.post("/admin/models/{version}/deploy")
def deploy_model(version: Version, user: Admin, body: ModelChange | None = None):
    return _change_model("deploy", version, user, body)


@router.post("/admin/models/rollback")
def rollback_model(user: Admin, body: ModelChange | None = None):
    return _change_model("rollback", None, user, body)


def _change_model(action, version, user, body):
    with _model_change_lock:
        return _apply_model_change(action, version, user, body)


def _apply_model_change(action, version, user, body):
    reg = registry.load()
    target = version if action == "deploy" else registry.rollback_target(reg)
    if target is None or not registry.has(reg, target):
        raise HTTPException(404, "Model version not found.")
    if target == reg["deployed"]:
        raise HTTPException(409, "This version is already live.")
    if body is None:
        raise HTTPException(422, "Compare the current and target versions before confirming.")
    if body.current_version != reg["deployed"] or body.target_version != target:
        raise HTTPException(409, "The live or target version changed. Refresh and compare again.")
    entry = next(row for row in reg["versions"] if row["version"] == target)
    if registry.needs_reason(registry.deployed_entry(reg), entry) and len(body.reason.strip()) < 10:
        raise HTTPException(422, "Enter a reason of at least 10 characters.")
    # the audit row is written before the live model changes
    db.rpc("record_model_change", actor=str(user.id), action=action, version=target, previous=reg["deployed"])
    registry.change(reg, action, target)
    return registry.summary(reg)


@router.get("/admin/patrol")
def patrol_status(user: Admin):
    admin_store.read(user.id, "rules", 1)
    return admin_patrol.status()


@router.post("/admin/patrol/run")
def patrol_run(user: Admin):
    admin_store.read(user.id, "rules", 1)
    return admin_patrol.run()


@router.get("/recruiter/notifications")
def recruiter_notifications(user: Recruiter):
    return db.rpc("read_recruiter_notifications", actor=str(user.id), notification=None)


@router.post("/recruiter/notifications/{notification}/read")
def recruiter_mark_read(notification: UUID, user: Recruiter):
    try:
        return db.rpc("read_recruiter_notifications", actor=str(user.id), notification=str(notification))
    except db.Refused as exc:
        if exc.code == "notification_missing":
            raise HTTPException(404, "Notification not found.") from None
        raise


@router.get("/admin/agent-traces")
def agent_traces(user: Admin, limit: int = Query(50, ge=1, le=100), offset: int = Query(0, ge=0, le=10000)):
    return db.rpc("read_admin_agent_traces", actor=str(user.id), selected=None, page_size=limit, page_offset=offset)


@router.get("/admin/agent-traces/{run}")
def agent_trace(run: UUID, user: Admin):
    return db.rpc("read_admin_agent_traces", actor=str(user.id), selected=str(run), page_size=50, page_offset=0)


class JobHelperSettings(Input):
    job_helper: StrictBool
    helper_drafts: StrictBool
    digest_email: StrictBool


@router.get("/seeker/job-helper", dependencies=[Depends(signed_in_seeker)])
def job_helper_settings(user: Seeker):
    return db.one("user_agent_settings", user_id=db.eq(user.id),
                  select="job_helper,helper_drafts,digest_email") or {
                      "job_helper": False, "helper_drafts": False, "digest_email": False}


@router.put("/seeker/job-helper", dependencies=[Depends(signed_in_seeker)])
def set_job_helper(body: JobHelperSettings, user: Seeker):
    result = db.rpc("set_job_helper_settings", actor=str(user.id), helper=body.job_helper,
                    drafts=body.helper_drafts, digest_email=body.digest_email)
    return {key: result[key] for key in ("job_helper", "helper_drafts", "digest_email")}


@router.get("/seeker/drafts")
def helper_drafts(user: Seeker):
    return db.rpc("read_helper_drafts", actor=str(user.id), dismiss=None)


@router.post("/seeker/drafts/{draft}/dismiss")
def dismiss_draft(draft: UUID, user: Seeker):
    try:
        return db.rpc("read_helper_drafts", actor=str(user.id), dismiss=str(draft))
    except db.Refused as exc:
        if exc.code == "draft_missing":
            raise HTTPException(404, "Draft not found.") from None
        raise


class HelperPreference(Input):
    skill: str = Field(min_length=1, max_length=100)
    expected_version: int = Field(ge=1)
    confirmed: StrictBool


@router.get("/seeker/today", dependencies=[Depends(signed_in_seeker)])
def helper_today(user: Seeker):
    result = db.rpc("read_helper_today", actor=str(user.id))
    latest = db.one(
        "resume_analyses", owner_id=db.eq(str(user.id)), state="eq.completed",
        order="created_at.desc,id.desc", select="id,result",
    )
    result["latest_analysis"] = None
    if latest is not None:
        entry = latest["result"]
        skills = entry.get("assessment", {}).get("skills_detail")
        result["latest_analysis"] = {
            "id": latest["id"],
            "role": entry["role"]["title"],
            "skills": None if skills is None else [
                {key: skill[key] for key in ("name", "core", "found", "gain") if key in skill}
                for skill in skills
            ],
        }
    suggestions = result["suggestions"]
    if suggestions:
        job_ids = ",".join(row["job_id"] for row in suggestions)
        jobs = db.select("jobs", id=f"in.({job_ids})", status="eq.published", select="id,companies(name)")
        companies = {job["id"]: (job["companies"] or {}).get("name") for job in jobs}
        for row in suggestions:
            row["company"] = companies.get(row["job_id"])
    skills = {
        skill for row in result["suggestions"]
        for key in ("shared_skills", "missing_skills") for skill in row["reason"][key]
    }
    if skills:
        try:
            names = recruit_tools._skills()
        except FileNotFoundError:
            names = ()
        result["skill_labels"] = {name.lower(): name for name in sorted(names) if name.lower() in skills}
    result["advice"] = [{"id": row["id"], "rejection_advice": ADVICE.get(row["reason"])}
                        for row in result["advice"]]
    return result


@router.post("/seeker/helper-preferences", dependencies=[Depends(signed_in_seeker)])
def helper_preference(body: HelperPreference, user: Seeker):
    if not body.confirmed:
        raise HTTPException(400, "Confirm the preference change before saving it.")
    try:
        return db.rpc("edit_helper_preference", actor=str(user.id), skill=body.skill,
                      expected_version=body.expected_version, confirmed=body.confirmed)
    except db.Refused as exc:
        if exc.code == "stale_profile":
            raise HTTPException(409, "Your preferences changed. Review them before trying again.") from exc
        raise


@router.post("/seeker/helper-preferences/{edit}/undo", dependencies=[Depends(signed_in_seeker)])
def undo_helper_preference(edit: UUID, user: Seeker):
    try:
        return db.rpc("undo_helper_preference", actor=str(user.id), edit=str(edit))
    except db.Refused as exc:
        if exc.code == "edit_missing":
            raise HTTPException(404, "This preference change is unavailable.") from exc
        if exc.code == "stale_profile":
            raise HTTPException(409, "Your preferences changed. Review them before trying again.") from exc
        raise


@router.get("/admin/helper-oversight")
def helper_oversight(user: Admin):
    result = db.rpc("helper_oversight", actor=str(user.id))
    return {**result, "usage": admin_store.usage_this_month()}
