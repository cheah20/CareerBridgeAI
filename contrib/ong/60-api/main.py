from datetime import datetime
import re
from typing import Literal

from fastapi import FastAPI, HTTPException, Query
from fastapi.middleware.cors import CORSMiddleware
from pydantic import BaseModel, Field

import llm
import store

app = FastAPI(
    title="CareerBridge Admin Back End (#60)",
    description="FastAPI service backing Admin pages #31, #32, #54, #55, #56, #57, #58, and #59 using sample_data.json.",
    version="1.0.0",
)

# Enable CORS so local frontend HTML files (Live Server / Chrome) can call this API cleanly
app.add_middleware(
    CORSMiddleware,
    allow_origins=["*"],
    allow_credentials=True,
    allow_methods=["*"],
    allow_headers=["*"],
)

# Forbidden PII keys that must never appear in anonymized analytics (#59)
FORBIDDEN_PII_KEYS = {
    "name",
    "applicantname",
    "recruitername",
    "candidatename",
    "email",
    "phone",
    "nric",
    "ic",
}

EMAIL_REGEX = re.compile(r"^[^\s@]+@[^\s@]+\.[^\s@]+$")


# ---------------------------------------------------------------------------
# Helper Utilities
# ---------------------------------------------------------------------------
def load_safe_data() -> dict:
    """Load sample_data.json with clean HTTP 500 error handling if JSON is corrupted."""
    try:
        return store.load()
    except Exception as exc:
        raise HTTPException(
            status_code=500,
            detail=f"Failed to load sample_data.json: {exc}",
        ) from exc


def find_by_id(items: list[dict], item_id: str, label: str) -> dict:
    """Find a record by string ID or raise HTTP 404."""
    for item in items:
        if str(item.get("id")) == str(item_id):
            return item
    raise HTTPException(status_code=404, detail=f"{label} '{item_id}' not found.")


# ---------------------------------------------------------------------------
# Pydantic Request Schemas
# ---------------------------------------------------------------------------
class UserUpdate(BaseModel):
    name: str | None = None
    email: str | None = None
    role: Literal["Job Seeker", "Recruiter", "Admin"] | None = None
    status: Literal["Active", "Disabled"] | None = None


class CompanyApproveIn(BaseModel):
    verified_checklist: bool = Field(
        ...,
        description="Must be true to confirm the admin verified SSM and PDF proof.",
    )


class RejectReasonIn(BaseModel):
    category: str = Field(..., min_length=3)
    details: str = Field(..., min_length=10, description="Detailed explanation (min 10 chars).")


class JobApproveIn(BaseModel):
    confirmed: bool = Field(..., description="Admin confirmation checkbox.")
    override_reason: str = Field(
        default="",
        description="Mandatory (min 10 chars) if AI riskScore >= 70 or employer is unverified.",
    )


class ModelSwitchIn(BaseModel):
    confirmed: bool = Field(..., description="Admin confirmation checkbox.")
    reason: str = Field(
        default="",
        description="Mandatory (min 10 chars) when rolling back or accuracy decreases.",
    )


class AlertStatusUpdate(BaseModel):
    status: Literal["Open", "Investigating", "Resolved"]
    resolution_category: str = ""
    resolution_details: str = ""


class BugStatusUpdate(BaseModel):
    status: Literal["Open", "In Progress", "Resolved"]
    resolution_category: str = ""
    resolution_details: str = ""


class RiskExplainIn(BaseModel):
    title: str = Field(..., min_length=2)
    description: str = Field(..., min_length=5)


# ---------------------------------------------------------------------------
# Health Check & Task #31: Admin Dashboard
# ---------------------------------------------------------------------------
@app.get("/health", tags=["System"])
def health_check():
    """Simple health check endpoint for monitoring and keep-alive pings."""
    return {"status": "ok", "timestamp": datetime.now().isoformat(timespec="seconds")}


