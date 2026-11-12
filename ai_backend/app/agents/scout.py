from datetime import date
from decimal import Decimal, ROUND_HALF_UP
from uuid import uuid4

from app.db import supabase as db


def match(job: dict, profile: dict, applied: bool, today: date) -> dict:
    required = {value.strip(" ").lower() for value in job.get("required_skills") or [] if value is not None and value.strip(" ")}
    owned = {value.strip(" ").lower() for value in profile.get("skills") or [] if value is not None and value.strip(" ")}
    shared = sorted(required & owned)
    missing = sorted(required - owned)
    coverage = float((Decimal(100 * len(shared)) / len(required)).quantize(
        Decimal("0.01"), rounding=ROUND_HALF_UP)) if required else 0
    locations = {value.strip(" ").lower() if value is not None else None
                 for value in profile.get("preferred_locations") or []}
    deadline = job.get("application_deadline")
    suggested = (job.get("status") == "published" and not applied
                 and (not deadline or date.fromisoformat(deadline) >= today)
                 and bool(shared) and 100 * len(shared) >= 40 * len(required)
                 and (not locations or job.get("work_mode") == "remote"
                      or (job.get("location") is not None and job["location"].strip(" ").lower() in locations)))
    return {"suggested": suggested, "shared_skills": shared, "missing_skills": missing, "coverage": coverage,
            "receipt": {"marker": "Prepared automatically", "rule_version": 1}}


def run(task: dict, chat=None) -> dict:
    source = db.rpc("scout_task_source", task=task["id"], token=task["claim_token"], actor=task["owner_id"])
    return match(source["job"], source["profile"], source["applied"], date.fromisoformat(source["today"]))


def enqueue() -> int:
    events = db.select("domain_events", select="entity_id", type="eq.job_published", processed_at="is.null",
                       order="occurred_at,id", limit="3")
    count = 0
    for event in events:
        result = db.rpc("enqueue_job_scout", job=event["entity_id"], batch_size=100, after_user=None)
        count += result["enqueued"]
    return count


def deliver(tick: str | None = None) -> int:
    tick = tick or str(uuid4())
    rows = db.select("helper_notice_items", select="owner_id", state="eq.pending", order="owner_id,task_id", limit="100")
    return sum(bool(db.rpc("publish_helper_notice", actor=owner, tick=tick))
               for owner in sorted({row["owner_id"] for row in rows}))
