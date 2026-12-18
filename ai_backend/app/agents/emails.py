import logging
import smtplib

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
