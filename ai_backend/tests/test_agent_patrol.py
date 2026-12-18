import json
from datetime import UTC, datetime, timedelta

import pytest

from app.agents import activity, events, store

from tests.agent_helpers import ENTRY, local  # noqa: F401  keeps tests off real data


@pytest.fixture
def patrol_local(tmp_path, monkeypatch):
    from app.agents import patrol, patrol_store
    from app.services import logbook

    monkeypatch.setattr(patrol_store, "PATROL_DIR", tmp_path / "patrol")
    monkeypatch.setattr(logbook, "LOGBOOK_DIR", tmp_path / "logbook")
    return patrol, patrol_store


def test_patrol_quiet_pass_and_waits_are_not_stuck(patrol_local):
    patrol, storage = patrol_local
    now = datetime.now(UTC)
    for status, age in (("paused_for_approval", 20), ("paused_for_user", 20), ("running", 1)):
        row = store.new_run("career_coach", "Aina Example private resume", "tester", {})
        row.update(status=status, updated_at=(now - timedelta(minutes=age)).isoformat())
        store._write(store._path(store.RUNS_DIR, row["id"]), row)
    assert patrol.run(now) is None
    assert storage.records() == []
    assert storage.read("status.json", {})["checked"]["runs"] == 3


def test_patrol_finds_duties_without_private_text_and_dedupes(patrol_local):
    patrol, storage = patrol_local
    now = datetime.now(UTC)
    for status in ("running", "failed", "paused_for_approval", "paused_for_user"):
        row = store.new_run("recruitment", "Aina Example private resume", "tester", {
            "evidence_request": {"due": (now - timedelta(days=1)).isoformat(), "question": "private reply"}})
        row.update(status=status, updated_at=(now - timedelta(days=2)).isoformat())
        row["checkpoint"]["waiting_for"] = "candidate" if status == "paused_for_user" else "approval"
        row["steps"] = [{"tool": "role_guard", "status": "blocked", "result_summary": "private reply"}]
        store._write(store._path(store.RUNS_DIR, row["id"]), row)
    (store.RUNS_DIR / "bad.json").write_text("{")
    record = patrol.run(now)
    assert {f["duty"] for f in record["findings"]} == {"stuck", "failed", "approval", "candidate", "role_guard"}
    assert "Aina" not in json.dumps(record) and "private reply" not in json.dumps(record)
    assert patrol.run(now + timedelta(seconds=30)) is None
    assert record["receipt"]["model_used"] is False
    patrol.run(now + timedelta(days=8))
    assert not (storage.PATROL_DIR / "records" / f"{record['id']}.json").exists()


def test_patrol_counts_only_server_errors_and_data_size(patrol_local, monkeypatch):
    patrol, storage = patrol_local
    now = datetime.now(UTC)
    monkeypatch.setattr(patrol, "SIZE_COUNT", 0)
    store._write(store.MISSIONS_DIR / ("a" * 32 + ".json"), {})
    monkeypatch.setattr(activity, "recent", lambda: [{"status": "refused", "created_at": now.isoformat()}] * 5)
    assert {f["duty"] for f in patrol.run(now)["findings"]} == {"data_size"}
    monkeypatch.setattr(activity, "recent", lambda: [{"status": "failed", "created_at": now.isoformat()}] * 3)
    assert {f["duty"] for f in patrol.run(now)["findings"]} == {"request_errors"}


@pytest.mark.parametrize("state", ["off", "expired", "revoked", "enabled"])
def test_patrol_dispatches_only_current_enabled_rules(patrol_local, state):
    patrol, storage = patrol_local
    now = datetime.now(UTC)
    row = store.new_run("career_coach", "private", "tester", {})
    row.update(updated_at=(now - timedelta(hours=1)).isoformat())
    store._write(store._path(store.RUNS_DIR, row["id"]), row)
    rule = patrol.edit_rule("stale_runs", "stuck")
    assert not rule["enabled"] and rule["version"] == 1
    if state != "off":
        rule = patrol.edit_rule("stale_runs", "stuck", True, ["create_incident"],
                                (now + timedelta(minutes=5)).isoformat(), 1)
        assert rule["version"] == 2
    if state == "revoked":
        assert patrol.revoke("stale_runs")["version"] == 3
    if state == "expired":
        now += timedelta(minutes=6)
    record = patrol.run(now)
    assert bool(record["incidents"]) == (state == "enabled")
    assert store.get_run(row["id"]) == row
    with pytest.raises(ValueError):
        patrol.edit_rule("unsafe", "stuck", allowed_action_ids=["restart"])


