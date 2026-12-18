import hashlib
import json
import uuid
from datetime import UTC, date, datetime, timedelta

from app.agents import coach, practice, recruitment, store
from app.core import scope
from app.agents.recruit_tools import _skills, strict_aliases
from app.services import logbook
from app.ml.catalog import DATA_DIR

EVENTS_DIR = DATA_DIR / "agents"
_LOCK_ID = uuid.uuid5(uuid.NAMESPACE_URL, "initiative-engine").hex


def _load() -> dict:
    if scope.current():
        raise RuntimeError("signed-in events must use the database")
    path = EVENTS_DIR / "events.json"
    if path.exists():
        return json.loads(path.read_text(encoding="utf-8"))
    return {"domain_events": [], "agent_actions": [], "user_agent_settings": {}, "notifications": []}


def _save(data: dict) -> None:
    if scope.current():
        raise RuntimeError("signed-in events must use the database")
    # Write notices and action keys together so they never drift apart.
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
        # 1. Walk every saved mission
        for path in sorted(store.MISSIONS_DIR.glob("*.json")):
            mission = json.loads(path.read_text(encoding="utf-8"))
            for step in mission["steps"]:
                # 2. Skip steps that are done or not due yet
                if step["status"] != "todo" or not step.get("due") or date.fromisoformat(step["due"]) > today:
                    continue
                # 3. Build a stable id for the step
                step_id = step.get("id") or uuid.uuid5(uuid.NAMESPACE_URL, f"{mission['id']}:{step['n']}").hex
                # Same step gives the same event id, so a repeat tick adds nothing.
                event_id = uuid.uuid5(uuid.NAMESPACE_URL, f"mission.step_due:{step_id}").hex
                if event_id in known:
                    continue
                # 4. Save the new due event
                data["domain_events"].append({
                    "id": event_id, "type": "mission.step_due", "entity_id": step_id,
                    "user_id": mission["owner_id"], "payload": {"mission_id": mission["id"], "task": step["task"], "step_n": step["n"]},
                    "occurred_at": store.now(), "processed_at": None})
                known.add(event_id)
                emitted += 1
        _save(data)
    return emitted


def _notifications_today(data: dict, user_id: str, today: date) -> int:
    return sum(n["user_id"] == user_id and datetime.fromisoformat(n["created_at"]).astimezone(UTC).date() == today
               for n in data["notifications"])


def process(now: datetime, chat=None, expire: bool = True) -> dict:
    now = now.astimezone(UTC)
    stamp = now.isoformat(timespec="seconds")
    counts = {"processed": 0, "notified": 0, "skipped": {"off": 0, "duplicate": 0, "daily_limit": 0}, "expired": 0}
    with store.locked(_LOCK_ID, EVENTS_DIR):
        data = _load()
        # 1. Go through events not yet handled
        for event in data["domain_events"]:
            if event["processed_at"] is not None:
                continue
            user_id = event["user_id"]
            prefs = data["user_agent_settings"].get(user_id, {})
            key = {"event_id": event["id"], "user_id": user_id, "action": "notify"}
            taken = _notifications_today(data, user_id, now.date())
            # 2. Skip if off, repeated or over the daily limit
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
                # 3. Ask the coach and save a notice
                run = coach.check_in(event)
                # A mission deleted after the event still gets a plain reminder.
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
    # 4. Prepare reports that are waiting
    counts["prepared"] = _prepare(now, chat)
    # Expiry can call the model and clash with a reply, so the heartbeat leaves it manual.
    if not expire:
        return counts
    # 5. Expire candidate waits that ran out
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
    if scope.current():
        return recruitment.start(entry_id, job, owner, **kw)
    # 1. Check the saved resume exists
    if logbook.get_entry(entry_id) is None:
        raise KeyError(entry_id)
    # 2. Build an id from owner, resume and job
    job_key = job["title"].strip().casefold()
    event_id = uuid.uuid5(uuid.NAMESPACE_URL, f"application.created:{owner}:{entry_id}:{job_key}").hex
    with store.locked(_LOCK_ID, EVENTS_DIR):
        data = _load()
        # 3. Return the old run if this application exists
        event = next((e for e in data["domain_events"] if e["id"] == event_id), None)
        if event:
            return {"event": event, "started": False, "run": store.get_run(event["run_id"])}
        # 4. Create the event
        event = {"id": event_id, "type": "application.created", "entity_id": entry_id,
                 "user_id": owner, "payload": {"entry_id": entry_id}, "occurred_at": store.now(),
                 "processed_at": None, "version": 1}
        # 5. Reserve the run before the model can fail
        run = recruitment.start(entry_id, job, owner, event=event, prepare=True)
        event["payload"].update(job_title=run["context"]["job"]["title"],
                                skills=run["context"]["job"]["skills"])
        run.update(status="preparing", reply="The evidence report is being prepared.")
        store.save_run(run)
        event.update(run_id=run["id"], processed_at=store.now(),
                     prep={"state": "pending", "tries": 0, "next_at": store.now()})
        # 6. Save the event and the action key
        data["domain_events"].append(event)
        data["agent_actions"].append({"event_id": event_id, "user_id": owner, "action": "start_recruitment"})
        _save(data)
        return {"event": event, "started": True, "run": run}


