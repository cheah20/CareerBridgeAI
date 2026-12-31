import re

from typing import Annotated, Literal
from uuid import UUID, uuid4

from fastapi import APIRouter, BackgroundTasks, Depends, HTTPException, Query, Response, File, UploadFile
from pydantic import BaseModel, Field

from app.agents.recruit_tools import match_percent
from app.api.seeker import signed_in_admin, signed_in_seeker
from app.core import scope
from app.core.security import require_role
from app.db import recruiter_store as store, supabase as db
from app.db.supabase import eq
from app.schemas import jobs as s
from app.services import skills
from app.schemas.user import CurrentUser, UserRole


async def signed_in_recruiter(user: Annotated[CurrentUser, Depends(require_role(UserRole.RECRUITER))]):
    with scope.use(scope.Scope(str(user.id), user.role)):
        yield


public = APIRouter(prefix="/jobs", tags=["jobs"])
recruiter = APIRouter(prefix="/recruiter", tags=["recruiter"], dependencies=[Depends(signed_in_recruiter)])
seeker = APIRouter(prefix="/seeker", tags=["applications"], dependencies=[Depends(signed_in_seeker)])
admin = APIRouter(prefix="/admin", tags=["reviews"], dependencies=[Depends(signed_in_admin)])
Limit = Annotated[int, Query(ge=1, le=100)]
Offset = Annotated[int, Query(ge=0, le=10000)]
CompanyId = Annotated[UUID, Query()]
Location = Annotated[str | None, Query(max_length=500)]
Industry = Annotated[str | None, Query(max_length=200)]
Search = Annotated[str | None, Query(max_length=100, pattern=r"^[\w\s-]*$")]
PROOF_MAX_BYTES = 5 * 1024 * 1024
PROOF_TYPES = {"pdf": "application/pdf", "png": "image/png", "jpeg": "image/jpeg"}


@public.get("", response_model=list[s.Job])
def published(limit: Limit = 20, offset: Offset = 0,
              search: Search = None,
              location: Location = None,
              work_type: s.WorkType | None = None, work_mode: s.WorkMode | None = None,
              experience_level: s.Experience | None = None, industry: Industry = None,
              min_salary: s.Salary | None = None):
    filters = {"status": "eq.published", "select": store.JOB_COLUMNS + ",companies(name)",
               "order": "published_at.desc,id.asc", "limit": str(limit), "offset": str(offset)}
    if search:
        filters["title"] = f"ilike.*{search}*"
    for key, value in (("location", location), ("work_type", work_type), ("work_mode", work_mode), ("experience_level", experience_level), ("industry", industry)):
        if value:
            filters[key] = eq(value)
    if min_salary is not None:
        amount = format(min_salary, "f")
        filters["or"] = f"(salary_max.gte.{amount},and(salary_max.is.null,salary_min.gte.{amount}))"
    return [store.job_company_name(row) for row in db.select("jobs", **filters)]


@public.get("/{job_id}", response_model=s.Job)
def published_detail(job_id: UUID):
    return store.job(job_id, public=True)


@recruiter.get("/companies", response_model=list[s.CompanyMembership])
def companies():
    return store.companies()


@recruiter.get("/company", response_model=s.Company)
def company(company_id: CompanyId):
    return store.company_profile(company_id)


@recruiter.put("/company", response_model=s.Company)
def save_company(company_id: CompanyId, body: s.CompanyFields):
    store.company_profile(company_id)
    return db.rpc("save_company_profile", actor=store.uid(), company=str(company_id), fields=body.model_dump(mode="json"))


@recruiter.get("/company/auto-reports")
def auto_reports(company_id: CompanyId):
    store.membership(company_id)
    return db.rpc("read_company_auto_reports", actor=store.uid(), company=str(company_id))


@recruiter.put("/company/auto-reports")
def set_auto_reports(company_id: CompanyId, body: s.AutoReports):
    store.membership(company_id)
    return db.rpc("set_company_auto_reports", actor=store.uid(), company=str(company_id), enabled=body.enabled)


@recruiter.post("/talent-pool", response_model=s.TalentPool)
def talent_pool(company_id: CompanyId, body: s.TalentRequirements):
    store.membership(company_id)
    args = body.model_dump() | {"skills": [skills.canonical(name) for name in body.skills]}
    result = db.rpc("talent_pool", actor=store.uid(), company=str(company_id), **args)
    # The page matches rows by the spelling on the job, so send that back.
    for key in ("per_requirement", "breakdown"):
        for row, name in zip(result.get(key, []), body.skills):
            row["value"] = name
    return result


