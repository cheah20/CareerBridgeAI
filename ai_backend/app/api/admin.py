import secrets
import string
from datetime import UTC, datetime, timedelta
from threading import Lock
from typing import Annotated, Literal
from uuid import UUID

from fastapi import APIRouter, BackgroundTasks, Depends, HTTPException, Path, Query
from pydantic import AwareDatetime, BaseModel, ConfigDict, Field, StrictBool

from app.agents import admin_patrol, emails, recruit_tools
from app.api.seeker import signed_in_admin, signed_in_seeker
from app.core.security import get_current_user, require_pending_admin, require_role, require_super_admin
from app.db import admin_alerts, admin_store
from app.db import supabase as db
from app.ml import registry
from app.services import system_check as system_checks
from app.services.rejection import ADVICE
from app.schemas.jobs import ReviewList
from app.schemas.user import CurrentUser, UserRole

Admin = Annotated[CurrentUser, Depends(require_role(UserRole.ADMIN))]
SuperAdmin = Annotated[CurrentUser, Depends(require_super_admin)]
PendingAdmin = Annotated[CurrentUser, Depends(require_pending_admin)]
User = Annotated[CurrentUser, Depends(get_current_user)]
Seeker = Annotated[CurrentUser, Depends(require_role(UserRole.JOB_SEEKER))]
Recruiter = Annotated[CurrentUser, Depends(require_role(UserRole.RECRUITER))]
router = APIRouter(tags=["account controls"])

_ADMIN_INVITE_DAYS = 7
_EMAIL_PATTERN = r"^[^@\s]+@[^@\s]+\.[^@\s]+$"
_REFUSALS = {
    "admin_required": (403, "Only a super admin can do this."),
    "self_change_refused": (403, "You cannot change your own account here."),
    "self_reset_refused": (403, "Change your own password from Settings."),
    "onboarding_expired": (403, "This invitation expired. Ask a super admin to reset it."),
    "actor_refused": (403, "This account cannot do that."),
    "last_super_admin": (409, "The last super admin cannot be removed or demoted."),
    "admin_reset_required": (409, "Reset this admin's temporary password before enabling the account."),
    "already_admin": (409, "This account is already an admin."),
    "not_locked": (409, "This admin account is not locked."),
    "already_onboarded": (409, "This admin account is already set up."),
    "invalid_admin": (422, "Check the name and notification email."),
    "invalid_user_change": (422, "Choose a valid account change."),
    "user_missing": (404, "Account not found."),
}


def _refused(exc: db.Refused):
    code, message = _REFUSALS.get(exc.code, (400, "This could not be saved. Please check and try again."))
    raise HTTPException(code, message)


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


class NewAdmin(Input):
    email: str = Field(min_length=3, max_length=254, pattern=_EMAIL_PATTERN)
    full_name: str = Field(min_length=1, max_length=160)


class AdminOnboarding(Input):
    full_name: str = Field(min_length=1, max_length=160)
    notification_email: str = Field(min_length=3, max_length=254, pattern=_EMAIL_PATTERN)
    new_password: str = Field(min_length=8, max_length=72)


_model_change_lock = Lock()
Version = Annotated[str, Path(pattern=r"^[A-Za-z0-9._-]{1,40}$")]


class SystemCheck(BaseModel):
    key: str
    label: str
    tag: Literal["API", "AI"]
    status: Literal["pass", "fail"]
    detail: str | None = None
    error: str | None = None


class AdminUser(BaseModel):
    id: UUID
    full_name: str | None = None
    role: UserRole
    account_status: str
    deletion_requested_at: datetime | None = None
    created_at: datetime | None = None
    is_super_admin: bool = False
    admin_state: str = "active"


def _temp_password() -> str:
    alphabet = string.ascii_letters + string.digits
    return "".join(secrets.choice(alphabet) for _ in range(14)) + "aA1"


def _temp_expiry() -> datetime:
    return datetime.now(UTC) + timedelta(days=_ADMIN_INVITE_DAYS)


def _discard_auth_user(target: str) -> None:
    try:
        db.delete_auth_user(target)
    except (db.Refused, db.StoreUnavailable):
        pass


