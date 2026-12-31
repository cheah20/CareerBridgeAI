from datetime import date, datetime
from decimal import Decimal
from typing import Annotated, Literal
from urllib.parse import urlsplit
from uuid import UUID

from pydantic import BaseModel, ConfigDict, Field, field_validator, model_serializer, model_validator

from app.services.rejection import RejectionReason

WorkType = Literal["full_time", "part_time", "contract", "internship", "temporary"]
WorkMode = Literal["on_site", "remote", "hybrid"]
Experience = Literal["entry", "junior", "mid", "senior", "lead"]
JobStatus = Literal["draft", "pending_review", "published", "rejected", "closed"]
ApplicationStatus = Literal["applied", "under_review", "shortlisted", "interview", "offer", "hired", "rejected", "withdrawn"]


class Input(BaseModel):
    model_config = ConfigDict(extra="forbid", str_strip_whitespace=True)


class CompanyFields(Input):
    name: str = Field(min_length=1, max_length=200)
    registration_no: str | None = Field(default=None, max_length=200)
    industry: str | None = Field(default=None, max_length=200)
    website: str | None = Field(default=None, max_length=500)
    description: str | None = Field(default=None, max_length=10000)
    location: str | None = Field(default=None, max_length=500)


class CompanyMembership(BaseModel):
    id: UUID
    name: str
    verification_status: str


class Company(CompanyFields):
    model_config = ConfigDict(extra="ignore")
    id: UUID
    verification_status: str
    rejection_reason: str | None = None
    created_at: datetime | None = None


Salary = Annotated[Decimal, Field(ge=0, max_digits=12, decimal_places=2)]


class JobFields(Input):
    title: str = Field(min_length=1, max_length=300)
    description: str = Field(default="", max_length=20000)
    location: str | None = Field(default=None, max_length=500)
    work_type: WorkType
    work_mode: WorkMode
    experience_level: Experience
    required_skills: list[Annotated[str, Field(min_length=1, max_length=100)]] = Field(default_factory=list, max_length=100)
    education_requirement: str | None = Field(default=None, max_length=500)
    industry: str | None = Field(default=None, max_length=200)
    vacancy_count: int = Field(default=1, ge=1, le=10000)
    application_deadline: date | None = None
    salary_min: Salary | None = None
    salary_max: Salary | None = None
    currency: str = Field(default="MYR", pattern=r"^[A-Z]{3}$")

    @model_validator(mode="after")
    def salary_order(self):
        if self.salary_min is not None and self.salary_max is not None and self.salary_min > self.salary_max:
            raise ValueError("Monthly salary from must be at most monthly salary to.")
        return self


class Job(JobFields):
    model_config = ConfigDict(extra="ignore")
    id: UUID
    company_id: UUID
    status: JobStatus
    published_at: datetime | None = None
    coverage: float | None = None
    company_name: str | None = None


class RecruiterJob(Job):
    taken_down_at: datetime | None = None
    take_down_note: str | None = None

    @model_validator(mode="before")
    @classmethod
    def admin_note(cls, data):
        # Only a take down shares the admin's note; normal review notes stay internal.
        if isinstance(data, dict) and data.get("taken_down_at"):
            return data | {"take_down_note": data.get("review_note")}
        return data


class SeekerJob(Job):
    source: Literal["careerbridge"] = "careerbridge"
    matched_skills: list[str] = Field(default_factory=list)
    missing_skills: list[str] = Field(default_factory=list)
    applied: bool = False


def jooble_url(value) -> bool:
    try:
        url = urlsplit(str(value or ""))
    except ValueError:
        return False
    host = (url.hostname or "").lower()
    return url.scheme in ("http", "https") and (host == "jooble.org" or host.endswith(".jooble.org"))


class ExternalJob(BaseModel):
    model_config = ConfigDict(extra="ignore")
    id: UUID
    source: Literal["jooble"]
    url: str | None
    title: str
    company: str | None = None
    location: str | None = None
    snippet: str | None = None
    salary: str | None = None
    posted_at: datetime | None = None

    @field_validator("url", mode="before")
    @classmethod
    def jooble_only(cls, value):
        # The seeker is sent to this link, so only Jooble pages are kept.
        return value if jooble_url(value) else None


class TalentRequirements(Input):
    skills: list[Annotated[str, Field(min_length=1, max_length=100)]] = Field(default_factory=list, max_length=30)
    experience_level: Experience | None = None
    location: str | None = Field(default=None, min_length=1, max_length=500)


class ExtractSkills(Input):
    text: str = Field(min_length=1, max_length=20_000)


class ExtractedSkills(BaseModel):
    required: list[str]
    nice_to_have: list[str]


class PoolCount(BaseModel):
    count: int | None
    hidden: bool


class RequirementCount(PoolCount):
    kind: Literal["skill", "experience", "location"]
    value: str


class RequirementBreakdown(BaseModel):
    kind: Literal["skill", "experience", "location"]
    value: str
    shut_out_alone: PoolCount
    fit_without: PoolCount
    unlocked: PoolCount


class TalentPool(BaseModel):
    pool: PoolCount
    matching: PoolCount
    per_requirement: list[RequirementCount]
    breakdown: list[RequirementBreakdown] = []


class AdminJob(Job):
    company_verified: bool = False
    draft_version: int
    created_at: datetime | None = None
    check_findings: list[dict] = Field(default_factory=list)


class Apply(Input):
    job_id: UUID
    resume_id: UUID
    note: str | None = Field(default=None, max_length=5000)