@recruiter.post("/jobs/extract-skills", response_model=s.ExtractedSkills)
def extract_skills(company_id: CompanyId, body: s.ExtractSkills):
    store.membership(company_id)
    return skills.extract(body.text)


@recruiter.get("/jobs", response_model=list[s.RecruiterJob])
def company_jobs(company_id: CompanyId, limit: Limit = 20, offset: Offset = 0, status: s.JobStatus | None = None):
    store.membership(company_id)
    filters = {"company_id": eq(company_id), "select": store.JOB_COLUMNS + ",review_note,taken_down_at", "order": "created_at.desc,id.asc",
               "limit": str(limit), "offset": str(offset)}
    if status:
        filters["status"] = eq(status)
    return db.select("jobs", **filters)


@recruiter.post("/jobs", response_model=s.Job)
def create_job(company_id: CompanyId, body: s.JobFields):
    store.membership(company_id)
    return db.rpc("save_company_job", actor=store.uid(), company=str(company_id), job=None, fields=body.model_dump(mode="json"))


@recruiter.get("/jobs/{job_id}", response_model=s.RecruiterJob)
def company_job(job_id: UUID, company_id: CompanyId):
    return store.job(job_id, company_id, columns=",review_note,taken_down_at")


@recruiter.put("/jobs/{job_id}", response_model=s.Job)
def save_job(job_id: UUID, company_id: CompanyId, body: s.JobFields):
    store.job(job_id, company_id)
    omitted_salary = {"salary_min", "salary_max", "currency"} - body.model_fields_set
    return db.rpc("save_company_job", actor=store.uid(), company=str(company_id), job=str(job_id),
                  fields=body.model_dump(mode="json", exclude=omitted_salary))


@recruiter.delete("/jobs/{job_id}", response_model=s.Deleted)
def delete_job(job_id: UUID, company_id: CompanyId):
    store.job(job_id, company_id)
    db.rpc("manage_company_job", actor=store.uid(), company=str(company_id), job=str(job_id), action="delete")
    return {"deleted": True}


@recruiter.post("/jobs/{job_id}/submit", response_model=s.Job)
def submit_job(job_id: UUID, company_id: CompanyId):
    store.job(job_id, company_id)
    store.require_verified(company_id)
    return db.rpc("submit_company_job", actor=store.uid(), job=str(job_id))


@recruiter.post("/jobs/{job_id}/close", response_model=s.Job)
def close_job(job_id: UUID, company_id: CompanyId):
    store.job(job_id, company_id)
    return db.rpc("manage_company_job", actor=store.uid(), company=str(company_id), job=str(job_id), action="close")


@recruiter.post("/jobs/{job_id}/reopen", response_model=s.Job)
def reopen_job(job_id: UUID, company_id: CompanyId):
    store.job(job_id, company_id)
    store.require_verified(company_id)
    return db.rpc("manage_company_job", actor=store.uid(), company=str(company_id), job=str(job_id), action="reopen")


@recruiter.post("/jobs/{job_id}/check", response_model=s.DraftCheck)
def check_job(job_id: UUID, company_id: CompanyId):
    from app.agents import job_check

    row = store.job(job_id, company_id)
    return job_check.check(job_check.JobDraft(
        title=row["title"], description=row["description"], required_skills=row["required_skills"],
        location=row["location"] or "", closing_date=row["application_deadline"], experience=row["experience_level"],
        education=row["education_requirement"] or "", work_mode=row["work_mode"], work_type=row["work_type"], vacancies=row["vacancy_count"]))


@recruiter.get("/jobs/{job_id}/applicants", response_model=list[s.Application])
def applicants(job_id: UUID, company_id: CompanyId, status: s.ApplicationStatus | None = None, limit: Limit = 20, offset: Offset = 0):
    return store.applicants(job_id, company_id, status, limit, offset)


@recruiter.get("/jobs/{job_id}/applicant-match", response_model=list[s.RankedApplication])
def applicant_match(job_id: UUID, company_id: CompanyId, status: s.ApplicationStatus | None = None, limit: Limit = 20, offset: Offset = 0):
    return store.scored_applicants(job_id, company_id, status, limit, offset)