class DeletionRequest(BaseModel):
    id: UUID
    full_name: str | None = None
    account_status: str
    deletion_requested_at: datetime
    disable_after: datetime


@router.get("/admin/dashboard")
def dashboard(user: Admin):
    result = admin_store.read(user.id, "stats")
    if not user.is_super_admin:
        # Technical counters are for the super admin only.
        return {key: val for key, val in result.items() if key not in ("agent_runs", "errors")}
    return {**result, "ai_usage": admin_store.usage_this_month()}


@router.get("/admin/alerts")
def alerts(user: SuperAdmin):
    return admin_alerts.list_alerts()


@router.post("/admin/alerts/{alert}")
def change_alert(alert: UUID, body: AlertChange, user: SuperAdmin):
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
    if target == user.id:
        raise HTTPException(403, "You cannot change your own account here.")
    # Admins can suspend seekers and recruiters. Only a super admin changes roles.
    if body.action == "role" and not user.is_super_admin:
        raise HTTPException(403, "Only a super admin can change roles.")
    try:
        return db.rpc("admin_change_user", actor=str(user.id), target=str(target),
                      action=body.action, new_role=body.role)
    except db.Refused as exc:
        _refused(exc)


@router.get("/admin/admin-accounts")
def admin_accounts(user: SuperAdmin, limit: int = Query(50, ge=1, le=100),
                   offset: int = Query(0, ge=0, le=10000)):
    return db.rpc("list_admin_accounts", actor=str(user.id), page_size=limit, page_offset=offset)


@router.post("/admin/admin-accounts")
def create_admin(body: NewAdmin, user: SuperAdmin):
    email = body.email.strip().lower()
    full_name = body.full_name.strip()
    password = _temp_password()
    expires = _temp_expiry()
    try:
        created = db.create_admin_user(email=email, password=password, full_name=full_name)
    except db.Refused:
        raise HTTPException(409, "An account with this email already exists.") from None
    target = str(created.get("id") or "")
    if not target:
        raise HTTPException(503, "The account service did not return a user.")
    try:
        row = db.rpc("provision_admin", actor=str(user.id), target=target, full_name=full_name,
                     notification_email=email, expires_at=expires.isoformat())
    except db.Refused as exc:
        _discard_auth_user(target)
        _refused(exc)
    except db.StoreUnavailable:
        _discard_auth_user(target)
        raise
    return {**row, "email": email, "temporary_password": password, "expires_at": expires.isoformat()}


def _reset_admin(target: UUID, action: str, user: CurrentUser):
    if target == user.id:
        raise HTTPException(400, "Change your own password from Settings.")
    row = db.one("profiles", id=db.eq(str(target)), select="role,admin_state,account_status")
    if row is None or row.get("role") != "admin":
        raise HTTPException(404, "Admin account not found.")
    if action == "unlock" and row.get("admin_state") != "locked":
        raise HTTPException(409, "This admin account is not locked.")
    password = _temp_password()
    expires = _temp_expiry()
    try:
        result = db.rpc("reset_admin_account", actor=str(user.id), target=str(target),
                        action=action, expires_at=expires.isoformat())
    except db.Refused as exc:
        _refused(exc)
    db.set_auth_password(str(target), password)
    return {**result, "temporary_password": password, "expires_at": expires.isoformat()}


@router.post("/admin/admin-accounts/{target}/reset")
def reset_admin(target: UUID, user: SuperAdmin):
    return _reset_admin(target, "reset", user)


@router.post("/admin/admin-accounts/{target}/unlock")
def unlock_admin(target: UUID, user: SuperAdmin):
    return _reset_admin(target, "unlock", user)


@router.post("/admin/onboarding")
def admin_onboarding(body: AdminOnboarding, user: PendingAdmin):
    if len(body.new_password.encode("utf-8")) > 72:
        raise HTTPException(422, "Use at most 72 bytes for the password.")
    # Reset the password first, so a lost reply never leaves the shared one active.
    db.set_auth_password(str(user.id), body.new_password)
    try:
        result = db.rpc("complete_admin_onboarding", actor=str(user.id),
                        full_name=body.full_name.strip(),
                        notification_email=body.notification_email.strip().lower())
    except db.Refused as exc:
        _refused(exc)
    if result.get("locked"):
        raise HTTPException(403, "This invitation expired. Ask a super admin to reset it.")
    return result


