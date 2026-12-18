import logging
import threading
from datetime import UTC, datetime

from app.agents import drafts, practice, scout
from app.core import scope
from app.db import seeker_store
from app.db import supabase as db

logger = logging.getLogger(__name__)
_one_at_a_time = threading.Lock()
BATCH = 3
# Counts of the latest tick for the admin brain. They reset on restart.
last_tick: dict | None = None


def _practice(task: dict, chat=None):
    mission = seeker_store.get_mission(task["mission_id"])
    return practice.build(mission, task["attempts"], chat=chat) if mission else None


_HANDLERS = {"practice": _practice, "scout": scout.run, "draft": drafts.run}


def run_due(chat=None) -> dict:
    counts = {"claimed": 0, "done": 0, "retry": 0}
    if not _one_at_a_time.acquire(blocking=False):
        return counts
    try:
        # 1. Find pending tasks and expired claims
        now = datetime.now(UTC).isoformat()
        due = db.select("agent_tasks", select="id", state="eq.pending", action="in.(practice,scout,draft)",
                        next_at=f"lte.{now}", order="next_at,id", limit=str(BATCH))
        due += db.select("agent_tasks", select="id", state="eq.running", action="in.(practice,scout,draft)", claim_expiry=f"lte.{now}",
                         order="claim_expiry,id", limit=str(BATCH))
        for row in due[:BATCH]:
            # 2. Claim the task in the database
            claimed = db.rpc("claim_agent_task", task=row["id"])
            if not claimed:
                continue
            task = claimed[0]
            counts["claimed"] += 1
            error = "unavailable"
            try:
                # 3. Run the handler as the task owner
                with scope.use(scope.Scope(task["owner_id"], "job_seeker")):
                    pack = _HANDLERS[task["action"]](task, chat=chat)
                if pack is not None:
                    if db.rpc("complete_agent_task", task=task["id"], token=task["claim_token"], result=pack):
                        counts["done"] += 1
                    continue
                error = "stale_source"
            except db.Refused as exc:
                # 4. Turn a refusal into a retry reason
                errors = {"stale_mission": "stale_source", "inactive_seeker": "inactive_owner",
                          "invalid_output": "invalid_output", "invalid_practice": "invalid_output", "stale_source": "stale_source"}
                if exc.code not in errors:
                    raise
                error = errors[exc.code]
            # 5. Put the task back for another try
            if db.rpc("retry_agent_task", task=task["id"], token=task["claim_token"], error_code=error):
                counts["retry"] += 1
        return counts
    finally:
        _one_at_a_time.release()


def kick() -> None:
    # Start a pass without making the caller wait.
    def work() -> None:
        try:
            run_due()
        except Exception:  # noqa: BLE001  the next kick or tick tries again
            logger.warning("background pass failed", exc_info=False)

    threading.Thread(target=work, name="agent-worker", daemon=True).start()


def run_tick() -> dict:
    from app.agents import admin_patrol, auto_reports, emails, helper_digest, jooble

    global last_tick
    # 1. Run the database upkeep
    started = datetime.now(UTC)
    maintenance = db.rpc("admin_maintenance")
    # 2. Queue and run the helper tasks
    enqueued = scout.enqueue()
    drafts_queued = db.rpc("enqueue_helper_drafts", batch_size=100)
    tasks = run_due()
    # 3. Prepare digests and send notices
    digest_counts = helper_digest.prepare()
    helper_notices = scout.deliver()
    notifications = db.rpc("deliver_recruiter_notifications")
    # 4. Run the other helpers and collect counts
    result = {"tasks": tasks, "scout": {"enqueued": enqueued, "notices": helper_notices, "drafts": drafts_queued},
              "reports": auto_reports.run(), "maintenance": maintenance, "notifications": notifications,
              "emails": emails.deliver(), "helper_digest": {**digest_counts, **helper_digest.deliver()},
              "patrol": admin_patrol.run(), "outside_jobs": jooble.run()}
    last_tick = {"at": started.isoformat(), "ms": round((datetime.now(UTC) - started).total_seconds() * 1000),
                 "result": {key: value for key, value in result.items() if key != "patrol"}}
    return result