@recruiter.get("/applications/{application_id}", response_model=s.ApplicantDetail)
def applicant(application_id: UUID, company_id: CompanyId):
    a = store.application(application_id, company_id)
    j = store.job(a["job_id"], company_id)
    skills = store.skill_evidence(application_id, company_id, j["required_skills"])
    return {"application": a, "skills": skills, "match": match_percent(skills)}


@recruiter.get("/applications/{application_id}/history", response_model=list[s.History])
def recruiter_history(application_id: UUID, company_id: CompanyId, limit: Limit = 20, offset: Offset = 0):
    return store.history(application_id, limit, offset, company_id)


@recruiter.put("/applications/{application_id}/status", response_model=s.Application)
def change_status(application_id: UUID, company_id: CompanyId, body: s.StatusChange):
    store.application(application_id, company_id)
    if body.status == "rejected":
        return db.rpc("reject_application", actor=store.uid(), application=str(application_id), reason=body.rejection_reason.value)
    return db.rpc("change_application_status", actor=store.uid(), application=str(application_id), next_status=body.status)


@recruiter.put("/applications/{application_id}/interview", response_model=s.Application)
def interview(application_id: UUID, company_id: CompanyId, body: s.Interview):
    store.application(application_id, company_id)
    return db.rpc("change_application_status", actor=store.uid(), application=str(application_id), next_status="interview",
                  interview=body.model_dump(mode="json"))


@recruiter.get("/applications/{application_id}/email", response_model=s.EmailDraft)
def email_draft(application_id: UUID, company_id: CompanyId):
    return store.email_draft(application_id, company_id)


@recruiter.post("/applications/{application_id}/email", response_model=s.EmailQueued)
def send_email(application_id: UUID, company_id: CompanyId, body: s.EmailSend):
    draft = store.email_draft(application_id, company_id)
    if not draft["available"]:
        raise HTTPException(503, "Email is not set up on this server.")
    # The recruiter approves the exact text they saw.
    if (draft["history_id"], draft["subject"], draft["body"]) != (body.history_id, body.subject, body.body):
        raise HTTPException(409, "The email changed. Review it again before sending.")
    try:
        row = db.rpc("queue_application_email", actor=store.uid(), application=str(application_id), history=body.history_id,
                     exact_subject=body.subject, exact_body=body.body)
    except db.Refused as exc:
        if exc.code == "email_already_sent":
            raise HTTPException(409, "This email was already sent.") from None
        if exc.code == "email_unavailable":
            raise HTTPException(409, "There is no recent change to email about.") from None
        raise
    return {"id": row["id"], "kind": row["kind"], "state": row["state"]}


@recruiter.get("/applications/{application_id}/resume", response_class=Response)
def resume(application_id: UUID, company_id: CompanyId):
    content, mime = store.download(application_id, company_id)
    return Response(content, media_type=mime, headers={"Content-Disposition": "attachment", "Cache-Control": "no-store"})


@recruiter.get("/applications/{application_id}/resume/text", response_model=s.ResumeText)
def resume_text(application_id: UUID, company_id: CompanyId):
    return store.resume_text(application_id, company_id)


@recruiter.post("/applications/{application_id}/report", response_model=s.Report)
def prepare_report(application_id: UUID, company_id: CompanyId):
    from app.agents import recruitment

    return store.public_report(recruitment.start(str(application_id), {}, store.uid(), company_id=str(company_id)))


@recruiter.get("/applications/{application_id}/report/{run_id}", response_model=s.Report)
def report(application_id: UUID, run_id: UUID, company_id: CompanyId):
    store.application(application_id, company_id)
    run = store.required(store.get_run(str(run_id)))
    if run["application_id"] != str(application_id):
        raise HTTPException(404, "Report not found.")
    return store.public_report(run)


@recruiter.get("/applications/{application_id}/requests", response_model=list[s.EvidenceRequest])
def recruiter_requests(application_id: UUID, company_id: CompanyId, limit: Limit = 20, offset: Offset = 0):
    return store.requests(application_id, company_id, limit, offset)


@recruiter.post("/applications/{application_id}/requests", response_model=s.EvidenceRequest)
def draft_request(application_id: UUID, company_id: CompanyId, body: s.RequestDraft):
    store.application(application_id, company_id)
    return db.rpc("save_application_request", actor=store.uid(), application=str(application_id), request=None,
                  expected_version=body.expected_version, content=body.content)


