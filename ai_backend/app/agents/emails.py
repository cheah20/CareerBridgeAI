import logging
import smtplib

from app.core.config import get_settings
from app.db import supabase as db
from app.services import mail

logger = logging.getLogger(__name__)
BATCH = 20


def deliver() -> dict:
    counts = {"sent": 0, "failed": 0}
    if not mail.configured():
        return counts
    for row in db.rpc("claim_application_emails", batch=BATCH):
        subject, body = row["subject"], row["body"]
        if not subject or not body:
            # Receipts are rendered at send time, while approved emails keep their exact text.
            subject, body = mail.render(row["kind"], name=row["name"], job=row["job"], company=row["company"],
                                        status=row["status"], interview=row)
        outcome = "sent"
        try:
            mail.send(row["address"], subject, body)
        except (mail.MailUnavailable, smtplib.SMTPException, OSError):
            logger.warning("email_failed count=1")
            outcome = "failed"
        db.rpc("finish_application_email", email=row["id"], outcome=outcome)
        counts[outcome] += 1
    return counts


def admin_addresses() -> list[str]:
    rows = db.select("profiles", role="eq.admin", account_status="eq.active", admin_state="eq.active",
                     select="email,notification_email")
    return sorted({(r.get("notification_email") or r.get("email") or "").strip().lower() for r in rows} - {""})


def bug_alert(report: dict) -> int:
    if not mail.configured():
        return 0
    severity = report.get("severity", "low")
    title = report.get("subject") or "New bug report"
    lines = [f"Severity: {severity}", f"Subject: {title}", "", (report.get("description") or "")[:1000]]
    if get_settings().app_url:
        lines += ["", "Open it here: " + get_settings().app_url.rstrip("/") + "/admin/bug-reports"]
    try:
        addresses = admin_addresses()
    except (db.StoreUnavailable, db.Refused):
        logger.warning("bug_alert_failed reason=admins")
        return 0
    sent = 0
    for address in addresses:
        try:
            mail.send(address, f"[CareerBridge] {severity.capitalize()} bug report: {title}"[:160], "\n".join(lines))
            sent += 1
        except (mail.MailUnavailable, smtplib.SMTPException, OSError):
            logger.warning("bug_alert_failed count=1")
    return sent