@router.post("/bug-reports")
def report_bug(body: BugReport, user: User, tasks: BackgroundTasks):
    fields = {"actor": str(user.id), "severity": body.severity, "description": body.description}
    if body.subject is not None:
        if not body.subject.strip() or not body.description.strip():
            raise HTTPException(422, "Enter a subject and message.")
        report = db.rpc("file_bug_report_with_subject", **fields, subject=body.subject.strip())
    else:
        report = db.rpc("file_bug_report", **fields)
    # Mail goes out after the reply, so a mail problem never loses the report.
    tasks.add_task(emails.bug_alert, report)
    return report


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
def rules(user: SuperAdmin, limit: int = Query(50, ge=1, le=100), offset: int = Query(0, ge=0, le=10000)):
    return admin_store.read(user.id, "rules", limit, offset)


@router.put("/admin/standing-rules/{rule}")
def edit_rule(rule: UUID, body: RuleEdit, user: SuperAdmin):
    return db.rpc("edit_admin_rule", actor=str(user.id), rule=str(rule), expected_version=body.expected_version,
                  duty=body.duty, enabled=body.enabled, actions=body.actions,
                  expiry=body.expires_at.isoformat() if body.expires_at else None)


@router.get("/admin/reviews", response_model=ReviewList)
def reviews(user: Admin, limit: int = Query(50, ge=1, le=100), offset: int = Query(0, ge=0, le=10000)):
    return admin_store.read(user.id, "reviews", limit, offset)


@router.get("/admin/audit")
def audit(user: SuperAdmin, limit: int = Query(50, ge=1, le=100), offset: int = Query(0, ge=0, le=10000)):
    return admin_store.read(user.id, "audit", limit, offset)


@router.get("/admin/deletion-requests", response_model=list[DeletionRequest])
def deletions(user: SuperAdmin, limit: int = Query(50, ge=1, le=100), offset: int = Query(0, ge=0, le=10000)):
    return admin_store.read(user.id, "deletions", limit, offset)


@router.get("/account/deletion-request")
def deletion_status(user: User):
    row = db.one("profiles", id=db.eq(str(user.id)), select="deletion_requested_at")
    if row is None:
        raise HTTPException(404, "Account not found.")
    return {"requested": row.get("deletion_requested_at") is not None}


@router.post("/account/deletion-request")
def request_deletion(user: User):
    try:
        return db.rpc("request_account_deletion", actor=str(user.id), cancel=False)
    except db.Refused as exc:
        _refused(exc)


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
def models(user: SuperAdmin):
    admin_store.read(user.id, "rules", 1)
    return registry.summary()


@router.get("/admin/system-check", response_model=list[SystemCheck])
def system_check(user: SuperAdmin):
    return system_checks.run()


@router.post("/admin/models/{version}/deploy")
def deploy_model(version: Version, user: SuperAdmin, body: ModelChange | None = None):
    return _change_model("deploy", version, user, body)


@router.post("/admin/models/rollback")
def rollback_model(user: SuperAdmin, body: ModelChange | None = None):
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
    # Write the audit row before the live model changes.
    db.rpc("record_model_change", actor=str(user.id), action=action, version=target, previous=reg["deployed"])
    registry.change(reg, action, target)
    return registry.summary(reg)


@router.get("/admin/patrol")
def patrol_status(user: SuperAdmin):
    admin_store.read(user.id, "rules", 1)
    return admin_patrol.status()


@router.post("/admin/patrol/run")
def patrol_run(user: SuperAdmin):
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
def agent_traces(user: SuperAdmin, limit: int = Query(50, ge=1, le=100), offset: int = Query(0, ge=0, le=10000)):
    return db.rpc("read_admin_agent_traces", actor=str(user.id), selected=None, page_size=limit, page_offset=offset)


@router.get("/admin/agent-traces/{run}")
def agent_trace(run: UUID, user: SuperAdmin):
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
def helper_oversight(user: SuperAdmin):
    result = db.rpc("helper_oversight", actor=str(user.id))
    return {**result, "usage": admin_store.usage_this_month()}