@recruiter.put("/applications/{application_id}/requests/{request_id}", response_model=s.EvidenceRequest)
def revise_request(application_id: UUID, request_id: UUID, company_id: CompanyId, body: s.RequestDraft):
    store.request(request_id, application_id, company_id)
    return db.rpc("save_application_request", actor=store.uid(), application=str(application_id), request=str(request_id),
                  expected_version=body.expected_version, content=body.content)


@recruiter.post("/applications/{application_id}/requests/{request_id}/approve", response_model=s.Approved)
def approve_request(application_id: UUID, request_id: UUID, company_id: CompanyId, body: s.Approval):
    store.request(request_id, application_id, company_id)
    return db.rpc("approve_application_request", actor=store.uid(), request=str(request_id), **body.model_dump(mode="json"))


@recruiter.post("/applications/{application_id}/requests/{request_id}/share", response_model=s.EvidenceRequest)
def share_request(application_id: UUID, request_id: UUID, company_id: CompanyId, body: s.Share):
    row = store.request(request_id, application_id, company_id)
    if row.get("run_id") and not db.rpc("contact_preparation_allowed", actor=store.uid(), application=str(application_id)):
        raise HTTPException(409, "A candidate question needs an active admin rule. An admin has been notified.")
    return db.rpc("share_application_request", actor=store.uid(), request=str(request_id), approval=str(body.approval_id))


@seeker.get("/jobs/recommended", response_model=list[s.SeekerJob])
def recommended(limit: Limit = 20, offset: Offset = 0, location: Location = None,
                work_type: s.WorkType | None = None, experience_level: s.Experience | None = None,
                industry: Industry = None, min_salary: s.Salary | None = None):
    return store.recommended(limit, offset, location=location, work_type=work_type,
                             experience_level=experience_level, industry=industry,
                             min_salary=str(min_salary) if min_salary is not None else None)


EXTERNAL_COLUMNS = "id,source,url,title,company,location,snippet,salary,posted_at"


@seeker.get("/external-jobs", response_model=list[s.ExternalJob])
def external_jobs(limit: Limit = 20, offset: Offset = 0, search: Search = None, location: Location = None):
    # Outside listings are never scored, so newest first is the only order.
    filters = {"select": EXTERNAL_COLUMNS, "order": "posted_at.desc.nullslast,last_seen.desc,id",
               "limit": str(limit), "offset": str(offset)}
    if search:
        filters["or"] = f"(title.ilike.*{search}*,company.ilike.*{search}*,snippet.ilike.*{search}*)"
    if location and (place := re.sub(r"[*%\\]", "", location).strip()):
        filters["location"] = f"ilike.*{place}*"
    return db.select("external_jobs", **filters)


@seeker.get("/external-jobs/{job_id}", response_model=s.ExternalJob)
def external_job(job_id: UUID):
    return store.required(db.one("external_jobs", id=eq(job_id), select=EXTERNAL_COLUMNS))


@seeker.get("/jobs/{job_id}", response_model=s.SeekerJob)
def seeker_job(job_id: UUID):
    rows = store.recommended(1, 0, job_id=str(job_id))
    return store.required(rows[0] if rows else None)


@seeker.get("/applications", response_model=list[s.Application])
def applications(limit: Limit = 20, offset: Offset = 0, status: s.ApplicationStatus | None = None):
    filters = {"seeker_id": eq(store.uid()), "select": store.APPLICATION_COLUMNS + ",jobs(title,companies(name))", "order": "applied_at.desc,id.asc",
               "limit": str(limit), "offset": str(offset)}
    if status:
        filters["status"] = eq(status)
    return [store.seeker_application(row) for row in db.select("applications", **filters)]


@seeker.post("/applications", response_model=s.Application)
def apply(body: s.Apply):
    store.job(body.job_id, public=True)
    store.required(db.one("resumes", id=eq(body.resume_id), owner_id=eq(store.uid()), upload_state="eq.completed", select="id"))
    return db.rpc("apply_to_job", actor=store.uid(), job=str(body.job_id), resume=str(body.resume_id), note=body.note)


@seeker.get("/applications/{application_id}", response_model=s.Application)
def application(application_id: UUID):
    return store.application(application_id)