def mission_created(mission):
    event_id = uuid.uuid5(uuid.NAMESPACE_URL, f"mission.created:{mission['id']}").hex
    with store.locked(_LOCK_ID, EVENTS_DIR):
        data = _load()
        if not any(e["id"] == event_id for e in data["domain_events"]):
            data["domain_events"].append({
                "id": event_id, "type": "mission.created", "entity_id": mission["id"],
                "user_id": mission["owner_id"], "payload": {}, "occurred_at": store.now(),
                "processed_at": store.now(), "version": 1,
                "prep": {"state": "pending", "tries": 0, "next_at": store.now()}})
            _save(data)


def _work(event, chat):
    if event["type"] == "job.published":
        return _job_alerts(event)
    if event["type"] == "mission.created":
        with store.locked(event["entity_id"], store.MISSIONS_DIR):
            mission = store.get_mission(event["entity_id"])
            return bool(mission.get("practice")) or practice.prepare(mission, event, chat=chat)
    with store.locked(event["run_id"]):
        run = store.get_run(event["run_id"])
        if not run.get("context", {}).get("report"):
            run = recruitment.prepare(run, event, **({"chat": chat} if chat is not None else {}))
        return run["status"] != "preparing"


def _failed(event):
    if event["type"] == "job.published":
        return
    if event["type"] == "mission.created":
        with store.locked(event["entity_id"], store.MISSIONS_DIR):
            mission = store.get_mission(event["entity_id"])
            mission["practice"] = {"state": "could not prepare", "skills": [], "receipt": None}
            store.save_mission(mission)
        return
    with store.locked(event["run_id"]):
        run = store.get_run(event["run_id"])
        run.update(status="failed", reply="The evidence report could not be prepared. An admin can look at this run.")
        store.save_run(run)


GIVE_UP_AFTER = 5


def _prepare(now: datetime, chat=None) -> int:
    with store.locked(_LOCK_ID, EVENTS_DIR):
        data = _load()
        picked = []
        # 1. Pick up to two events that are due
        for event in data["domain_events"]:
            prep = event.get("prep", {})
            if prep.get("state") not in {"pending", "working"} or datetime.fromisoformat(prep["next_at"]) > now:
                continue
            prep.setdefault("started_at", store.now())
            prep.update(state="working", tries=prep["tries"] + 1,
                        next_at=(now + timedelta(minutes=15)).isoformat())
            picked.append(event)
            if len(picked) == 2:
                break
        _save(data)
    error = None
    # 2. Do the work for each picked event
    for event in picked:
        try:
            done = _work(event, chat)
        except Exception as exc:  # noqa: BLE001  the other picked work still runs
            error = error or exc
            # 3. Retry later, or give up after five tries
            # Stopping for good keeps a broken report from looping forever.
            give_up = event["prep"]["tries"] >= GIVE_UP_AFTER
            if give_up:
                # Mark the run or mission first, so a crash leaves the event to be picked again.
                _failed(event)
            with store.locked(_LOCK_ID, EVENTS_DIR):
                data = _load()
                row = next(e for e in data["domain_events"] if e["id"] == event["id"])
                row["prep"].update(state="failed" if give_up else "pending",
                                   finished_at=store.now() if give_up else None,
                                   next_at=(now + timedelta(minutes=1)).isoformat())
                _save(data)
            continue
        # 4. Record the result on the event
        with store.locked(_LOCK_ID, EVENTS_DIR):
            data = _load()
            row = next(e for e in data["domain_events"] if e["id"] == event["id"])
            row["prep"].update(state="done" if done else "pending",
                               finished_at=store.now() if done else None,
                               next_at=(now + timedelta(minutes=1)).isoformat())
            _save(data)
    if error:
        raise error
    return len(picked)