class Application(BaseModel):
    applicant_name: str | None = None
    job_title: str | None = None
    company_name: str | None = None
    id: UUID
    job_id: UUID
    seeker_id: UUID | None = None
    resume_id: UUID | None = None
    status: ApplicationStatus
    applied_at: datetime
    rejection_reason: RejectionReason | None = None
    rejection_advice: str | None = None
    cover_note: str | None = None
    interview_at: datetime | None = None
    interview_mode: str | None = None
    interview_place: str | None = None
    interview_link: str | None = None
    interview_note: str | None = None


class StatusChange(Input):
    status: Literal["under_review", "shortlisted", "interview", "offer", "hired", "rejected"]
    rejection_reason: RejectionReason | None = None

    @model_validator(mode="after")
    def reason_matches_status(self):
        if (self.status == "rejected") != (self.rejection_reason is not None):
            raise ValueError("Choose a reason only when rejecting an application.")
        return self


class Interview(Input):
    interview_at: datetime
    interview_mode: Literal["on_site", "phone", "video"]
    interview_place: str | None = Field(default=None, max_length=1000)
    interview_link: str | None = Field(default=None, max_length=1000)
    interview_note: str | None = Field(default=None, max_length=3000)


class History(BaseModel):
    id: int
    application_id: UUID
    from_status: ApplicationStatus | None = None
    to_status: ApplicationStatus
    changed_at: datetime
    # A role only, never a name or id, because the seeker sees this too.
    changed_by: Literal["candidate", "recruiter", "admin", "system"] = "system"


class RequestDraft(Input):
    content: str = Field(min_length=1, max_length=5000)
    expected_version: int = Field(default=1, ge=1)


class Approval(Input):
    expected_version: int = Field(ge=1)
    exact_draft: str = Field(min_length=1, max_length=5000)
    expiry: datetime


class Share(Input):
    approval_id: UUID


class AutoReports(Input):
    enabled: bool = Field(strict=True)


class EmailDraft(BaseModel):
    available: bool
    history_id: int | None = None
    kind: Literal["status_changed", "interview_arranged"] | None = None
    subject: str | None = None
    body: str | None = None
    sent: bool = False


class EmailSend(Input):
    history_id: int = Field(ge=1)
    subject: str = Field(min_length=1, max_length=200)
    body: str = Field(min_length=1, max_length=5000)


class EmailQueued(BaseModel):
    id: UUID
    kind: str
    state: str


class Reply(Input):
    response: str = Field(min_length=1, max_length=5000)


class EvidenceRequest(BaseModel):
    run_id: UUID | None = None
    skill: str | None = None
    id: UUID
    application_id: UUID
    draft: str
    version: int
    shared_at: datetime | None = None
    reply: str | None = None
    replied_at: datetime | None = None


class Approved(BaseModel):
    id: UUID
    request_id: UUID
    version: int
    expires_at: datetime


class JobReview(Input):
    expected_version: int | None = Field(default=None, ge=1)
    decision: Literal["published", "rejected"]
    category: Literal["Job description", "Requirements", "Posting details", "Other"] | None = None
    note: str | None = Field(default=None, max_length=3000)

    @model_validator(mode="after")
    def rejection_note(self):
        if self.decision == "rejected" and (self.category is None or not (self.note or "").strip()):
            raise ValueError("Choose a category and add a note before rejecting a job.")
        return self


class CompanyReview(Input):
    decision: Literal["verified", "rejected"]
    reason: str | None = Field(default=None, max_length=3000)

    @model_validator(mode="after")
    def rejection_note(self):
        if self.decision == "rejected" and not self.reason:
            raise ValueError("Add a note before rejecting a company.")
        return self


class CloseMatch(BaseModel):
    where: str
    text: str
    similarity: float


class SkillEvidence(BaseModel):
    skill: str
    evidence_level: Literal["documented", "self_reported", "missing", "hypothetical", "verified"]
    proof: str | None = None
    source: str | None = None
    # A resume line that may show a missing skill in other words. The recruiter judges it.
    related: CloseMatch | None = None

    @model_serializer(mode="wrap")
    def _skip_empty_related(self, handler):
        out = handler(self)
        if out.get("related") is None:
            # Keep the old shape while close matches are off.
            out.pop("related", None)
        return out


class ApplicantDetail(BaseModel):
    application: Application
    skills: list[SkillEvidence]
    match: int | None = Field(default=None, ge=0, le=100)


class RankedApplication(Application):
    match: int | None = Field(default=None, ge=0, le=100)
    education: Literal["diploma", "bachelor", "postgraduate"] | None = None
    years_experience: float | None = None
    profile_skills: list[str] = Field(default_factory=list)
    skills: list[SkillEvidence] = Field(default_factory=list)


class ResumeText(BaseModel):
    text: str
    mime_type: str | None = None
    file_removed: bool


class Report(BaseModel):
    id: UUID
    status: str
    version: int
    report: dict | None = None
    draft: dict | None = None
    marker: Literal["AI-assisted preparation", "Prepared automatically"]


class Deleted(BaseModel):
    deleted: bool


class Finding(BaseModel):
    level: str
    field: str
    text: str
    why: str


class DraftCheck(BaseModel):
    findings: list[Finding]
    receipt: dict


class RunVersion(Input):
    expected_version: int = Field(ge=1)


class ContinueReport(RunVersion):
    request_id: UUID


class CompanyReviewRow(BaseModel):
    id: UUID
    company_name: str
    verification_status: str
    created_at: datetime | None = None


class JobReviewRow(BaseModel):
    id: UUID
    company_id: UUID | None = None
    job_title: str
    company_name: str
    status: str
    created_at: datetime | None = None


class PatrolNotice(BaseModel):
    id: UUID
    rule_id: UUID | None = None
    rule_version: int | None = None
    target_id: UUID | None = None
    source_version: int | None = None
    created_at: datetime | None = None


class ReviewList(BaseModel):
    companies: list[CompanyReviewRow]
    jobs: list[JobReviewRow]
    incidents: list[PatrolNotice]