@seeker.post("/applications/{application_id}/withdraw", response_model=s.Application)
def withdraw(application_id: UUID):
    store.application(application_id)
    return db.rpc("withdraw_application", actor=store.uid(), application=str(application_id))


@seeker.get("/applications/{application_id}/history", response_model=list[s.History])
def history(application_id: UUID, limit: Limit = 20, offset: Offset = 0):
    return store.history(application_id, limit, offset)


@seeker.get("/applications/{application_id}/requests", response_model=list[s.EvidenceRequest])
def candidate_requests(application_id: UUID, limit: Limit = 20, offset: Offset = 0):
    return store.requests(application_id, None, limit, offset)


@seeker.post("/applications/{application_id}/requests/{request_id}/reply", response_model=s.EvidenceRequest)
def candidate_reply(application_id: UUID, request_id: UUID, body: s.Reply):
    store.request(request_id, application_id)
    return db.rpc("reply_application_request", actor=store.uid(), request=str(request_id), response=body.response)


def _job_findings(row):
    from app.agents import job_check

    draft = job_check.JobDraft(
        title=row["title"], description=row["description"], required_skills=row.get("required_skills", []),
        location=row.get("location") or "", closing_date=row.get("application_deadline"), experience=row["experience_level"],
        education=row.get("education_requirement") or "", work_mode=row["work_mode"],
        work_type=row["work_type"], vacancies=row.get("vacancy_count", 1))
    return job_check.check(draft)["findings"]


@admin.get("/jobs", response_model=list[s.AdminJob])
def review_jobs(limit: Limit = 20, offset: Offset = 0, status: Literal["pending_review", "all"] = "pending_review"):
    filters = {} if status == "all" else {"status": "eq.pending_review"}
    rows = db.select("jobs", **filters, select=store.JOB_COLUMNS + ",created_at,draft_version,companies(name,verification_status)",
                     order="created_at.asc,id.asc", limit=str(limit), offset=str(offset))
    result = []
    for row in rows:
        company = row.get("companies") or {}
        result.append(dict(row, company_name=company.get("name", "Company unavailable"),
                           company_verified=company.get("verification_status") == "verified",
                           check_findings=_job_findings(row)))
    return result


@admin.post("/jobs/{job_id}/review", response_model=s.Job)
def review_job(job_id: UUID, body: s.JobReview):
    row = store.required(db.one("jobs", id=eq(job_id), select=store.JOB_COLUMNS + ",draft_version"))
    if body.expected_version is not None and body.expected_version != row["draft_version"]:
        raise HTTPException(409, "This job changed. Refresh and review it again.")
    note = (body.note or "").strip()
    if body.decision == "published" and len(note) < 10:
        company = db.one("companies", id=eq(row["company_id"]), select="verification_status")
        if (company or {}).get("verification_status") != "verified" or _job_findings(row):
            raise HTTPException(422, "Enter a review note of at least 10 characters.")
    if body.decision == "rejected":
        note = f"{body.category}: {note}"
    try:
        return db.rpc("review_checked_job", actor=store.uid(), job=str(job_id), decision=body.decision,
                      note=note or None, expected_version=row["draft_version"])
    except db.Refused as exc:
        if exc.code == "job_review_changed":
            raise HTTPException(409, "This job changed. Refresh and review it again.") from None
        if exc.code == "review_note_required":
            raise HTTPException(422, "Enter a review note of at least 10 characters.") from None
        raise


@admin.get("/companies", response_model=list[s.Company])
def review_companies(limit: Limit = 20, offset: Offset = 0, status: Literal["pending", "re_review", "verified", "rejected", "all"] = "pending"):
    filters = {} if status == "all" else {"verification_status": eq(status)}
    return db.select("companies", **filters, select=store.COMPANY_COLUMNS + ",created_at", order="created_at.asc,id.asc", limit=str(limit), offset=str(offset))


@admin.post("/companies/{company_id}/review", response_model=s.Company)
def review_company(company_id: UUID, body: s.CompanyReview):
    store.required(db.one("companies", id=eq(company_id), select="id"))
    return db.rpc("review_company", actor=store.uid(), company=str(company_id), **body.model_dump())