@app.get("/admin/dashboard", tags=["#31 Admin Dashboard"])
def get_admin_dashboard():
    """Return live aggregated metrics for Task #31 Admin Dashboard."""
    data = load_safe_data()
    users = data.get("users", [])
    companies = data.get("companies", [])
    jobs = data.get("jobs", [])
    models = data.get("models", [])
    alerts = data.get("alerts", [])

    # Compute Users Per Role dynamically from sample data
    job_seekers = sum(1 for u in users if u.get("role") == "Job Seeker")
    recruiters = sum(1 for u in users if u.get("role") == "Recruiter")
    admins = sum(1 for u in users if u.get("role") == "Admin")

    # Compute Pending Queues (#54 & #55)
    pending_companies = sum(1 for c in companies if c.get("status") == "Waiting")
    pending_jobs = sum(1 for j in jobs if j.get("status") == "Waiting")

    # Identify Active Fraud Detection Model (#56)
    active_fraud_model = next(
        (m for m in models if m.get("pipeline") == "Suspicious Job Detection" and m.get("active")),
        None,
    )

    # Compute Unresolved Alerts (#57)
    active_critical = sum(
        1 for a in alerts if a.get("severity") == "Critical" and a.get("status") != "Resolved"
    )
    active_warnings = sum(
        1 for a in alerts if a.get("severity") == "Warning" and a.get("status") != "Resolved"
    )

    # Derive overall system health status
    if active_critical > 0:
        system_health = "Critical"
    elif active_warnings > 0:
        system_health = "Warning"
    else:
        system_health = "Good"

    return {
        "usersPerRole": {
            "total": len(users),
            "jobSeekers": job_seekers,
            "recruiters": recruiters,
            "admins": admins,
        },
        "systemOperations": {
            "pendingCompanyReviews": pending_companies,
            "pendingJobReviews": pending_jobs,
            "activeApplications": 3491,
            "apiUsageToday": "842k",
        },
        "aiModel": {
            "version": (
                f"{active_fraud_model['version']} ({active_fraud_model['name']})"
                if active_fraud_model
                else "No active model"
            ),
            "lastUpdated": active_fraud_model["trainedDate"] if active_fraud_model else "N/A",
            "status": "Online" if active_fraud_model else "Offline",
        },
        "recentErrors": {
            "criticalErrors": active_critical,
            "warningAlerts": active_warnings,
            "systemHealth": system_health,
        },
    }


# ---------------------------------------------------------------------------
# Task #32: Users and Roles Management
# ---------------------------------------------------------------------------
@app.get("/admin/users", tags=["#32 Users & Roles"])
def list_users(
    role: str | None = Query(default=None, description="Filter by role: Job Seeker, Recruiter, Admin"),
    status: str | None = Query(default=None, description="Filter by status: Active, Disabled"),
    search: str | None = Query(default=None, description="Search by ID, name, or email"),
):
    """List users with optional role, status, and keyword search filters."""
    users = load_safe_data().get("users", [])
    if role:
        users = [u for u in users if u.get("role", "").lower() == role.lower()]
    if status:
        users = [u for u in users if u.get("status", "").lower() == status.lower()]
    if search:
        q = search.strip().lower()
        users = [
            u
            for u in users
            if q in str(u.get("id", "")).lower()
            or q in u.get("name", "").lower()
            or q in u.get("email", "").lower()
        ]
    return users


@app.patch("/admin/users/{user_id}", tags=["#32 Users & Roles"])
def update_user(user_id: str, changes: UserUpdate):
    """Update a non-Admin user's name, email, role, or status with Business Rule checks."""
    data = load_safe_data()
    users = data.get("users", [])
    user = find_by_id(users, user_id, "User")

    # Business Rule: Existing Admin accounts are System Restricted
    if user.get("role") == "Admin":
        raise HTTPException(
            status_code=403,
            detail="System Restricted: Existing Admin accounts cannot be modified or disabled here.",
        )

    if changes.name is not None:
        cleaned_name = changes.name.strip()
        if len(cleaned_name) < 2:
            raise HTTPException(status_code=400, detail="Name must be at least 2 characters.")
        user["name"] = cleaned_name

    if changes.email is not None:
        cleaned_email = changes.email.strip()
        if not EMAIL_REGEX.match(cleaned_email):
            raise HTTPException(status_code=400, detail="Invalid email address format.")
        # Business Rule: Prevent duplicate emails across accounts
        duplicate = next(
            (
                u
                for u in users
                if str(u.get("id")) != str(user_id)
                and u.get("email", "").lower() == cleaned_email.lower()
            ),
            None,
        )
        if duplicate:
            raise HTTPException(
                status_code=409,
                detail=f"Email '{cleaned_email}' is already registered to user #{duplicate['id']}.",
            )
        user["email"] = cleaned_email

    if changes.status is not None:
        user["status"] = changes.status

    if changes.role is not None:
        user["role"] = changes.role
        # Business Rule: Promoted Admin accounts must always be Active
        if changes.role == "Admin":
            user["status"] = "Active"

    store.save(data)
    return user