def test_parallel_patrols_save_one_record(patrol_local):
    from concurrent.futures import ThreadPoolExecutor

    patrol, storage = patrol_local
    now = datetime.now(UTC)
    row = store.new_run("career_coach", "private", "tester", {})
    row["updated_at"] = (now - timedelta(hours=1)).isoformat()
    store._write(store._path(store.RUNS_DIR, row["id"]), row)
    with ThreadPoolExecutor(max_workers=4) as pool:
        results = list(pool.map(patrol.run, [now] * 4))
    assert sum(result is not None for result in results) == 1
    assert len(storage.records()) == 1


def test_patrol_api_keeps_the_local_guard(patrol_local):
    from fastapi import HTTPException
    from starlette.requests import Request
    from app.api.agents_demo import PatrolRule, patrol_edit_rule, patrol_rules, patrol_revoke_rule, patrol_status, router
    from app.api.testing import local_only

    assert patrol_status()["records"] == []
    assert patrol_edit_rule(PatrolRule(id="stale", scope="stuck"))["enabled"] is False
    assert patrol_rules()["rules"][0]["version"] == 1
    assert patrol_revoke_rule("stale")["version"] == 2
    with pytest.raises(HTTPException):
        patrol_edit_rule(PatrolRule(id="bad", scope="stuck", allowed_action_ids=["contact"]))
    with pytest.raises(HTTPException):
        local_only(Request({"type": "http", "client": ("192.0.2.1", 5000)}))
    for route in router.routes:
        if route.path.startswith("/testing/agents/patrol"):
            assert any(dependency.call is local_only for dependency in route.dependant.dependencies)


def test_patrol_checks_a_few_hundred_runs(patrol_local):
    patrol, storage = patrol_local
    now = datetime.now(UTC)
    for _ in range(300):
        row = store.new_run("career_coach", "fictional", "tester", {})
        store._write(store._path(store.RUNS_DIR, row["id"]), row)
    assert patrol.run(now) is None
    status = storage.read("status.json", {})
    assert status["checked"]["runs"] == 300
    assert status["duration_ms"] < 1000


def test_review_marks_every_finding_done_and_keeps_the_first_time(local):
    from app.agents import patrol, patrol_store
    from app.api.agents_demo import patrol_review, trail

    now = datetime.now(UTC)
    run = store.new_run("career_coach", "fictional", "tester", {})
    run.update(status="failed", updated_at=(now - timedelta(hours=1)).isoformat())
    run["steps"] = [{"n": 1, "tool": "role_guard", "status": "blocked",
                     "result_summary": "blocked", "created_at": now.isoformat()}]
    store._write(store._path(store.RUNS_DIR, run["id"]), run)
    record = patrol.run(now)
    before = [row for row in trail() if row["flow_id"] == record["id"]]
    assert len(before) == 2
    assert all(row["status"] == "waiting" and row["reviewed_at"] is None for row in before)
    reviewed = patrol_review(record["id"])
    assert datetime.fromisoformat(reviewed["reviewed_at"]).tzinfo is not None
    assert reviewed["reviewed_by"] == "simulated_admin"
    assert patrol_review(record["id"]) == reviewed
    saved = patrol_store.read(f"records/{record['id']}.json", {})
    assert saved == reviewed
    assert saved["review_events"] == [{"record_id": record["id"], "event": "reviewed",
                                       "who": "simulated_admin", "at": reviewed["reviewed_at"]}]
    after = [row for row in trail() if row["flow_id"] == record["id"]]
    assert len(after) == len(before)
    assert all(row["status"] == "reviewed" and row["reviewed_at"] == reviewed["reviewed_at"] for row in after)
    assert patrol.run(now + timedelta(seconds=30)) is None
    patrol.run(now + timedelta(days=8))
    assert patrol_store.read(f"records/{record['id']}.json", None) is None


@pytest.mark.parametrize("record_id", ["a" * 32, "../rules", "../../outside", "/tmp/outside", "bad", "A" * 32])
def test_review_rejects_missing_and_path_like_ids(local, record_id):
    from fastapi import HTTPException
    from app.agents import patrol_store
    from app.api.agents_demo import patrol_review

    patrol_store.write("rules.json", {"rules": [], "events": []})
    with pytest.raises(HTTPException) as caught:
        patrol_review(record_id)
    assert caught.value.status_code == 404
    assert patrol_store.read("rules.json", {}) == {"rules": [], "events": []}
    assert patrol_store.records() == []


def _failed_run(summary, tool="language_model", reply=None):
    run = store.new_run("career_coach", "fictional", "tester", {})
    run.update(status="failed", updated_at="2026-11-06T05:50:54+00:00", reply=reply)
    run["steps"] = [{"n": 1, "tool": tool, "status": "failed", "result_summary": summary,
                     "created_at": "2026-11-06T05:50:54+00:00"}]
    return run


