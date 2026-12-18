import json
from datetime import UTC, datetime, timedelta

from app.agents import events, patrol_store, store

_LOCK_ID = "d" * 32


def timestamp(value):
    return datetime.fromisoformat(value).astimezone(UTC)


def cursors():
    path = events.EVENTS_DIR / "digest-read.json"
    return json.loads(path.read_text(encoding="utf-8")) if path.exists() else {}


def mark_read(viewer):
    with store.locked(_LOCK_ID, events.EVENTS_DIR):
        rows = cursors()
        rows[viewer] = datetime.now(UTC).isoformat()
        store._write(events.EVENTS_DIR / "digest-read.json", rows)
    return {"read_at": rows[viewer]}


def get(viewer, owner, now=None):
    # 1. Pick the time window
    now = now or datetime.now(UTC)
    cursor = cursors().get(viewer)
    since = timestamp(cursor) if cursor else now - timedelta(days=7)
    rows = []

    def add(kind, sentence, at, target_type=None, target_id=None):
        if at and since < timestamp(at) <= now:
            target = {"type": target_type, "id": target_id} if target_id else None
            rows.append({"type": kind, "sentence": sentence, "at": at, "target": target})

    # 2. Turn domain events into items
    data = events._load()
    for event in data["domain_events"]:
        if event["type"] == "job.published":
            if viewer == "admin" and event.get("prep", {}).get("state") == "done":
                add("jobs_checked", "Jobs checked for alerts.", event["prep"].get("finished_at"))
            continue
        if viewer == "seeker" and event["user_id"] != owner:
            continue
        kind = event["type"]
        if kind not in {"mission.created", "application.created"}:
            continue
        mission = kind == "mission.created"
        target_type = "mission" if mission else "run"
        target_id = event["entity_id"] if mission else event.get("run_id")
        if mission and viewer == "seeker":
            add("plan_saved", "Your plan was saved.", event["occurred_at"], target_type, target_id)
        prep = event.get("prep", {})
        if prep.get("state") == "failed" and viewer == "admin":
            add("preparation_failed", "A preparation could not finish.", prep.get("finished_at"), target_type, target_id)
        if mission:
            saved = store.get_mission(target_id)
            pack = (saved or {}).get("practice", {})
            if pack.get("state") == "ready":
                add("practice_ready", "A practice pack is ready.",
                    (pack.get("receipt") or {}).get("finished_at"), target_type, target_id)
        else:
            run = store.get_run(target_id)
            if (run or {}).get("context", {}).get("report"):
                sentence = ("Your application was received and is with the recruiter." if viewer == "seeker"
                            else "An evidence report was prepared.")
                add("report_ready", sentence, (run.get("receipt") or {}).get("finished_at"),
                    "application" if viewer == "seeker" else "run", event["id"] if viewer == "seeker" else target_id)
    # 3. Add notifications or admin findings
    if viewer == "seeker":
        for notification in data["notifications"]:
            if notification["user_id"] == owner and notification["kind"] == "job.published":
                add("job_alert", notification["body"], notification["created_at"],
                    "job", notification["link"].rsplit("/", 1)[-1])
            if notification["user_id"] == owner and notification["kind"] == "mission.step_due":
                add("coach_notification", "A coach reminder was created for a due step.", notification["created_at"],
                    "run", notification.get("run_id"))
    else:
        for record in patrol_store.records():
            for n, _ in enumerate(record["findings"], 1):
                add("patrol_finding", "A patrol finding was recorded.", record["receipt"]["finished_at"],
                    "finding", f"{record['id']}:{n}")
        for change in data.get("heartbeat_changes", []):
            on = change["on"]
            add("heartbeat_on" if on else "heartbeat_off",
                "Automatic checks were turned on." if on else "Automatic checks were turned off.", change["at"])
    # 4. Sort and group repeated items
    rows.sort(key=lambda row: timestamp(row["at"]), reverse=True)
    groups = {}
    for row in rows:
        key = (row["type"], row["sentence"]) if row["type"] == "job_alert" else row["type"]
        if key not in groups:
            groups[key] = dict(row, count=0, targets=[])
        group = groups[key]
        group["count"] += 1
        if row["target"] and row["target"] not in group["targets"]:
            group["targets"].append(row["target"])
    return {"items": list(groups.values())[:20], "from": since.isoformat(), "to": now.isoformat(),
            "window": "Since your last visit" if cursor else "The last 7 days",
            "notice": "Older items may have been cleaned up.", "marker": "Prepared automatically",
            "empty": "Nothing new since your last visit."}
