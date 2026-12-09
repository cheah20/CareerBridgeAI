import sys
from datetime import date, datetime
from pathlib import Path
from typing import Literal

from fastapi import FastAPI, HTTPException
from fastapi.middleware.cors import CORSMiddleware
from pydantic import BaseModel

import llm
import store

# Task #71: skill extraction lives in the sibling folder 71-skill-extraction
sys.path.insert(0, str(Path(__file__).resolve().parent.parent / "71-skill-extraction"))
import extractor  # noqa: E402

# Task #72: talent counts live in the sibling folder 72-talent-count
sys.path.insert(0, str(Path(__file__).resolve().parent.parent / "72-talent-count"))
import talent_counter  # noqa: E402

app = FastAPI(title="CareerBridge Recruiter & Jobs API")

app.add_middleware(
    CORSMiddleware,
    allow_origins=["*"],
    allow_credentials=False,
    allow_methods=["*"],
    allow_headers=["*"],
)

RejectionReason = Literal[
    "Missing skill",
    "Not enough experience",
    "Missing certificate",
    "Role filled",
]

ALLOWED_STATUSES = {
    "Applied",
    "Under Review",
    "Shortlisted",
    "Interview",
    "Offer",
    "Hired",
    "Rejected",
    "Withdrawn",
}

# The six requirements on the talent simulator page (68) and what each one means for the real counting
SIMULATOR_REQUIREMENTS = {
    "flutter": ("skill", "Flutter"),
    "dart": ("skill", "Dart"),
    "rest_api": ("skill", "REST API"),
    "exp_1_plus": ("min_years", 1),
    "bachelors": ("min_education", "Bachelor's"),
    "kl_selangor": ("locations", ["Kuala Lumpur", "Selangor"]),
}


class JobIn(BaseModel):
    title: str
    company: str
    location: str
    min_salary: int = 3000
    work_type: str = "Full-time"
    experience_level: str = "Junior"
    industry: str = "Information Technology"
    description: str = ""
    skills: list[str] = []


class JobUpdate(BaseModel):
    title: str | None = None
    location: str | None = None
    min_salary: int | None = None
    work_type: str | None = None
    experience_level: str | None = None
    industry: str | None = None
    status: str | None = None


class StatusUpdateIn(BaseModel):
    status: str
    rejection_reason: RejectionReason | None = None


class CompanyUpdate(BaseModel):
    name: str | None = None
    industry: str | None = None
    size: str | None = None
    address: str | None = None
    website: str | None = None


class InterviewIn(BaseModel):
    application_id: int
    interview_date: str  # YYYY-MM-DD
    interview_time: str  # HH:MM
    location_or_link: str = ""
    notes: str = ""


class Question(BaseModel):
    text: str


class SimulatorRequest(BaseModel):
    enabled_requirements: list[str] = [
        "flutter",
        "dart",
        "rest_api",
        "exp_1_plus",
        "bachelors",
        "kl_selangor",
    ]


@app.get("/health")
def health():
    return {"status": "ok", "service": "careerbridge-recruiter-api"}


@app.get("/company")
def get_company():
    return store.load().get("company", {})


@app.put("/company")
def update_company(changes: CompanyUpdate):
    data = store.load()
    company = data.setdefault("company", {})
    company.update(changes.model_dump(exclude_none=True))  # verification_status cannot be changed here
    store.save(data)
    return company


@app.get("/jobs")
def list_jobs(
    location: str | None = None,
    min_salary: int | None = None,
    work_type: str | None = None,
    experience_level: str | None = None,
    industry: str | None = None,
    status: str | None = None,
):
    jobs = store.load().get("jobs", [])
    if location:
        jobs = [j for j in jobs if location.lower() in j.get("location", "").lower()]
    if min_salary is not None:
        jobs = [j for j in jobs if j.get("min_salary", 0) >= min_salary]
    if work_type:
        jobs = [j for j in jobs if work_type.lower() == j.get("work_type", "").lower()]
    if experience_level:
        jobs = [
            j
            for j in jobs
            if experience_level.lower() in j.get("experience_level", "").lower()
        ]
    if industry:
        jobs = [j for j in jobs if industry.lower() in j.get("industry", "").lower()]
    if status:
        jobs = [j for j in jobs if status.lower() == j.get("status", "").lower()]
    return sorted(jobs, key=lambda j: j.get("match_score", 0), reverse=True)


@app.get("/jobs/{job_id}")
def get_job(job_id: int):
    for job in store.load().get("jobs", []):
        if job["id"] == job_id:
            return job
    raise HTTPException(404, "Job not found")


@app.post("/jobs", status_code=201)
def add_job(job: JobIn):
    data = store.load()
    jobs = data.setdefault("jobs", [])
    new = {
        "id": max((j["id"] for j in jobs), default=0) + 1,
        "status": "draft",
        "match_score": 80,
        "matching_skills": job.skills[:2],
        "missing_skills": job.skills[2:],
        **job.model_dump(),
    }
    jobs.append(new)
    store.save(data)
    return new


@app.patch("/jobs/{job_id}")
def update_job(job_id: int, changes: JobUpdate):
    data = store.load()
    for job in data.get("jobs", []):
        if job["id"] == job_id:
            job.update(changes.model_dump(exclude_none=True))
            store.save(data)
            return job
    raise HTTPException(404, "Job not found")


def _change_status(application: dict, status: str, reason: str | None = None) -> None:
    """Change the status and add a line to the history shown on the applicant detail page."""
    application.setdefault("status_history", []).append(
        {"from": application.get("status"), "to": status, "date": date.today().isoformat()}
    )
    application["status"] = status
    application["rejection_reason"] = reason if status == "Rejected" else None