@pytest.mark.parametrize(("summary", "tool", "reply", "reason"), [
    ("You have used today's AI requests. They reset tomorrow.", "language_model", None, "daily_limit"),
    ("The AI service is not responding right now.", "language_model", None, "ai_down"),
    ("AI explanations are not configured on this server.", "language_model", None, "not_set_up"),
    ("anything", "language_model", None, "ai_down"),
    ("bad input", "submit_plan", None, "other"),
    ("", "language_model", "This conversation reached its length limit. A person can look at this run.", "too_long"),
])
def test_a_failed_run_gets_a_plain_reason(summary, tool, reply, reason):
    from app.agents import patrol

    assert patrol.why_failed(_failed_run(summary, tool, reply)) == reason


def test_plain_words_for_a_daily_limit_failure():
    from app.agents import patrol

    words = patrol.plain({"duty": "failed", "target_id": "x", "version": 1, "count": 1, "source_type": "run",
                          "agent": "career_coach", "reason": "daily_limit", "at": "2026-11-06T05:50:54+00:00"})
    assert words["title"] == "Career Coach stopped · 6 Nov"
    assert words["summary"] == "Daily AI limit used up"
    assert words["detail"].startswith("On 6 Nov, the Career Coach stopped because")
    assert "Nothing to fix" in words["next"]


def test_every_duty_has_plain_words():
    from app.agents import patrol

    for duty in patrol.DUTIES:
        words = patrol.plain({"duty": duty, "target_id": "runs", "version": 0, "count": 2, "source_type": "directory"})
        assert all(words[key] for key in ("title", "summary", "detail", "next"))
        # Code names like role_guard must not show on screen.
        assert "_" not in words["title"] + words["summary"]


def test_an_old_record_reads_the_run_for_its_reason(local):
    from app.agents import patrol, patrol_store
    from app.api.agents_demo import trail

    run = _failed_run("You have used today's AI requests. They reset tomorrow.")
    store._write(store._path(store.RUNS_DIR, run["id"]), run)
    # Old finding format, saved before agent, time and reason were added.
    finding = {"duty": "failed", "target_id": run["id"], "version": run["version"], "fact": "Run failed.", "count": 1,
               "source_type": "run"}
    receipt = {"finished_at": "2026-11-08T10:40:24+00:00"}
    patrol_store.write("records/" + "b" * 32 + ".json", {"id": "b" * 32, "findings": [finding], "receipt": receipt})
    row = next(r for r in trail() if r["flow_kind"] == "admin_patrol")
    assert row["tool"] == "Career Coach stopped · 6 Nov"
    assert row["result_summary"] == "Daily AI limit used up"
    assert row["status"] == "waiting" and row["plain"]["next"]


def test_a_new_failed_finding_keeps_no_error_text(local):
    from app.agents import patrol

    run = _failed_run("You have used today's AI requests. They reset tomorrow.")
    store._write(store._path(store.RUNS_DIR, run["id"]), run)
    finding = next(f for f in patrol.run(datetime.now(UTC))["findings"] if f["duty"] == "failed")
    assert finding["reason"] == "daily_limit" and finding["agent"] == "career_coach"
    assert "AI requests" not in json.dumps(finding)


def test_an_old_finding_ignores_a_later_version_of_the_run(local):
    from app.agents import patrol

    run = _failed_run("You have used today's AI requests. They reset tomorrow.")
    run["version"] = 2
    store._write(store._path(store.RUNS_DIR, run["id"]), run)
    words = patrol.plain({"duty": "failed", "target_id": run["id"], "version": 1, "count": 1, "source_type": "run"})
    assert words["summary"] == "Stopped with an error" and "6 Nov" not in words["title"]


@pytest.mark.parametrize("text", ["{not json", "[1, 2]"])
def test_a_broken_run_file_gives_general_words(local, text):
    from app.agents import patrol

    run_id = "c" * 32
    store.RUNS_DIR.mkdir(parents=True, exist_ok=True)
    (store.RUNS_DIR / f"{run_id}.json").write_text(text, encoding="utf-8")
    words = patrol.plain({"duty": "failed", "target_id": run_id, "version": 1, "count": 1, "source_type": "run"})
    assert words["title"] == "An agent stopped"


def _inbox_record(number, reason="daily_limit", reviewed_at=None, at=None):
    from app.agents import patrol_store

    record_id = f"{number:032x}"
    at = at or datetime.now(UTC).isoformat()
    finding = {"duty": "failed", "agent": "career_coach", "reason": reason, "target_id": record_id,
               "at": at, "source_type": "run"}
    patrol_store.write(f"records/{record_id}.json", {"id": record_id, "findings": [finding],
                       "receipt": {"finished_at": at}, "reviewed_at": reviewed_at})
    return record_id


