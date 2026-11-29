import threading
import time
from datetime import UTC, datetime

import pytest

from app.agents import events, heartbeat

NOW = datetime(2026, 11, 20, 1, tzinfo=UTC)


@pytest.fixture(autouse=True)
def fake_events(monkeypatch, tmp_path):
    monkeypatch.setattr(events, "EVENTS_DIR", tmp_path / "agents")
    calls = []
    monkeypatch.setattr(events, "due_steps", lambda day: calls.append(("due", day)) or 1)
    monkeypatch.setattr(events, "process", lambda now, expire=True: calls.append(("process", expire)) or {"processed": 0})
    monkeypatch.setattr(heartbeat, "_patrol", lambda now: None)
    heartbeat.stop()
    yield calls
    heartbeat.stop()


def test_a_timed_tick_runs_due_steps_then_events_without_expiry(fake_events):
    counts = heartbeat.tick(NOW)
    assert fake_events == [("due", NOW.date()), ("process", False)]
    assert counts["emitted"] == 1 and counts["patrol"] is False
    assert heartbeat.status()["last_ok"] and heartbeat.status()["last_error"] is None


def test_a_manual_tick_keeps_expiry(fake_events):
    heartbeat.tick(NOW, expire=True, wait=True)
    assert ("process", True) in fake_events


def test_two_cycles_never_overlap(monkeypatch):
    started, release = threading.Event(), threading.Event()

    def slow(now, expire=True):
        started.set()
        release.wait(2)
        return {}
    monkeypatch.setattr(events, "process", slow)
    first = threading.Thread(target=heartbeat.tick, args=(NOW,))
    first.start()
    started.wait(2)
    skipped = heartbeat.status()["skipped_overlap"]
    assert heartbeat.tick(NOW) is None
    assert heartbeat.status()["skipped_overlap"] == skipped + 1
    release.set()
    first.join(2)


def test_a_failed_cycle_is_recorded_and_raised(monkeypatch):
    monkeypatch.setattr(events, "process", lambda now, expire=True: 1 / 0)
    with pytest.raises(ZeroDivisionError):
        heartbeat.tick(NOW)
    assert heartbeat.status()["last_error"] == "ZeroDivisionError"
    # the lock is free again
    monkeypatch.setattr(events, "process", lambda now, expire=True: {})
    assert heartbeat.tick(NOW) is not None


def test_the_timer_keeps_going_after_an_error(monkeypatch):
    seen = []
    monkeypatch.setattr(events, "process", lambda now, expire=True: seen.append(1) or 1 / 0)
    heartbeat.start(0.05)
    # wait for three failing cycles instead of a fixed sleep
    deadline = time.monotonic() + 3
    while len(seen) < 3 and time.monotonic() < deadline:
        time.sleep(0.02)
    heartbeat.stop()
    assert len(seen) >= 3


def test_zero_seconds_starts_nothing():
    heartbeat.start(0)
    assert heartbeat.status()["on"] is False


def _timers():
    return [t for t in threading.enumerate() if t.name == "brain-heartbeat" and t.is_alive()]


def test_many_starts_at_once_make_one_timer():
    gate = threading.Barrier(8)
    workers = [threading.Thread(target=lambda: (gate.wait(), heartbeat.start(5))) for _ in range(8)]
    for w in workers:
        w.start()
    for w in workers:
        w.join(2)
    assert len(_timers()) == 1


def test_stop_then_start_during_a_cycle_keeps_a_timer(monkeypatch):
    inside, release = threading.Event(), threading.Event()

    def slow(now, expire=True):
        inside.set()
        release.wait(2)
        return {}
    monkeypatch.setattr(events, "process", slow)
    heartbeat.start(0.05)
    assert inside.wait(2)
    heartbeat.stop()
    heartbeat.start(0.05)
    release.set()
    time.sleep(0.3)
    assert heartbeat.status()["on"] is True
    assert len(_timers()) >= 1


def test_only_admin_switches_are_recorded_for_the_digest():
    from app.api.agents import heartbeat_switch

    # a server start and stop is not an admin action
    heartbeat.start(3600)
    heartbeat.stop()
    assert "heartbeat_changes" not in events._load()
    for on in (True, True, False, False):
        heartbeat_switch(on)
    changes = events._load()["heartbeat_changes"]
    assert [row["on"] for row in changes] == [True, False]
    assert all(datetime.fromisoformat(row["at"]).tzinfo is not None for row in changes)


def test_a_simulated_day_does_not_move_the_patrol_clock(monkeypatch):
    seen = []
    monkeypatch.setattr(heartbeat, "_patrol", lambda now: seen.append(now))
    heartbeat.tick(datetime(2027, 1, 31, tzinfo=UTC), expire=True, wait=True)
    assert abs((seen[0] - datetime.now(UTC)).total_seconds()) < 60
