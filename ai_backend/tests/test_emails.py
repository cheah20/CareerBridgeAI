import logging
import smtplib

import pytest

from app.agents import emails
from app.core.config import get_settings
from app.db import supabase as db
from app.services import mail
from tests.test_jobs_api import journey  # noqa: F401  the shared fake database

PRIVATE = {"name": "Aina Example", "job": "Data analyst", "company": "Synthetic Company"}


@pytest.fixture
def configured(monkeypatch):
    monkeypatch.setattr(mail, "configured", lambda: True)


def test_emails_link_to_the_app_and_never_carry_reasons():
    subject, body = mail.render("status_changed", status="rejected", **PRIVATE)
    assert "Data analyst" in subject and "Aina" in body
    for word in ("skills", "experience", "reason", "note"):
        assert word not in body.lower()
    interview = {"interview_at": "2026-12-01T09:00:00Z", "interview_mode": "video", "interview_link": "https://example.test/room"}
    subject, body = mail.render("interview_arranged", interview=interview, **PRIVATE)
    assert "2026-12-01T09:00:00Z" in body and "https://example.test/room" in body
    assert "note" not in body.lower()
    # Interview notes are part of the email the recruiter approves.
    subject, body = mail.render("interview_arranged", interview=interview | {"interview_note": "Bring a laptop"}, **PRIVATE)
    assert "A note from Synthetic Company:\nBring a laptop" in body
    assert "Bring a laptop" not in mail.render("interview_arranged", interview=interview | {"interview_note": "  "}, **PRIVATE)[1]
    subject, body = mail.render("application_received", **PRIVATE)
    assert subject.startswith("We received") and "Synthetic Company" in body
    assert mail.render("status_changed", status="shortlisted", **PRIVATE)[1].count("shortlisted") == 1


def test_delivery_sends_claimed_rows_and_reports_each_outcome(monkeypatch, configured, caplog):
    calls, sent = [], []
    rows = [{"id": "e1", "kind": "application_received", "subject": None, "body": None, "address": "a@example.test",
             "status": "applied", "interview_at": None, "interview_mode": None, "interview_place": None, "interview_link": None, **PRIVATE},
            {"id": "e2", "kind": "status_changed", "subject": "Approved subject", "body": "Approved body", "address": "b@example.test",
             "status": "shortlisted", **PRIVATE}]

    def rpc(name, **args):
        calls.append((name, args))
        return rows if name == "claim_application_emails" else True

    def send(address, subject, body):
        if address == "b@example.test":
            raise smtplib.SMTPException("refused")
        sent.append((address, subject, body))

    monkeypatch.setattr(db, "rpc", rpc)
    monkeypatch.setattr(mail, "send", send)
    with caplog.at_level(logging.WARNING):
        assert emails.deliver() == {"sent": 1, "failed": 1}
    assert sent == [("a@example.test", *mail.render("application_received", **PRIVATE))]
    assert calls[1:] == [("finish_application_email", {"email": "e1", "outcome": "sent"}),
                         ("finish_application_email", {"email": "e2", "outcome": "failed"})]
    assert "b@example.test" not in caplog.text and "Approved body" not in caplog.text


def test_unconfigured_mail_sends_nothing_and_touches_no_storage(monkeypatch):
    monkeypatch.setattr(db, "rpc", lambda *a, **kw: pytest.fail("storage was used"))
    assert get_settings().mail_provider == ""
    assert emails.deliver() == {"sent": 0, "failed": 0}
    with pytest.raises(mail.MailUnavailable):
        mail.send("a@example.test", "s", "b")


def test_console_mail_logs_only_a_count(monkeypatch, caplog):
    monkeypatch.setattr(mail, "get_settings", lambda: type("S", (), {"mail_provider": "console"})())
    with caplog.at_level(logging.INFO):
        mail.send("a@example.test", "Secret subject", "Secret body")
    assert "email_sent count=1" in caplog.text
    assert "a@example.test" not in caplog.text and "Secret" not in caplog.text


def test_recruiter_approves_the_exact_email_once_per_change(journey, configured):  # noqa: F811
    database, call, _, c, _, a, _, _, _ = journey
    path = f"/recruiter/applications/{a}/email?company_id={c}"
    draft = call("GET", path).json()
    assert draft == {"available": True, "history_id": None, "kind": None, "subject": None, "body": None, "sent": False}
    database.tables["application_status_history"].append({"id": 1, "application_id": a, "to_status": "applied", "changed_at": "2026-11-01T00:00:00Z"})
    assert call("GET", path).json()["history_id"] is None
    assert call("PUT", f"/recruiter/applications/{a}/status?company_id={c}", json={"status": "under_review"}).status_code == 200
    draft = call("GET", path).json()
    assert draft["kind"] == "status_changed" and draft["sent"] is False and "under review" in draft["body"]
    assert "Aina" in draft["body"] and "Data analyst" in draft["subject"]
    changed = {**draft, "body": draft["body"] + " and bring your IC"}
    send = {key: changed[key] for key in ("history_id", "subject", "body")}
    assert call("POST", path, json=send).status_code == 409
    assert database.tables["application_emails"] == []
    send["body"] = draft["body"]
    queued = call("POST", path, json=send)
    assert queued.status_code == 200 and queued.json()["kind"] == "status_changed"
    row = database.tables["application_emails"][0]
    assert row["approved_by"] == str(journey[2]["recruiter"]) and row["subject"] == draft["subject"]
    assert call("POST", path, json=send).status_code == 409
    assert call("GET", path).json()["sent"] is True
    assert call("GET", path, "foreign").status_code == 404
    assert call("POST", path, "foreign", json=send).status_code == 404
    assert len(database.tables["application_emails"]) == 1