@app.delete("/admin/users/{user_id}", tags=["#32 Users & Roles"])
def delete_user(user_id: str):
    """Delete a non-Admin user account."""
    data = load_safe_data()
    users = data.get("users", [])
    user = find_by_id(users, user_id, "User")

    if user.get("role") == "Admin":
        raise HTTPException(
            status_code=403,
            detail="System Restricted: Admin accounts cannot be deleted.",
        )

    data["users"] = [u for u in users if str(u.get("id")) != str(user_id)]
    store.save(data)
    return {"deleted": True, "id": user_id}


# ---------------------------------------------------------------------------
# Task #54: Company Verification
# ---------------------------------------------------------------------------
@app.get("/admin/companies", tags=["#54 Company Verification"])
def list_companies(
    status: str | None = Query(default=None, description="Filter by Waiting, Approved, or Rejected"),
    search: str | None = Query(default=None, description="Search by name, SSM no., location, or email"),
):
    """List company verification submissions with optional status and keyword filters."""
    companies = load_safe_data().get("companies", [])
    if status and status.lower() != "all":
        companies = [c for c in companies if c.get("status", "").lower() == status.lower()]
    if search:
        q = search.strip().lower()
        companies = [
            c
            for c in companies
            if q in c.get("id", "").lower()
            or q in c.get("name", "").lower()
            or q in c.get("regNo", "").lower()
            or q in c.get("location", "").lower()
            or q in c.get("contactEmail", "").lower()
        ]
    return companies


@app.post("/admin/companies/{company_id}/approve", tags=["#54 Company Verification"])
def approve_company(company_id: str, body: CompanyApproveIn):
    """Approve a company verification request after mandatory checklist confirmation."""
    if not body.verified_checklist:
        raise HTTPException(
            status_code=400,
            detail="You must confirm SSM registration and PDF verification (verified_checklist=true).",
        )

    data = load_safe_data()
    company = find_by_id(data.get("companies", []), company_id, "Company")

    if company.get("status") == "Approved":
        raise HTTPException(status_code=409, detail=f"Company '{company['name']}' is already Approved.")

    company["status"] = "Approved"
    company["rejectionReason"] = ""

    # Sync employer verification flag on any pending jobs from this company (#55)
    for job in data.get("jobs", []):
        if job.get("company") == company.get("name"):
            job["companyVerified"] = True

    store.save(data)
    return company


@app.post("/admin/companies/{company_id}/reject", tags=["#54 Company Verification"])
def reject_company(company_id: str, body: RejectReasonIn):
    """Reject a company verification request with a mandatory reason."""
    details = body.details.strip()
    if len(details) < 10:
        raise HTTPException(
            status_code=400,
            detail="Rejection details must be at least 10 characters long.",
        )

    data = load_safe_data()
    company = find_by_id(data.get("companies", []), company_id, "Company")

    if company.get("status") == "Rejected":
        raise HTTPException(status_code=409, detail=f"Company '{company['name']}' is already Rejected.")

    company["status"] = "Rejected"
    company["rejectionReason"] = f"{body.category.strip()} — {details}"
    store.save(data)
    return company


# ---------------------------------------------------------------------------
# Task #55: Job Review
# ---------------------------------------------------------------------------
@app.get("/admin/jobs", tags=["#55 Job Review"])
def list_review_jobs(
    status: str | None = Query(default=None, description="Waiting, Approved, Rejected"),
    risk_tier: str | None = Query(default=None, description="high (>=70), medium (40-69), low (<40)"),
    search: str | None = Query(default=None, description="Search title, company, or trigger keyword"),
):
    """List submitted job postings strictly sorted by highest AI riskScore first."""
    jobs = load_safe_data().get("jobs", [])

    # Business Rule #1: Always sort descending by AI fraud riskScore
    jobs = sorted(jobs, key=lambda j: j.get("riskScore", 0), reverse=True)

    if status and status.lower() != "all":
        jobs = [j for j in jobs if j.get("status", "").lower() == status.lower()]

    if risk_tier:
        tier = risk_tier.lower()
        if tier == "high":
            jobs = [j for j in jobs if j.get("riskScore", 0) >= 70]
        elif tier == "medium":
            jobs = [j for j in jobs if 40 <= j.get("riskScore", 0) < 70]
        elif tier == "low":
            jobs = [j for j in jobs if j.get("riskScore", 0) < 40]

    if search:
        q = search.strip().lower()
        jobs = [
            j
            for j in jobs
            if q in j.get("id", "").lower()
            or q in j.get("title", "").lower()
            or q in j.get("company", "").lower()
            or any(q in kw.lower() for kw in j.get("keywords", []))
        ]
    return jobs


