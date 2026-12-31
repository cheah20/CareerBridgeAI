from uuid import uuid4

import pytest
from fastapi import BackgroundTasks, HTTPException

from app.agents import emails
from app.api import jobs
from app.db import supabase as db
from app.schemas.jobs import RecruiterJob
from app.services import mail

JOB = {"id": str(uuid4()), "company_id": str(uuid4()), "title": "Sales Assistant", "description": "Sell our products.",
       "location": "Melaka", "work_type": "full_time", "work_mode": "on_site", "experience_level": "entry",
       "required_skills": [], "vacancy_count": 1, "status": "published", "currency": "MYR", "companies": {"name": "Demo Co"}}
SCAM = JOB | {"id": str(uuid4()), "title": "Easy Online Job",
              "description": "Earn RM5000 a week from home, no experience needed. You must pay a registration fee first."}


@pytest.fixture(autouse=True)
def actor(monkeypatch):
    monkeypatch.setattr(jobs.store, "uid", lambda: "actor-1")


def refuse(code):
    def rpc(name, **kw):
        raise db.Refused(code)
    return rpc


def test_report_sends_reason_and_maps_refusals(monkeypatch):
    calls = []
    monkeypatch.setattr(db, "rpc", lambda name, **kw: calls.append((name, kw)) or {"id": "r1", "reason": kw["reason"], "status": "open"})
    out = jobs.report_job(uuid4(), jobs.JobReport(reason="asks_for_money", note="  wants RM50  "))
    assert out == {"id": "r1", "reason": "asks_for_money", "status": "open"}
    assert calls[0][0] == "report_job" and calls[0][1]["note"] == "wants RM50"
    for code, status in (("already_reported", 409), ("job_missing", 404)):
        monkeypatch.setattr(db, "rpc", refuse(code))
        with pytest.raises(HTTPException) as err:
            jobs.report_job(uuid4(), jobs.JobReport(reason="other"))
        assert err.value.status_code == status
    with pytest.raises(ValueError):
        jobs.JobReport(reason="i_dislike_it")


def test_risk_puts_fee_scams_first():
    assert jobs.job_risk(JOB)[0] == "low"
    risk, signals = jobs.job_risk(SCAM)
    assert risk == "high" and any("fee" in s for s in signals)
    assert jobs.job_risk(JOB | {"description": "Young female staff only."})[0] == "medium"


def test_admin_list_groups_reports_by_job_and_sorts_by_risk(monkeypatch):
    reports = [{"id": "a", "job_id": JOB["id"], "reason": "wrong_details", "note": "", "created_at": "2026-12-31T03:00:00Z"},
               {"id": "b", "job_id": JOB["id"], "reason": "wrong_details", "note": "Salary is wrong", "created_at": "2026-12-31T02:00:00Z"},
               {"id": "c", "job_id": SCAM["id"], "reason": "asks_for_money", "note": "", "created_at": "2026-12-30T01:00:00Z"}]

    def select(table, **params):
        if table == "job_reports":
            assert params["status"] == "eq.open"
            return reports
        assert params["status"] == "eq.published"
        return [JOB, SCAM]

    monkeypatch.setattr(db, "select", select)
    rows = jobs.job_reports()
    assert [r["id"] for r in rows] == [SCAM["id"], JOB["id"]]
    assert rows[1]["report_count"] == 2 and rows[1]["reasons"] == {"wrong_details": 2}
    assert rows[1]["notes"] == ["Salary is wrong"] and rows[1]["company_name"] == "Demo Co"
    monkeypatch.setattr(db, "select", lambda table, **p: [])
    assert jobs.job_reports() == []


def test_take_down_emails_the_company_and_maps_refusals(monkeypatch):
    calls = []
    down = JOB | {"status": "rejected", "review_note": "Asks for a fee first."}
    monkeypatch.setattr(db, "rpc", lambda name, **kw: calls.append((name, kw)) or down)
    tasks = BackgroundTasks()
    assert jobs.take_down(uuid4(), jobs.AdminNote(note="Asks for a fee first."), tasks) == down
    assert calls[0][0] == "take_down_job" and tasks.tasks[0].func is emails.job_taken_down_alert
    for code, status in (("review_note_required", 422), ("invalid_job_state", 409)):
        monkeypatch.setattr(db, "rpc", refuse(code))
        with pytest.raises(HTTPException) as err:
            jobs.restore(uuid4(), jobs.AdminNote(note="Checked and fine now."))
        assert err.value.status_code == status
    with pytest.raises(ValueError):
        jobs.AdminNote(note="short")


def test_recruiter_sees_note_only_for_a_take_down():
    base = JOB | {"status": "rejected", "review_note": "internal review note"}
    assert RecruiterJob.model_validate(base).take_down_note is None
    down = RecruiterJob.model_validate(base | {"taken_down_at": "2026-12-31T03:00:00Z"})
    assert down.take_down_note == "internal review note"


def test_take_down_alert_mails_each_member(monkeypatch):
    sent = []
    monkeypatch.setattr(mail, "configured", lambda: True)
    monkeypatch.setattr(db, "select", lambda table, **p: [{"profiles": {"email": "hr@example.test"}},
                                                          {"profiles": {"email": "hr@example.test"}}, {"profiles": None}])
    monkeypatch.setattr(mail, "send", lambda a, s, b: sent.append((a, s, b)))
    assert emails.job_taken_down_alert(JOB | {"review_note": "Asks for a fee first."}) == 1
    assert "Sales Assistant" in sent[0][1] and "Asks for a fee first." in sent[0][2]