@app.get("/jobs/{job_id}/applicants")
def list_job_applicants(job_id: int):
    applications = [
        a for a in store.load().get("applications", []) if a.get("job_id") == job_id
    ]
    return sorted(applications, key=lambda a: a.get("match_score", 0), reverse=True)


@app.get("/applications/{app_id}")
def get_application(app_id: int):
    for application in store.load().get("applications", []):
        if application["id"] == app_id:
            return application
    raise HTTPException(404, "Application not found")


@app.patch("/applications/{app_id}/status")
def update_application_status(app_id: int, payload: StatusUpdateIn):
    if payload.status not in ALLOWED_STATUSES:
        raise HTTPException(400, "Invalid application status")
    if payload.status == "Rejected" and not payload.rejection_reason:
        raise HTTPException(
            400,
            "Rejection reason is required when status is Rejected (Missing skill, Not enough experience, Missing certificate, Role filled)",
        )
    if payload.status != "Rejected" and payload.rejection_reason is not None:
        raise HTTPException(
            400, "Rejection reason can only be set when status is Rejected"
        )

    data = store.load()
    for application in data.get("applications", []):
        if application["id"] == app_id:
            _change_status(application, payload.status, payload.rejection_reason)
            store.save(data)
            return application
    raise HTTPException(404, "Application not found")


@app.post("/interviews", status_code=201)
def schedule_interview(payload: InterviewIn):
    try:
        datetime.strptime(payload.interview_date, "%Y-%m-%d")
        datetime.strptime(payload.interview_time, "%H:%M")
    except ValueError:
        raise HTTPException(422, "interview_date must be YYYY-MM-DD and interview_time must be HH:MM")
    data = store.load()
    application = next(
        (a for a in data.get("applications", []) if a["id"] == payload.application_id), None
    )
    if application is None:
        raise HTTPException(404, "Application not found")
    interviews = data.setdefault("interviews", [])
    interview = {"id": max((i["id"] for i in interviews), default=0) + 1, **payload.model_dump()}
    interviews.append(interview)
    if application.get("status") != "Interview":  # like the interview page: scheduling moves the status
        _change_status(application, "Interview")
    store.save(data)
    return {"interview": interview, "application_status": application["status"]}


def _simulator_request(keys: list[str]) -> dict:
    request = {"skills": [], "min_years": None, "min_education": None, "locations": []}
    for key in keys:
        if key not in SIMULATOR_REQUIREMENTS:
            raise HTTPException(422, f"Unknown requirement: {key}")
        kind, value = SIMULATOR_REQUIREMENTS[key]
        if kind == "skill":
            request["skills"].append(value)
        else:
            request[kind] = value
    return request


def _check_id(kind: str, value) -> str:
    if kind == "skill":
        return f"skill:{extractor.canonicalize(value)}"
    return {"min_years": "experience", "min_education": "education", "locations": "location"}[kind]


# Used by the talent simulator page (68). Real counts over the 400 made-up profiles, not fixed numbers.
@app.post("/simulator/counts")
def simulator_counts(req: SimulatorRequest):
    enabled = set(req.enabled_requirements)
    chosen = talent_counter.talent_counts(_simulator_request(req.enabled_requirements), "cleaned")
    everything = talent_counter.talent_counts(_simulator_request(list(SIMULATOR_REQUIREMENTS)), "cleaned")
    shut_out = {r["id"]: r["shut_out_alone"] for r in everything["requirements"]}
    breakdown = [
        {"id": key, "shutout": shut_out[_check_id(kind, value)], "enabled": key in enabled}
        for key, (kind, value) in SIMULATOR_REQUIREMENTS.items()
    ]
    breakdown.sort(key=lambda r: r["shutout"], reverse=True)
    return {
        "source": "counted from the made-up profiles",
        "pool_size": chosen["pool_size"],
        "fitting_candidates": chosen["total"],
        "requirements": breakdown,
    }


class ExtractRequest(BaseModel):
    text: str


# Task #71: send {"text": "..."}, get back the required and nice_to_have skills.
# Default is exact matching (best F1 on the 30 labelled jobs); add ?method=fuzzy for typo-tolerant matching.
@app.post("/jobs/extract-skills")
def extract_skills(req: ExtractRequest, method: Literal["exact", "fuzzy"] = "exact"):
    if method == "fuzzy":
        return extractor.extract_fuzzy(req.text)
    return extractor.extract_exact(req.text)


class TalentRequest(BaseModel):
    skills: list[str] = []
    min_years: float | None = None
    min_education: str | None = None  # SPM, Diploma, Bachelor's, Master's or PhD
    locations: list[str] = []
    match: Literal["exact", "cleaned", "fuzzy"] = "cleaned"


# Task #72: real counts over the 400 made-up profiles (no AI guessing).
# Send the requirements, get back the total and, for each requirement, how many people it shuts out.
@app.post("/recruiter/talent-simulator")
def talent_simulator(req: TalentRequest):
    try:
        return talent_counter.talent_counts(req.model_dump(exclude={"match"}), req.match)
    except ValueError as err:
        raise HTTPException(422, str(err))


# works with or without an api key
@app.post("/ai/summary")
def summary(q: Question):
    answer = llm.ask(f"Summarise this job description in one sentence:\n\n{q.text}")
    if answer is None:
        return {"summary": q.text[:120], "source": "sample"}
    return {"summary": answer, "source": "llm"}