@recruiter.post("/applications/{application_id}/report/{run_id}/request", response_model=s.EvidenceRequest)
def report_request(application_id: UUID, run_id: UUID, company_id: CompanyId, body: s.RunVersion):
    store.application_run(application_id, company_id, run_id)
    if not db.rpc("contact_preparation_allowed", actor=store.uid(), application=str(application_id)):
        raise HTTPException(409, "A candidate question needs an active admin rule. An admin has been notified.")
    return db.rpc("draft_preparation_request", actor=store.uid(), application=str(application_id), run=str(run_id), expected_version=body.expected_version)


@recruiter.post("/applications/{application_id}/report/{run_id}/continue", response_model=s.Report)
def continue_report(application_id: UUID, run_id: UUID, company_id: CompanyId, body: s.ContinueReport):
    return store.public_report(store.continue_report(application_id, company_id, run_id, body.request_id, body.expected_version))


class RejectionCount(BaseModel):
    month: str = Field(pattern=r"^\d{4}-\d{2}$")
    reason: s.RejectionReason
    count: str = Field(pattern=r"^(Fewer than 5|[5-9]|[1-9][0-9]+)$")


@admin.get("/rejection-trends", response_model=list[RejectionCount])
def rejection_trends():
    return db.rpc("rejection_trends", actor=store.uid())


def proof_company(company_id: CompanyId):
    store.membership(company_id)
    return company_id


@recruiter.post("/company/proof")
async def upload_proof(company_id: Annotated[UUID, Depends(proof_company)], file: Annotated[UploadFile, File()]):
    from app.services.resume_text import UnsupportedFile, detect_kind

    data = await file.read(PROOF_MAX_BYTES + 1)
    if not data or len(data) > PROOF_MAX_BYTES:
        raise HTTPException(400, "Choose a nonempty proof file up to 5 MB.")
    try:
        kind = detect_kind(data)
    except UnsupportedFile:
        raise HTTPException(400, "Choose a PDF, PNG or JPEG proof file.") from None
    if kind not in PROOF_TYPES or file.content_type != PROOF_TYPES[kind]:
        raise HTTPException(400, "Choose a PDF, PNG or JPEG proof file.")
    store.membership(company_id)
    path = f"{company_id}/{uuid4()}.{kind}"
    db.upload(path, data, PROOF_TYPES[kind], bucket="company-documents")
    try:
        previous = db.rpc("set_company_proof", actor=store.uid(), company=str(company_id), path=path)["previous"]
    except db.Refused:
        db.remove(path, bucket="company-documents")
        raise
    if previous and re.fullmatch(rf"{company_id}/[0-9a-f-]{{36}}\.(pdf|png|jpeg)", previous):
        db.remove(previous, bucket="company-documents")
    return {"uploaded": True}


@admin.get("/companies/{company_id}/proof", response_class=Response)
def view_proof(company_id: UUID):
    row = store.required(db.one("companies", id=eq(company_id), select="proof_document_path"))
    path = row.get("proof_document_path")
    extension = (path or "").rsplit(".", 1)[-1]
    if not path or not re.fullmatch(rf"{company_id}/[0-9a-f-]{{36}}\.(pdf|png|jpeg)", path):
        raise HTTPException(404, "Proof not found.")
    content = db.download(path, bucket="company-documents")
    db.rpc("record_company_proof_view", actor=store.uid(), company=str(company_id))
    return Response(content, media_type=PROOF_TYPES[extension], headers={
        "Cache-Control": "no-store", "Content-Disposition": "attachment", "X-Content-Type-Options": "nosniff"})


REPORT_REASONS = Literal["asks_for_money", "suspicious_contact", "not_a_real_job", "unfair_requirements",
                         "wrong_details", "other"]
RISK_ORDER = {"high": 0, "medium": 1, "low": 2}


class JobReport(BaseModel):
    reason: REPORT_REASONS
    note: str = Field(default="", max_length=500)


class AdminNote(BaseModel):
    note: str = Field(min_length=10, max_length=1000)


@seeker.post("/jobs/{job_id}/report")
def report_job(job_id: UUID, body: JobReport):
    try:
        row = db.rpc("report_job", actor=store.uid(), job=str(job_id), reason=body.reason, note=body.note.strip())
    except db.Refused as exc:
        if exc.code == "already_reported":
            raise HTTPException(409, "You already reported this job. An admin will look at it.") from None
        if exc.code == "job_missing":
            raise HTTPException(404, "This job is no longer open.") from None
        raise
    return {"id": row["id"], "reason": row["reason"], "status": row["status"]}