@app.post("/admin/jobs/{job_id}/approve", tags=["#55 Job Review"])
def approve_job(job_id: str, body: JobApproveIn):
    """Approve a job posting with Dual Approval Safeguard (High AI Risk OR Unverified Company)."""
    if not body.confirmed:
        raise HTTPException(status_code=400, detail="Admin confirmation checkbox must be true.")

    data = load_safe_data()
    job = find_by_id(data.get("jobs", []), job_id, "Job")

    if job.get("status") == "Approved":
        raise HTTPException(status_code=409, detail=f"Job '{job['id']}' is already Approved.")

    requires_override = job.get("riskScore", 0) >= 70 or not job.get("companyVerified", False)
    override_note = body.override_reason.strip()

    if requires_override and len(override_note) < 10:
        raise HTTPException(
            status_code=400,
            detail=(
                "High-risk (>=70%) or unverified employer jobs require an override_reason "
                "of at least 10 characters."
            ),
        )

    job["status"] = "Approved"
    if requires_override:
        job["decisionNote"] = f"Approved with Override Note: {override_note}"
        job["companyVerified"] = True
    else:
        job["decisionNote"] = ""

    store.save(data)
    return job


@app.post("/admin/jobs/{job_id}/reject", tags=["#55 Job Review"])
def reject_job(job_id: str, body: RejectReasonIn):
    """Reject a job posting with a mandatory fraud/policy reason."""
    details = body.details.strip()
    if len(details) < 10:
        raise HTTPException(status_code=400, detail="Rejection explanation must be at least 10 characters.")

    data = load_safe_data()
    job = find_by_id(data.get("jobs", []), job_id, "Job")

    if job.get("status") == "Rejected":
        raise HTTPException(status_code=409, detail=f"Job '{job['id']}' is already Rejected.")

    job["status"] = "Rejected"
    job["decisionNote"] = f"{body.category.strip()} — {details}"
    store.save(data)
    return job


# ---------------------------------------------------------------------------
# Task #56: AI Models and Datasets
# ---------------------------------------------------------------------------
@app.get("/admin/models", tags=["#56 AI Models & Datasets"])
def list_models(
    pipeline: str | None = Query(default=None, description="Filter by AI pipeline name"),
    active_only: bool = Query(default=False, description="Return only currently active production models"),
):
    """List AI model versions with accuracy, precision, recall, F1, and active status."""
    models = load_safe_data().get("models", [])
    if pipeline and pipeline.lower() != "all":
        models = [m for m in models if m.get("pipeline", "").lower() == pipeline.lower()]
    if active_only:
        models = [m for m in models if m.get("active") is True]
    return models


@app.get("/admin/datasets", tags=["#56 AI Models & Datasets"])
def list_datasets():
    """List training and evaluation datasets used across CareerBridge AI pipelines."""
    return load_safe_data().get("datasets", [])


@app.post("/admin/models/{model_id}/switch", tags=["#56 AI Models & Datasets"])
def switch_active_model(model_id: str, body: ModelSwitchIn):
    """Deploy a new model version or roll back to a previous version (Single Active Model per Pipeline)."""
    if not body.confirmed:
        raise HTTPException(status_code=400, detail="Confirmation checkbox must be true to switch models.")

    data = load_safe_data()
    models = data.get("models", [])
    target = find_by_id(models, model_id, "Model")

    if target.get("active"):
        raise HTTPException(status_code=409, detail=f"Model '{target['version']}' is already active.")

    current_active = next(
        (m for m in models if m.get("pipeline") == target.get("pipeline") and m.get("active")),
        None,
    )

    is_rollback = target.get("actionType") == "Roll back"
    is_regression = current_active is not None and target.get("accuracy", 0) < current_active.get("accuracy", 0)
    reason_text = body.reason.strip()

    # Business Rule: Rollback or accuracy regression requires an audit reason (>= 10 chars)
    if (is_rollback or is_regression) and len(reason_text) < 10:
        raise HTTPException(
            status_code=400,
            detail="Rolling back or switching to a lower-accuracy model requires a reason (min 10 chars).",
        )

    # Enforce Single Active Model per Pipeline
    for m in models:
        if m.get("pipeline") == target.get("pipeline"):
            if m.get("id") == target.get("id"):
                m["active"] = True
                action_word = "Rolled back" if is_rollback else "Deployed"
                m["deployNote"] = (
                    f"{action_word}: {reason_text}"
                    if reason_text
                    else f"Promoted {target['version']} to active production."
                )
            else:
                m["active"] = False

    store.save(data)
    return {
        "switched": True,
        "pipeline": target["pipeline"],
        "activeModel": target,
    }


