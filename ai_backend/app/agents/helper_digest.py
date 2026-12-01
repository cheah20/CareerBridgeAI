import smtplib

from app.core.config import get_settings
from app.db import supabase as db
from app.services import mail


def prepare() -> dict:
    return {"digests": db.rpc("prepare_helper_digests", batch_size=100),
            "nudges": db.rpc("prepare_helper_nudges")}


def deliver() -> dict:
    counts = {"sent": 0, "unknown": 0}
    if not mail.configured() or not get_settings().app_url:
        return counts
    rows = db.select("helper_digest_mail", select="digest_id", state="eq.queued", order="digest_id", limit="20")
    for row in rows:
        claimed = db.rpc("claim_helper_digest_mail", digest=row["digest_id"])
        if not claimed:
            continue
        link = get_settings().app_url.rstrip("/") + "/seeker"
        try:
            mail.send(claimed["address"], "Your CareerBridge summary is ready",
                      "Your CareerBridge summary is ready. Open the app and sign in to view it: " + link)
        except (mail.MailUnavailable, smtplib.SMTPException, OSError):
            counts["unknown"] += 1
            continue
        db.rpc("finish_helper_digest_mail", digest=row["digest_id"])
        counts["sent"] += 1
    return counts
