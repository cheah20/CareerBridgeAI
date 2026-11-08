import json
import uuid
from datetime import UTC, date, datetime

from app.agents import coach, recruitment, store
from app.services import logbook
from app.ml.catalog import DATA_DIR

EVENTS_DIR = DATA_DIR / "agents"
_LOCK_ID = uuid.uuid5(uuid.NAMESPACE_URL, "initiative-engine").hex


def _load() -> dict:
    path = EVENTS_DIR / "events.json"
    if path.exists():
        return json.loads(path.read_text(encoding="utf-8"))
    return {"domain_events": [], "agent_actions": [], "user_agent_settings": {}, "notifications": []}


def _save(data: dict) -> None:
    # keep notifications and action keys in the same write
    store._write(EVENTS_DIR / "events.json", data)


def settings(user_id: str) -> dict:
    return _load()["user_agent_settings"].get(user_id, {
        "user_id": user_id, "coach_on": False, "job_alerts": False, "daily_alert_limit": 3})


def save_settings(user_id: str, coach_on: bool | None = None, job_alerts: bool | None = None,
                  daily_alert_limit: int | None = None) -> dict:
    if daily_alert_limit is not None and not 0 <= daily_alert_limit <= 20:
        raise ValueError("Daily alert limit must be between 0 and 20.")
    with store.locked(_LOCK_ID, EVENTS_DIR):
        data = _load()
        row = settings(user_id)
        for key, value in (("coach_on", coach_on), ("job_alerts", job_alerts), ("daily_alert_limit", daily_alert_limit)):
            if value is not None:
                row[key] = value
        row["updated_at"] = store.now()
        data["user_agent_settings"][user_id] = row
        _save(data)
    return row


def notifications(user_id: str) -> list[dict]:
    return sorted((n for n in _load()["notifications"] if n["user_id"] == user_id),
                  key=lambda n: n["created_at"], reverse=True)


def due_steps(today: date) -> int:
    emitted = 0
    with store.locked(_LOCK_ID, EVENTS_DIR):
        data = _load()
        known = {e["id"] for e in data["domain_events"]}
        for path in sorted(store.MISSIONS_DIR.glob("*.json")):
            mission = json.loads(path.read_text(encoding="utf-8"))
            for step in mission["steps"]:
                if step["status"] != "todo" or not step.get("due") or date.fromisoformat(step["due"]) > today:
                    continue
                step_id = step.get("id") or uuid.uuid5(uuid.NAMESPACE_URL, f"{mission['id']}:{step['n']}").hex
                event_id = uuid.uuid5(uuid.NAMESPACE_URL, f"mission.step_due:{step_id}").hex
                if event_id in known:
                    continue
                data["domain_events"].append({
                    "id": event_id, "type": "mission.step_due", "entity_id": step_id,
                    "user_id": mission["owner_id"], "payload": {"mission_id": mission["id"], "task": step["task"], "step_n": step["n"]},
                    "occurred_at": store.now(), "processed_at": None})
                known.add(event_id)
                emitted += 1
        _save(data)
    return emitted


def process(now: datetime, chat=None, expire: bool = True) -> dict:
    now = now.astimezone(UTC)
    stamp = now.isoformat(timespec="seconds")
    counts = {"processed": 0, "notified": 0, "skipped": {"off": 0, "duplicate": 0, "daily_limit": 0}, "expired": 0}
    with store.locked(_LOCK_ID, EVENTS_DIR):
        data = _load()
        for event in data["domain_events"]:
            if event["processed_at"] is not None:
                continue
            user_id = event["user_id"]
            prefs = data["user_agent_settings"].get(user_id, {})
            key = {"event_id": event["id"], "user_id": user_id, "action": "notify"}
            taken = sum(n["user_id"] == user_id and datetime.fromisoformat(n["created_at"]).astimezone(UTC).date() == now.date()
                        for n in data["notifications"])
            reason = None
            if not prefs.get("coach_on", False):
                reason = "off"
            elif key in data["agent_actions"]:
                reason = "duplicate"
            elif taken >= prefs.get("daily_alert_limit", 3):
                reason = "daily_limit"
            if reason:
                counts["skipped"][reason] += 1
            else:
                run = coach.check_in(event)
                # a mission removed since the event still gets a plain reminder
                run_id = run["id"] if run else None
                event["run_id"] = run_id
                data["notifications"].append({
                    "id": uuid.uuid4().hex, "user_id": user_id, "kind": event["type"], "title": "Mission step due",
                    "body": f"Your step '{event['payload']['task']}' is due today. How did it go?",
                    "link": f"/testing/agents/runs/{run_id}" if run_id else f"/missions/{event['payload']['mission_id']}",
                    "run_id": run_id, "read_at": None, "created_at": stamp})
                data["agent_actions"].append(key)
                counts["notified"] += 1
            event["processed_at"] = stamp
            counts["processed"] += 1
        _save(data)
    # expiry can call the model and race a candidate reply, so the heartbeat leaves it manual
    if not expire:
        return counts
    for path in sorted(store.RUNS_DIR.glob("*.json")):
        with store.locked(path.stem):
            run = store.get_run(path.stem)
            if run is None or run["agent"] != "recruitment" or run["checkpoint"]["waiting_for"] != "candidate":
                continue
            recruitment.expire(run, now, **({"chat": chat} if chat is not None else {}))
            if run["context"].get("candidate_reply", {}).get("expired"):
                counts["expired"] += 1
    return counts


def apply(entry_id: str, job: dict, owner: str, **kw) -> dict:
    if logbook.get_entry(entry_id) is None:
        raise KeyError(entry_id)
    job_key = job["title"].strip().casefold()
    event_id = uuid.uuid5(uuid.NAMESPACE_URL, f"application.created:{owner}:{entry_id}:{job_key}").hex
    with store.locked(_LOCK_ID, EVENTS_DIR):
        data = _load()
        event = next((e for e in data["domain_events"] if e["id"] == event_id), None)
        if event:
            return {"event": event, "started": False, "run": store.get_run(event["run_id"])}
        event = {"id": event_id, "type": "application.created", "entity_id": entry_id,
                 "user_id": owner, "payload": {"entry_id": entry_id}, "occurred_at": store.now(),
                 "processed_at": None}
        # reserve the run before the model can fail
        run = recruitment.start(entry_id, job, owner, event=event, prepare=True)
        event["payload"].update(job_title=run["context"]["job"]["title"],
                                skills=run["context"]["job"]["skills"])
        event.update(run_id=run["id"], processed_at=store.now())
        data["domain_events"].append(event)
        data["agent_actions"].append({"event_id": event_id, "user_id": owner, "action": "start_recruitment"})
        _save(data)
        run = recruitment.orchestrator.advance(run, recruitment.RECRUIT_TOOLS, recruitment.SYSTEM, **kw)
        return {"event": event, "started": True, "run": run}