# ---------------------------------------------------------------------------
# Task #57: Alerts and Errors
# ---------------------------------------------------------------------------
@app.get("/admin/alerts", tags=["#57 Alerts & Errors"])
def list_alerts(
    severity: str | None = Query(default=None, description="Critical, Warning, Info"),
    service: str | None = Query(default=None, description="Filter by affected module/service"),
    status: str | None = Query(default=None, description="Open, Investigating, Resolved"),
):
    """List system alerts sorted by unresolved priority (Open/Investigating first, Critical first)."""
    alerts = load_safe_data().get("alerts", [])
    status_rank = {"Open": 1, "Investigating": 2, "Resolved": 3}
    sev_rank = {"Critical": 1, "Warning": 2, "Info": 3}

    alerts = sorted(
        alerts,
        key=lambda a: (
            status_rank.get(a.get("status", ""), 9),
            sev_rank.get(a.get("severity", ""), 9),
            a.get("occurredAt", ""),
        ),
    )

    if severity and severity.lower() != "all":
        alerts = [a for a in alerts if a.get("severity", "").lower() == severity.lower()]
    if service and service.lower() != "all":
        alerts = [a for a in alerts if a.get("service", "").lower() == service.lower()]
    if status and status.lower() != "all":
        alerts = [a for a in alerts if a.get("status", "").lower() == status.lower()]
    return alerts


@app.patch("/admin/alerts/{alert_id}", tags=["#57 Alerts & Errors"])
def update_alert_status(alert_id: str, body: AlertStatusUpdate):
    """Transition an alert between Open -> Investigating -> Resolved with mandatory audit note."""
    data = load_safe_data()
    alert = find_by_id(data.get("alerts", []), alert_id, "Alert")

    if alert.get("status") == "Resolved":
        raise HTTPException(
            status_code=409,
            detail=f"Alert '{alert_id}' is already Resolved and locked for audit integrity.",
        )

    if body.status == "Resolved":
        details = body.resolution_details.strip()
        category = body.resolution_category.strip() or "Root cause fixed & verified"
        if len(details) < 10:
            raise HTTPException(
                status_code=400,
                detail="Resolving an alert requires resolution_details of at least 10 characters.",
            )
        alert["resolutionNote"] = f"{category} — {details}"

    alert["status"] = body.status
    store.save(data)
    return alert


# ---------------------------------------------------------------------------
# Task #58: Bug Reports
# ---------------------------------------------------------------------------
@app.get("/admin/bugs", tags=["#58 Bug Reports"])
def list_bugs(
    priority: str | None = Query(default=None, description="High, Medium, Low"),
    status: str | None = Query(default=None, description="Open, In Progress, Resolved"),
    reporter_role: str | None = Query(default=None, description="Job Seeker, Recruiter, QA / Admin"),
):
    """List user-submitted bug reports sorted by unresolved status and priority."""
    bugs = load_safe_data().get("bugs", [])
    status_rank = {"Open": 1, "In Progress": 2, "Resolved": 3}
    prio_rank = {"High": 1, "Medium": 2, "Low": 3}

    bugs = sorted(
        bugs,
        key=lambda b: (
            status_rank.get(b.get("status", ""), 9),
            prio_rank.get(b.get("priority", ""), 9),
            b.get("submittedAt", ""),
        ),
    )

    if priority and priority.lower() != "all":
        bugs = [b for b in bugs if b.get("priority", "").lower() == priority.lower()]
    if status and status.lower() != "all":
        bugs = [b for b in bugs if b.get("status", "").lower() == status.lower()]
    if reporter_role and reporter_role.lower() != "all":
        bugs = [b for b in bugs if b.get("reporterRole", "").lower() == reporter_role.lower()]
    return bugs