def job_risk(row) -> tuple[str, list[str]]:
    from app.agents import job_check

    draft = job_check.JobDraft(title=row["title"], description=row["description"], work_mode=row["work_mode"],
                               location=row.get("location") or "")
    signals = list(job_check.suspicious_signals(draft))
    if job_check.unfair(f"{row['title']} {row['description']}"):
        signals.append("The posting asks for personal traits such as age, gender or race.")
    # Asking for money is the clearest scam sign, so it alone makes the risk high.
    if len(signals) >= 2 or any("pay a fee" in s for s in signals):
        return "high", signals
    return ("medium" if signals else "low"), signals


@admin.get("/job-reports")
def job_reports(view: Literal["open", "taken_down"] = "open"):
    columns = store.JOB_COLUMNS + ",review_note,taken_down_at,companies(name)"
    if view == "taken_down":
        rows = db.select("jobs", status="eq.rejected", taken_down_at="not.is.null", select=columns,
                         order="taken_down_at.desc,id", limit="100")
        return [store.job_company_name(r) | {"review_note": r.get("review_note"), "taken_down_at": r["taken_down_at"]}
                for r in rows]
    reports = db.select("job_reports", status="eq.open", select="id,job_id,reason,note,created_at",
                        order="created_at.desc,id", limit="500")
    by_job: dict[str, list] = {}
    for r in reports:
        by_job.setdefault(r["job_id"], []).append(r)
    if not by_job:
        return []
    jobs = db.select("jobs", id=f"in.({','.join(by_job)})", status="eq.published", select=columns)
    result = []
    for row in jobs:
        found = by_job[row["id"]]
        risk, signals = job_risk(row)
        reasons: dict[str, int] = {}
        for r in found:
            reasons[r["reason"]] = reasons.get(r["reason"], 0) + 1
        result.append(store.job_company_name(row) | {
            "risk": risk, "signals": signals, "report_count": len(found), "reasons": reasons,
            "notes": [r["note"] for r in found if r["note"]][:5], "latest_report_at": found[0]["created_at"]})
    # Newest first, then the stable sort puts higher risk and more reports on top.
    result.sort(key=lambda j: j["latest_report_at"], reverse=True)
    result.sort(key=lambda j: (RISK_ORDER[j["risk"]], -j["report_count"]))
    return result


def _admin_job_action(rpc: str, job_id: UUID, note: str):
    try:
        return db.rpc(rpc, actor=store.uid(), job=str(job_id), note=note.strip())
    except db.Refused as exc:
        if exc.code == "review_note_required":
            raise HTTPException(422, "Enter a note of at least 10 characters.") from None
        if exc.code == "invalid_job_state":
            raise HTTPException(409, "This job changed. Refresh and try again.") from None
        raise


@admin.post("/jobs/{job_id}/take-down", response_model=s.Job)
def take_down(job_id: UUID, body: AdminNote, tasks: BackgroundTasks):
    from app.agents import emails

    row = _admin_job_action("take_down_job", job_id, body.note)
    tasks.add_task(emails.job_taken_down_alert, row)
    return row


@admin.post("/jobs/{job_id}/restore", response_model=s.Job)
def restore(job_id: UUID, body: AdminNote):
    return _admin_job_action("restore_job", job_id, body.note)


@admin.post("/jobs/{job_id}/dismiss-reports")
def dismiss_reports(job_id: UUID, body: AdminNote):
    return {"dismissed": _admin_job_action("dismiss_job_reports", job_id, body.note)}


@admin.get("/exports/{kind}")
def admin_export(kind: Literal["users", "companies", "jobs", "applications", "ai_usage", "job_reports"]):
    from app.services import exports

    return exports.admin_export(kind, store.uid())


@recruiter.get("/exports/applicants")
def applicants_export(company_id: CompanyId):
    from app.services import exports

    store.membership(company_id)
    return exports.company_applicants(company_id, store.uid())


class Question(BaseModel):
    question: str = Field(min_length=3, max_length=500)


@recruiter.post("/applications/{application_id}/ask")
def ask_assistant(application_id: UUID, company_id: CompanyId, body: Question):
    from app.agents import applicant_assistant as assistant

    try:
        return assistant.ask(application_id, company_id, body.question.strip(), store.uid())
    except assistant.AssistantUnavailable as exc:
        raise HTTPException(503, str(exc)) from None