def test_interview_email_needs_the_saved_details_and_no_server_mail_means_no_send(journey, monkeypatch):  # noqa: F811
    database, call, _, c, _, a, _, _, _ = journey
    path = f"/recruiter/applications/{a}/email?company_id={c}"
    for step in ({"status": "under_review"}, {"status": "shortlisted"}):
        response = call("PUT", f"/recruiter/applications/{a}/status?company_id={c}", json=step)
        assert response.status_code == 200, response.text
    body = {"interview_at": "2026-12-01T10:00:00Z", "interview_mode": "phone"}
    response = call("PUT", f"/recruiter/applications/{a}/interview?company_id={c}", json=body)
    assert response.status_code == 200, response.text
    draft = call("GET", path).json()
    assert draft["available"] is False and draft["kind"] == "interview_arranged" and "by phone" in draft["body"]
    send = {key: draft[key] for key in ("history_id", "subject", "body")}
    assert call("POST", path, json=send).status_code == 503
    assert database.tables["application_emails"] == []
    monkeypatch.setattr(mail, "configured", lambda: True)
    assert call("POST", path, json=send).json()["kind"] == "interview_arranged"


def test_smtp_skips_reserved_test_domains_but_sends_real_ones(monkeypatch, caplog):
    settings = type("S", (), {"mail_provider": "smtp", "mail_smtp_host": "smtp.host", "mail_smtp_port": 587,
                              "mail_from": "team@careerbridge.my", "mail_smtp_user": "", "mail_smtp_password": ""})()
    monkeypatch.setattr(mail, "get_settings", lambda: settings)
    sent = []

    class Server:
        def __init__(self, *a, **kw): pass
        def __enter__(self): return self
        def __exit__(self, *a): return False
        def starttls(self): pass
        def send_message(self, message): sent.append(message["To"])

    monkeypatch.setattr(mail.smtplib, "SMTP", Server)
    fake = ["mariam.ismail@seekermail.example", "a@uni.test", "b@x.invalid", "c@localhost", "d@example.com", "e@mail.example.org", "F@Example.NET."]
    with caplog.at_level(logging.INFO):
        for address in fake:
            mail.send(address, "s", "b")
    assert sent == []
    assert caplog.text.count("email_skipped reason=test_domain") == len(fake)
    assert "seekermail" not in caplog.text
    for address in ["aina@gmail.com", "student@student.utem.edu.my", "hr@examples.com", "x@myexample.com"]:
        mail.send(address, "s", "b")
    assert sent == ["aina@gmail.com", "student@student.utem.edu.my", "hr@examples.com", "x@myexample.com"]


def test_bug_alert_mails_each_active_admin_once(monkeypatch, configured):
    seen, sent = [], []
    admins = [{"email": "a1@example.test", "notification_email": "Team@Example.test"},
              {"email": "team@example.test", "notification_email": None},
              {"email": "a2@example.test", "notification_email": ""}]
    monkeypatch.setattr(db, "select", lambda table, **params: seen.append((table, params)) or admins)
    monkeypatch.setattr(mail, "send", lambda address, subject, body: sent.append((address, subject, body)))
    monkeypatch.setattr(get_settings(), "app_url", "https://app.example.test/")
    report = {"severity": "high", "subject": "Upload stuck", "description": "The resume upload spins forever."}
    assert emails.bug_alert(report) == 2
    assert seen[0][0] == "profiles"
    assert {k: seen[0][1][k] for k in ("role", "account_status", "admin_state")} == {
        "role": "eq.admin", "account_status": "eq.active", "admin_state": "eq.active"}
    assert [a for a, _, _ in sent] == ["a2@example.test", "team@example.test"]
    _, subject, body = sent[0]
    assert subject == "[CareerBridge] High bug report: Upload stuck"
    assert "spins forever" in body and "https://app.example.test/admin/bug-reports" in body


def test_bug_alert_keeps_going_when_one_address_fails(monkeypatch, configured, caplog):
    monkeypatch.setattr(db, "select", lambda table, **params: [{"email": "a@example.test"}, {"email": "b@example.test"}])

    def send(address, subject, body):
        if address.startswith("a"):
            raise smtplib.SMTPException("down")

    monkeypatch.setattr(mail, "send", send)
    with caplog.at_level(logging.WARNING):
        assert emails.bug_alert({"severity": "low", "description": "x"}) == 1
    assert "bug_alert_failed count=1" in caplog.text


def test_bug_alert_is_quiet_without_mail_or_admin_list(monkeypatch):
    monkeypatch.setattr(mail, "configured", lambda: False)
    monkeypatch.setattr(db, "select", lambda *a, **k: pytest.fail("should not look up admins"))
    assert emails.bug_alert({"severity": "low", "description": "x"}) == 0
    monkeypatch.setattr(mail, "configured", lambda: True)

    def broken(*a, **k):
        raise db.StoreUnavailable("profiles")

    monkeypatch.setattr(db, "select", broken)
    assert emails.bug_alert({"severity": "low", "description": "x"}) == 0