@app.patch("/admin/bugs/{bug_id}", tags=["#58 Bug Reports"])
def update_bug_status(bug_id: str, body: BugStatusUpdate):
    """Update a bug report's Kanban status with mandatory fix verification notes when resolving."""
    data = load_safe_data()
    bug = find_by_id(data.get("bugs", []), bug_id, "Bug report")

    if bug.get("status") == "Resolved":
        raise HTTPException(
            status_code=409,
            detail=f"Bug '{bug_id}' is already Resolved and locked for audit integrity.",
        )

    if body.status == "Resolved":
        details = body.resolution_details.strip()
        category = body.resolution_category.strip() or "Fixed & verified"
        if len(details) < 10:
            raise HTTPException(
                status_code=400,
                detail="Resolving a bug requires resolution_details of at least 10 characters.",
            )
        bug["resolutionNote"] = f"{category} — {details}"

    bug["status"] = body.status
    store.save(data)
    return bug


# ---------------------------------------------------------------------------
# Task #59: Rejection Reasons Trends (Strictly Anonymized, Zero Names)
# ---------------------------------------------------------------------------
@app.get("/admin/rejection-trends", tags=["#59 Rejection Trends"])
def get_rejection_trends(
    months: int = Query(default=6, ge=1, le=12, description="Number of recent months to return (e.g., 3 or 6)"),
):
    """Return strictly anonymized monthly counts per fixed rejection reason (zero PII/names)."""
    trends = load_safe_data().get("rejection_trends", {})
    fixed_reasons = trends.get("fixedReasons", [])
    monthly_counts = trends.get("monthlyCounts", [])

    # Business Rule: Strip any forbidden PII keys and coerce counts to non-negative integers
    sanitized_months = []
    for entry in monthly_counts[-months:]:
        safe_counts = {}
        raw_counts = entry.get("counts", {})
        for r in fixed_reasons:
            val = raw_counts.get(r["id"], 0)
            safe_counts[r["id"]] = max(0, int(val)) if isinstance(val, (int, float)) else 0

        # Construct strictly whitelisted object (drops any accidental name/email fields)
        sanitized_entry = {
            "month": str(entry.get("month", "")),
            "label": str(entry.get("label", "")),
            "counts": safe_counts,
        }
        # Double-check no forbidden key exists
        for forbidden in FORBIDDEN_PII_KEYS:
            sanitized_entry.pop(forbidden, None)
        sanitized_months.append(sanitized_entry)

    return {
        "privacyVerified": True,
        "fixedReasons": fixed_reasons,
        "monthlyCounts": sanitized_months,
    }


# ---------------------------------------------------------------------------
# Optional LLM Helper Endpoint (Works with or without OpenRouter API Key)
# ---------------------------------------------------------------------------
@app.post("/admin/ai/explain-risk", tags=["AI Helper (Optional LLM)"])
def explain_job_risk(payload: RiskExplainIn):
    """
    Use OpenRouter LLM (via llm.py) to explain why a job posting looks suspicious or safe.
    Automatically falls back to a deterministic rule-based sample explanation when no API key is configured.
    """
    prompt = (
        "You are a job fraud analyst for CareerBridge. In two short sentences, explain whether "
        "this job posting looks suspicious or legitimate and why. Never invent personal data.\n\n"
        f"Title: {payload.title}\nDescription: {payload.description}"
    )
    answer = llm.ask(prompt)
    if answer is not None:
        return {"explanation": answer, "source": "llm"}

    # Deterministic fallback when OPENROUTER_API_KEY is not set
    text_lower = f"{payload.title} {payload.description}".lower()
    red_flags = [
        kw
        for kw in [
            "registration fee",
            "whatsapp only",
            "telegram",
            "instant payout",
            "no experience",
            "personal bank account",
            "daily cash",
            "guaranteed commission",
        ]
        if kw in text_lower
    ]
    if red_flags:
        return {
            "explanation": (
                f"Flagged as suspicious (sample rule fallback): detected high-risk phrases "
                f"({', '.join(red_flags)}). Recommend manual SSM check before approval."
            ),
            "source": "sample",
        }
    return {
        "explanation": (
            "No common scam phrases detected (sample rule fallback). "
            "Verify employer SSM registration (#54) and salary realism before publishing."
        ),
        "source": "sample",
    }