def ready(owner: str) -> list[dict]:
    from app.db import recruiter_store, supabase as db

    if scope.current():
        rows = db.select("agent_runs", owner_id=db.eq(scope.owner()), agent="eq.recruitment", select="id", limit="100")
        return [recruiter_store.public_report(run) for row in rows if (run := recruiter_store.get_run(row["id"]))]
    rows = []
    for event in sorted(_load()["domain_events"], key=lambda e: datetime.fromisoformat(e["occurred_at"])):
        if event["type"] != "application.created" or event["user_id"] != owner:
            continue
        run = store.get_run(event["run_id"])
        if not run:
            continue
        waiting = run["checkpoint"]["waiting_for"]
        state = "ready" if run["context"].get("report") else "preparing"
        if waiting == "candidate":
            state = "waiting for the candidate"
        if waiting == "approval":
            state = "needs your approval"
        if run["status"] == "failed":
            state = "could not prepare"
        if run["context"].get("decision"):
            state = "decided"
        rows.append({"run_id": run["id"], "job_title": run["context"]["job"]["title"],
                     "applied_at": event["occurred_at"], "state": state, "receipt": run.get("receipt"),
                     "skills": run["context"].get("report", {}).get("skills", [])})
    return rows


def publish(title, description, required_skills):
    job = {"title": title.strip(), "description": description.strip(),
           "required_skills": [s.strip() for s in required_skills if s.strip()]}
    job_id = hashlib.sha256(json.dumps(job, sort_keys=True).encode()).hexdigest()[:32]
    with store.locked(_LOCK_ID, EVENTS_DIR):
        data = _load()
        if not any(e["id"] == job_id for e in data["domain_events"]):
            data["domain_events"].append({
                "id": job_id, "type": "job.published", "entity_id": job_id, "user_id": None,
                "payload": job, "occurred_at": store.now(), "processed_at": store.now(), "version": 1,
                "prep": {"state": "pending", "tries": 0, "next_at": store.now()}})
            _save(data)
    return {"job_id": job_id, **job}


def latest_profile(user_id):
    latest = None
    for path in sorted(logbook.LOGBOOK_DIR.glob("*.json"), reverse=True):
        try:
            entry = json.loads(path.read_text(encoding="utf-8"))
        except (OSError, UnicodeError, json.JSONDecodeError):
            continue
        if not isinstance(entry, dict):
            continue
        # Older testing entries belong to the single local seeker.
        if entry.get("user_id", "local-tester") == user_id and entry.get("profile") is not None:
            if latest is None or entry.get("created_at", entry["id"]) > latest.get("created_at", latest["id"]):
                latest = entry
    return (latest or {}).get("profile", {})


def _job_alerts(event):
    job = event["payload"]
    # 1. Map the job's skills to catalogue names
    requested = set().union(*(strict_aliases(s) for s in job["required_skills"]))
    required, seen = [], set()
    for name in _skills():
        aliases = strict_aliases(name)
        if aliases & requested and not aliases & seen:
            required.append(name)
            seen |= aliases
    with store.locked(_LOCK_ID, EVENTS_DIR):
        data = _load()
        stamp = store.now()
        # 2. Check each seeker who turned alerts on
        for user_id, prefs in data["user_agent_settings"].items():
            if not prefs.get("job_alerts", False):
                continue
            profile = latest_profile(user_id)
            present = set().union(*(strict_aliases(s) for s in profile.get("skills", [])))
            overlap = [s for s in required if strict_aliases(s) & present]
            # 3. Skip a weak match (under two skills or 60%)
            if len(overlap) < 2 or len(overlap) < 0.6 * len(required):
                continue
            key = {"event_id": event["id"], "user_id": user_id, "action": "job_alert"}
            taken = _notifications_today(data, user_id, datetime.fromisoformat(stamp).astimezone(UTC).date())
            if key in data["agent_actions"] or taken >= prefs.get("daily_alert_limit", 3):
                continue
            # 4. Save the alert with its receipt
            data["notifications"].append({
                "id": uuid.uuid4().hex, "user_id": user_id, "kind": "job.published", "title": job["title"],
                "body": f"A new job fits skills you already have: {', '.join(overlap)}. "
                        f"Take a look at {job['title']} when you like.",
                "link": f"/jobs/{event['entity_id']}", "read_at": None, "created_at": stamp,
                "receipt": {"kind": "automatic", "actor": "Job alerts", "trigger": "new job published",
                            "started_at": event["prep"].get("started_at", stamp), "finished_at": stamp,
                            "checked": {"skills": len(overlap)}, "sources": [
                                {"type": "job", "id": event["entity_id"], "version": 1}],
                            "policy": None, "model_used": False, "next_decision": "You decide whether to look"}})
            data["agent_actions"].append(key)
        _save(data)
    return True
