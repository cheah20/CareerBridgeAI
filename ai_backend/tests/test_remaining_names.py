from uuid import uuid4

import pytest
from fastapi import HTTPException

from app.api import admin, jobs
from app.core import scope
from app.core.security import require_role
from app.db import recruiter_store, supabase as db
from app.schemas.jobs import Application, Job
from app.schemas.user import CurrentUser, UserRole
from tests.test_jobs_api import Database


def test_remaining_name_reads_are_narrow_and_company_scoped(monkeypatch):
    database = Database()
    monkeypatch.setattr(db, "_send", database.send)
    actor, seeker, company, other = (str(uuid4()) for _ in range(4))
    database.add("company_members", user_id=actor, company_id=company)
    database.add("companies", id=company, name="Synthetic Birch")
    database.add("profiles", id=seeker, full_name="Synthetic Rowan")
    job = database.add("jobs", company_id=company, title="Synthetic analyst", status="pending_review",
                       description="Review data", work_type="full_time", work_mode="remote", experience_level="entry")
    application = database.add("applications", job_id=job["id"], seeker_id=seeker, status="applied",
                               applied_at="2026-11-13T00:00:00Z")
    with scope.use(scope.Scope(actor, "recruiter")):
        row = recruiter_store.applicants(job["id"], company, None, 20, 0)[0]
        assert Application.model_validate(row).applicant_name == "Synthetic Rowan"
        row = recruiter_store.application(application["id"], company)
        assert Application.model_validate(row).job_title == "Synthetic analyst"
        with pytest.raises(HTTPException) as denied:
            recruiter_store.application(application["id"], other)
        assert denied.value.status_code == 404
        database.add("company_members", user_id=actor, company_id=other)
        with pytest.raises(HTTPException) as denied:
            recruiter_store.application(application["id"], other)
        assert denied.value.status_code == 404
        database.tables["profiles"].clear()
        rows = recruiter_store.applicants(job["id"], company, None, 20, 0)
        assert rows[0]["id"] == application["id"]
        assert rows[0]["applicant_name"] == "Applicant unavailable"
    with scope.use(scope.Scope(str(uuid4()), "recruiter")):
        with pytest.raises(HTTPException) as denied:
            recruiter_store.applicants(job["id"], company, None, 20, 0)
        assert denied.value.status_code == 404
    rows = jobs.review_jobs(limit=20, offset=0)
    assert Job.model_validate(rows[0]).company_name == "Synthetic Birch"
    database.tables["companies"].clear()
    assert jobs.review_jobs(limit=20, offset=0)[0]["company_name"] == "Company unavailable"


def test_admin_name_models_and_role_guards():
    actor = CurrentUser(id=uuid4(), email=None, role=UserRole.ADMIN, account_status="active", access_token="")
    assert require_role(UserRole.ADMIN)(actor) is actor
    payload = {"id": actor.id, "full_name": "Synthetic Admin", "role": "admin", "account_status": "active",
               "private_text": "excluded", "deletion_requested_at": "2026-11-13T00:00:00Z", "disable_after": "2026-12-13T00:00:00Z"}
    for model in (admin.AdminUser, admin.DeletionRequest):
        row = model.model_validate(payload).model_dump()
        assert row["full_name"] == "Synthetic Admin"
        assert "private_text" not in row
    for role in (UserRole.JOB_SEEKER, UserRole.RECRUITER):
        with pytest.raises(HTTPException) as denied:
            require_role(UserRole.ADMIN)(actor.model_copy(update={"role": role}))
        assert denied.value.status_code == 403
    with pytest.raises(HTTPException) as denied:
        require_role(UserRole.RECRUITER)(actor.model_copy(update={"role": UserRole.JOB_SEEKER}))
    assert denied.value.status_code == 403
