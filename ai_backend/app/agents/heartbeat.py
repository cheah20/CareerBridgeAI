import threading
from datetime import UTC, datetime

from app.agents import events, store

# Manual and timed ticks share this lock, so two cycles never overlap.
_cycle = threading.Lock()
# Start and stop take this lock, so two clicks never make two timers.
_life = threading.Lock()
_stop = threading.Event()
_thread: threading.Thread | None = None
_status = {"on": False, "interval": 0, "last_start": None, "last_ok": None, "last_error": None, "cycles": 0,
           "skipped_overlap": 0, "last_counts": None}


def _patrol(now: datetime) -> dict | None:
    # Skip the patrol until its module is installed.
    try:
        from app.agents import patrol
    except ImportError:
        return None
    return patrol.run(now)


def tick(now: datetime | None = None, expire: bool = False, wait: bool = False) -> dict | None:
    now = now or datetime.now(UTC)
    if not _cycle.acquire(blocking=wait):
        _status["skipped_overlap"] += 1
        return None
    try:
        _status["last_start"] = datetime.now(UTC).isoformat(timespec="seconds")
        counts = {"emitted": events.due_steps(now.date()), **events.process(now, expire=expire)}
        # A simulated day moves events only. The patrol keeps the real clock.
        found = _patrol(datetime.now(UTC))
        counts["patrol"] = bool(found)
        _status.update(last_ok=datetime.now(UTC).isoformat(timespec="seconds"), last_error=None, last_counts=counts)
        _status["cycles"] += 1
        return counts
    except Exception as exc:  # noqa: BLE001  a bad cycle is shown, the timer keeps going
        _status["last_error"] = type(exc).__name__
        raise
    finally:
        _cycle.release()


def _loop(interval: float, stopped: threading.Event) -> None:
    while not stopped.wait(interval):
        try:
            tick()
        except Exception:  # noqa: BLE001  already recorded in the status
            pass


def start(interval: float) -> None:
    global _thread, _stop
    if interval <= 0:
        return
    with _life:
        if _thread and _thread.is_alive() and not _stop.is_set():
            return
        # A stopping timer keeps its own event, so the new one can start at once.
        _stop = threading.Event()
        _status.update(on=True, interval=interval)
        _thread = threading.Thread(target=_loop, args=(interval, _stop), name="brain-heartbeat", daemon=True)
        _thread.start()


def stop() -> None:
    with _life:
        _stop.set()
        _status["on"] = False


def status() -> dict:
    return dict(_status)


def record_switch(on):
    with store.locked(events._LOCK_ID, events.EVENTS_DIR):
        data = events._load()
        changes = data.setdefault("heartbeat_changes", [])
        changes.append({"on": on, "at": datetime.now(UTC).isoformat()})
        data["heartbeat_changes"] = changes[-100:]
        events._save(data)