def test_inbox_groups_runs_by_reason(local):
    from app.api.agents_demo import patrol_inbox, trail

    _inbox_record(1, at=(datetime.now(UTC) - timedelta(days=2)).isoformat())
    _inbox_record(2)
    _inbox_record(3, "ai_down")
    inbox = patrol_inbox()
    assert inbox["open"] == 3
    assert len(inbox["groups"]) == 2
    group = next(g for g in inbox["groups"] if g["count"] == 2)
    assert group["title"] == "Career Coach stopped · 2 items"
    assert all(item["id"] in {row["id"] for row in trail()} for item in group["items"])
    for group in inbox["groups"]:
        assert "_" not in group["title"] + group["summary"] + group["next"]


def test_inbox_counts_open_items_after_review(local):
    from app.api.agents_demo import patrol_inbox, patrol_review

    first = _inbox_record(1)
    _inbox_record(2)
    patrol_review(first)
    inbox = patrol_inbox()
    assert inbox["open"] == 1
    assert inbox["groups"][0]["count"] == 2
    assert inbox["groups"][0]["open"] == 1


def test_inbox_leaves_out_old_reviews_and_sorts_open_first(local):
    from app.api.agents_demo import patrol_inbox

    _inbox_record(1, reviewed_at=(datetime.now(UTC) - timedelta(days=2)).isoformat())
    _inbox_record(2, "ai_down", reviewed_at=datetime.now(UTC).isoformat())
    _inbox_record(3, "too_long", at=(datetime.now(UTC) - timedelta(hours=2)).isoformat())
    inbox = patrol_inbox()
    assert len(inbox["groups"]) == 2
    assert [g["open"] for g in inbox["groups"]] == [1, 0]


def test_inbox_can_be_empty(local, monkeypatch):
    from app.agents import heartbeat, patrol_store
    from app.api.agents_demo import patrol_inbox

    monkeypatch.setattr(heartbeat, "status", lambda: {"on": True})
    patrol_store.write("status.json", {"last_pass": "2026-11-08T10:00:00+00:00", "last_error": None})
    assert patrol_inbox() == {"last_pass": "2026-11-08T10:00:00+00:00", "last_error": None,
                              "heartbeat_on": True, "open": 0, "groups": []}


@pytest.mark.parametrize(("minutes", "state", "found"), [(11, "pending", True), (5, "pending", False), (30, "ready", False)])
def test_a_late_application_report_is_found(local, minutes, state, found):
    from app.agents import patrol

    now = datetime.now(UTC)
    event = {"id": "d" * 32, "type": "application.created", "user_id": "tester", "entity_id": ENTRY["id"],
             "occurred_at": (now - timedelta(minutes=minutes)).isoformat(), "processed_at": None,
             "prep": {"state": state, "tries": 1, "next_at": now.isoformat()}}
    events._save({"domain_events": [event]})
    record = patrol.run(now)
    late = [f for f in (record or {}).get("findings", []) if f["duty"] == "prep_late"]
    assert bool(late) is found
    if found:
        assert patrol.plain(late[0])["title"] == "Application report is late"
        # A retry must not count as a new finding.
        event["prep"]["tries"] = 2
        events._save({"domain_events": [event]})
        assert patrol.run(now + timedelta(seconds=30)) is None


@pytest.mark.parametrize("source, expected", [("run", "run"), ("job", "job"), ("requests", "requests"), ("untrusted", None)])
def test_inbox_provides_only_known_source_types(local, source, expected):
    from app.agents import patrol_store
    from app.api.agents_demo import patrol_inbox

    record_id = _inbox_record(1)
    record = patrol_store.read(f"records/{record_id}.json", {})
    record["findings"][0]["source_type"] = source
    patrol_store.write(f"records/{record_id}.json", record)
    item = patrol_inbox()["groups"][0]["items"][0]
    assert item["source_type"] == expected
    assert item["record_id"] == record_id
    assert item["target_id"] == record_id


def test_every_patrol_duty_can_ask_for_a_rule():
    # The newest database check must accept every duty that patrol reports.
    import re
    from pathlib import Path
    sql = ""
    for path in sorted((Path(__file__).resolve().parents[2] / "supabase" / "migrations").glob("*.sql")):
        text = path.read_text(encoding="utf-8")
        if "function public.notify_patrol_rule_required" in text:
            sql = text
    allowed = re.search(r"duty not in \(([^)]*)\)", sql).group(1)
    code = (Path(__file__).resolve().parents[1] / "app" / "agents" / "admin_patrol.py").read_text(encoding="utf-8")
    duties = set(re.findall(r'"duty": "(\w+)"', code)) | set(re.findall(r'\("\w+", "(\w+)"\)', code))
    assert duties == {"failed", "stuck", "approval", "prep_late", "request_errors"}
    for duty in duties:
        assert f"'{duty}'" in allowed
