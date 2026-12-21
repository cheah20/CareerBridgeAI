import logging
import smtplib
from email.message import EmailMessage

from app.core.config import get_settings

logger = logging.getLogger(__name__)

KINDS = ("application_received", "status_changed", "interview_arranged")
STATUS_LINES = {
    "under_review": "is now under review",
    "shortlisted": "has been shortlisted",
    "offer": "has an offer waiting for you",
    "hired": "is marked as hired. Congratulations",
}
MODES = {"on_site": "in person", "phone": "by phone", "video": "by video call"}
# Reserved test domains can never receive mail, so sending only causes bounces.
TEST_ENDINGS = (".example", ".test", ".invalid", ".localhost")
TEST_DOMAINS = ("example.com", "example.net", "example.org")


class MailUnavailable(Exception):
    pass


def configured() -> bool:
    return get_settings().mail_provider != ""


def reserved_address(address: str) -> bool:
    domain = "." + address.rsplit("@", 1)[-1].strip().lower().rstrip(".")
    return domain.endswith(TEST_ENDINGS) or domain.endswith(tuple("." + d for d in TEST_DOMAINS))


def render(kind: str, *, name: str, job: str, company: str, status: str | None = None,
           interview: dict | None = None) -> tuple[str, str]:
    # 1. Build shared greeting and link
    link = get_settings().app_url.rstrip("/") or "the CareerBridge app"
    hello = f"Hi {(name or '').strip() or 'there'},"
    close = "\n\nThe CareerBridge team"
    # 2. Build the application received email
    if kind == "application_received":
        return (f"We received your application for {job}",
                f"{hello}\n\nYour application for {job} at {company} has arrived. "
                f"You can follow its progress in CareerBridge: {link}{close}")
    # 3. Gather interview details and place
    if kind == "interview_arranged":
        details = interview or {}
        # Video interviews use the meeting link instead of a place.
        where = details.get("interview_link") if details.get("interview_mode") == "video" else details.get("interview_place")
        note = (details.get("interview_note") or "").strip()
        # 4. Fill the interview invitation text
        return (f"Interview for {job} at {company}",
                f"{hello}\n\n{company} would like to interview you for {job}.\n\n"
                f"When: {details.get('interview_at') or 'to be confirmed'}\n"
                f"How: {MODES.get(details.get('interview_mode'), 'to be confirmed')}\n"
                f"Where: {where or 'see the details in the app'}\n\n"
                + (f"A note from {company}:\n{note}\n\n" if note else "")
                + f"The details are also in CareerBridge: {link}{close}")
    # 5. Handle rejection and status updates
    # Keep the reason out of the email; the app shows kinder advice.
    if status == "rejected":
        return (f"An update on your application for {job}",
                f"{hello}\n\nThank you for applying for {job} at {company}. The team has decided not to move forward "
                f"with your application this time. CareerBridge has a few suggestions for your next application: {link}{close}")
    line = STATUS_LINES.get(status or "", "has changed")
    return (f"An update on your application for {job}",
            f"{hello}\n\nYour application for {job} at {company} {line}. "
            f"Open CareerBridge to see the details: {link}{close}")


def send(address: str, subject: str, body: str) -> None:
    s = get_settings()
    if s.mail_provider == "console":
        # Console mode only logs the send so local tests can check mail.
        logger.info("email_sent count=1")
        return
    if s.mail_provider != "smtp" or not s.mail_smtp_host or not s.mail_from:
        raise MailUnavailable()
    if reserved_address(address):
        logger.info("email_skipped reason=test_domain")
        return
    message = EmailMessage()
    message["From"] = s.mail_from
    message["To"] = address
    message["Subject"] = subject
    message.set_content(body)
    # Give the mail server 20 seconds before giving up.
    with smtplib.SMTP(s.mail_smtp_host, s.mail_smtp_port, timeout=20) as smtp:
        smtp.starttls()
        if s.mail_smtp_user:
            smtp.login(s.mail_smtp_user, s.mail_smtp_password)
        smtp.send_message(message)
