import json
import uuid
from datetime import UTC, date, datetime, timedelta

import pytest

from app.agents import coach, events, orchestrator, recruitment, store
from app.agents.recruit_tools import check_evidence, extract_job_skills
from app.llm.client import LLMUnavailable

from tests.agent_helpers import ENTRY, JOB, Script, call, due_mission, local, plan_args, start_recruit  # noqa: F401  keeps tests off real data


# recruitment workflow (a1) and the light assessment step (a2)

def to_approval():
    return start_recruit([call("read_application")], [call("check_evidence", skills=["Python", "SQL"])],
                         [call("request_evidence", skill="SQL", question="Where have you used SQL?")])


def test_recruitment_runs_to_approval_then_asks_the_candidate_then_reports():
    run = to_approval()
    assert run["status"] == "paused_for_approval" and run["checkpoint"]["waiting_for"] == "approval"
    run = recruitment.decide(store.get_run(run["id"]), True, "recruiter")
    child = store.get_run(run["context"]["child_id"])
    assert run["checkpoint"]["waiting_for"] == "candidate" and child["agent"] == "assessment"
    run = recruitment.candidate_reply(store.get_run(run["id"]), "Weekly sales queries at my internship",
                                      link="https://example.com/sql", chat=Script([call("build_report", summary="Facts.")]))
    assert run["status"] == "done"
    report = run["context"]["report"]
    assert [r["skill"] for r in report["skills"]] == ["Python", "SQL"]
    assert report["candidate_reply"]["evidence_level"] == "documented"
    assert "example.com" not in json.dumps(run["checkpoint"]["messages"])
    assert report["private"]["link"] == "https://example.com/sql"
    assert store.get_run(child["id"])["status"] == "done"
    assert "approved by recruiter" in [s["result_summary"] for s in run["steps"] if s["tool"] == "approval"][0]


def test_a_declined_approval_still_finishes_the_report_without_asking():
    run = to_approval()
    run = recruitment.decide(store.get_run(run["id"]), False, "recruiter", chat=Script([call("build_report", summary="Facts.")]))
    assert run["status"] == "done" and "child_id" not in run["context"]


def test_the_candidate_is_asked_at_most_once():
    run = to_approval()
    run = recruitment.decide(run, True, "recruiter")
    run = recruitment.candidate_reply(run, declined=True,
                                      chat=Script([call("request_evidence", skill="Excel", question="Excel?")], [call("build_report", summary="x")]))
    asked_again = [s for s in run["steps"] if s["tool"] == "request_evidence"][-1]
    assert asked_again["status"] == "failed" and run["status"] == "done"
    assert run["context"]["candidate_reply"]["declined"] is True


def test_recruitment_cannot_use_coach_tools_or_decide_hiring():
    run = start_recruit([call("propose_plan", **plan_args()), call("reject_candidate")],
                        [call("check_evidence", skills=["Python"])], [call("build_report", summary="x")])
    assert [s["status"] for s in run["steps"][:2]] == ["failed", "failed"]


def test_approve_and_reply_only_in_their_own_state():
    run = start_recruit("A note for the recruiter.")
    with pytest.raises(orchestrator.WrongState):
        recruitment.decide(run, True, "recruiter")
    with pytest.raises(orchestrator.WrongState):
        recruitment.candidate_reply(run, "hi")


def test_job_skills_split_required_and_nice_to_have():
    out, _ = extract_job_skills({"job": JOB}, None)
    assert "Python" in out["required"] and "SQL" in out["required"]
    assert "Power BI" in out["nice_to_have"]


def test_evidence_levels_from_the_resume():
    out, _ = check_evidence({"entry_id": ENTRY["id"]}, recruitment.RECRUIT_TOOLS[3].args(skills=["Python", "Kotlin"]))
    levels = {r["skill"]: r["evidence_level"] for r in out["skills"]}
    assert levels == {"Python": "self_reported", "Kotlin": "missing"}


# dispatch by agent, clean job text, full reports, checked answers, deadlines

def test_a_recruitment_run_cannot_be_resumed_by_the_coach():
    run = start_recruit("A note for the recruiter.")
    with pytest.raises(orchestrator.WrongState):
        coach.reply(run, "save a plan", chat=Script("unused"))
    run = recruitment.reply(run, "carry on", chat=Script([call("check_evidence", skills=["Python"])], "Done."))
    assert run["steps"][0]["tool"] == "check_evidence"


def test_contact_details_in_the_job_never_reach_the_model():
    job = dict(JOB, description="Use SQL daily. Email hr@example.com or call 012-345 6789.")
    run = recruitment.start(ENTRY["id"], job, "tester", chat=Script([call("read_application")], "Read it."))
    text = json.dumps(run["context"]["job"]) + json.dumps(run["checkpoint"]["messages"])
    assert "hr@example.com" not in text and "345 6789" not in text


def test_the_report_needs_evidence_for_every_required_skill():
    run = start_recruit([call("build_report", summary="x")], [call("check_evidence", skills=["SQL"])],
                        [call("build_report", summary="x")], "Stopping.")
    failed = [s["result_summary"] for s in run["steps"] if s["tool"] == "build_report"]
    assert failed == ["Check the evidence first.", "Check these required skills first: Python."]
    assert run["status"] != "done"


def test_evidence_from_two_checks_is_merged():
    run = start_recruit([call("check_evidence", skills=["SQL"])], [call("check_evidence", skills=["Python"])],
                        [call("build_report", summary="x")])
    assert run["status"] == "done"
    assert sorted(r["skill"] for r in run["context"]["report"]["skills"]) == ["Python", "SQL"]


def test_an_empty_answer_or_a_bad_link_is_refused():
    run = recruitment.decide(to_approval(), True, "recruiter")
    with pytest.raises(ValueError):
        recruitment.candidate_reply(run, "   ")
    with pytest.raises(ValueError):
        recruitment.candidate_reply(run, "see my site", link="javascript:alert(1)")
    assert run["checkpoint"]["waiting_for"] == "candidate"


def test_an_overdue_question_finishes_the_report_once():
    from datetime import UTC, datetime, timedelta

    run = recruitment.decide(to_approval(), True, "recruiter")
    assert recruitment.expire(run)["checkpoint"]["waiting_for"] == "candidate"  # not due yet
    later = datetime.now(UTC) + timedelta(days=recruitment.ANSWER_DAYS + 1)
    run = recruitment.expire(run, later, chat=Script([call("build_report", summary="No answer.")]))
    assert run["status"] == "done" and run["context"]["candidate_reply"]["expired"] is True
    assert recruitment.expire(run, later)["status"] == "done"


def event_tick():
    events.due_steps(date(2026, 11, 6))
    return events.process(datetime(2026, 11, 6, tzinfo=UTC))


def test_a_due_step_notifies_once_after_two_ticks():
    due_mission()
    events.save_settings("tester", coach_on=True)
    assert event_tick()["notified"] == 1
    assert event_tick()["processed"] == 0
    assert len(events.notifications("tester")) == 1
    assert events.notifications("tester")[0]["body"] == "Your step 'Example project 1' is due today. How did it go?"


def test_a_user_with_the_coach_off_is_skipped():
    due_mission()
    assert events.settings("tester")["coach_on"] is False
    counts = event_tick()
    assert counts["skipped"]["off"] == 1
    assert events.notifications("tester") == []


def test_the_daily_limit_holds_across_ticks():
    mission = due_mission(4)
    events.save_settings("tester", coach_on=True)
    counts = event_tick()
    assert counts["notified"] == 3 and counts["skipped"]["daily_limit"] == 1
    mission["steps"].append({"n": 5, "task": "Another project", "due": "2026-11-06", "status": "todo"})
    store.save_mission(mission)
    assert event_tick()["skipped"]["daily_limit"] == 1
    assert len(events.notifications("tester")) == 3


def test_a_future_step_is_not_emitted():
    due_mission(due="2026-11-07")
    assert event_tick()["processed"] == 0
    assert events._load()["domain_events"] == []


def test_every_event_ends_processed_even_when_skipped():
    due_mission(4)
    events.save_settings("tester", coach_on=True, daily_alert_limit=1)
    assert event_tick()["processed"] == 4
    assert all(e["processed_at"] is not None for e in events._load()["domain_events"])


def test_an_action_key_blocks_a_replayed_event():
    due_mission()
    events.save_settings("tester", coach_on=True)
    event_tick()
    data = events._load()
    data["domain_events"][0]["processed_at"] = None
    events._save(data)
    assert event_tick()["skipped"]["duplicate"] == 1
    assert len(events.notifications("tester")) == 1


def test_the_tick_expires_an_overdue_question_and_keeps_a_fresh_one(monkeypatch):
    overdue = recruitment.decide(to_approval(), True, "recruiter")
    fresh = recruitment.decide(to_approval(), True, "recruiter")
    now = datetime.now(UTC)
    overdue["context"]["evidence_request"]["due"] = (now - timedelta(days=1)).isoformat()
    store.save_run(overdue)
    original = recruitment.expire

    def expire(run, now, **kw):
        return original(run, now, chat=Script([call("build_report", summary="No answer.")]))

    monkeypatch.setattr(recruitment, "expire", expire)
    assert events.process(now)["expired"] == 1
    assert store.get_run(overdue["id"])["status"] == "done"
    assert store.get_run(fresh["id"])["checkpoint"]["waiting_for"] == "candidate"
    assert events.process(now)["expired"] == 0


def test_the_tick_checks_an_unchecked_required_skill_before_reporting():
    run = start_recruit([call("check_evidence", skills=["SQL"])],
                        [call("request_evidence", skill="SQL", question="Where have you used SQL?")])
    run = recruitment.decide(run, True, "recruiter")
    now = datetime.now(UTC) + timedelta(days=recruitment.ANSWER_DAYS + 1)
    chat = Script([call("check_evidence", skills=["Python"])],
                  [call("build_report", summary="No answer. Resume evidence checked.")])
    assert events.process(now, chat=chat)["expired"] == 1
    saved = store.get_run(run["id"])
    assert saved["status"] == "done"
    assert {row["skill"] for row in saved["context"]["report"]["skills"]} == {"SQL", "Python"}
    assert saved["context"]["report"]["candidate_reply"]["expired"] is True
    assert not chat.turns


def test_the_tick_uses_the_normal_model_when_no_chat_is_given(monkeypatch):
    run = recruitment.decide(to_approval(), True, "recruiter")
    chat = Script([call("build_report", summary="No answer.")])
    monkeypatch.setattr(orchestrator.advance, "__kwdefaults__",
                        {**orchestrator.advance.__kwdefaults__, "chat": chat})
    now = datetime.now(UTC) + timedelta(days=recruitment.ANSWER_DAYS + 1)
    assert events.process(now)["expired"] == 1
    assert store.get_run(run["id"])["status"] == "done"
    assert not chat.turns


def test_settings_keep_other_preferences_and_notifications_are_private():
    events.save_settings("tester", coach_on=True, daily_alert_limit=2)
    prefs = events.save_settings("tester", job_alerts=True)
    assert prefs["coach_on"] and prefs["job_alerts"] and prefs["daily_alert_limit"] == 2
    due_mission()
    event_tick()
    assert events.notifications("someone-else") == []


@pytest.mark.parametrize("link,level", [(None, "self_reported"), ("https://example.com/sql", "documented")])
def test_candidate_evidence_updates_the_report_and_the_child(link, level):
    run = recruitment.decide(to_approval(), True, "recruiter")
    run = recruitment.candidate_reply(run, "I practised SQL joins.", link=link,
                                      chat=Script([call("build_report", summary="No proof of SQL.")]))
    row = next(r for r in run["context"]["report"]["skills"] if r["skill"] == "SQL")
    assert row["evidence_level"] == level and row["proof_source"] == "candidate_reply"
    assert "No proof" not in run["context"]["report"]["summary"]
    answer = store.get_run(run["context"]["child_id"])["context"]["candidate_reply"]
    assert answer["consent"] and answer["evidence_level"] == level and not answer["link_opened"]
    assert not link or link not in json.dumps(run["checkpoint"]["messages"])


def test_an_application_event_starts_one_run_even_from_parallel_threads():
    from concurrent.futures import ThreadPoolExecutor

    def apply(_):
        return events.apply(ENTRY["id"], JOB, "tester", chat=Script("Which skill?"))

    with ThreadPoolExecutor(max_workers=4) as pool:
        results = list(pool.map(apply, range(4)))
    assert sum(r["started"] for r in results) == 1
    assert len({r["run"]["id"] for r in results}) == 1
    assert len(events._load()["domain_events"]) == 1
    run = results[0]["run"]
    assert run["steps"][0]["tool"] == "event" and run["context"]["event_id"] == results[0]["event"]["id"]


def test_a_due_step_starts_one_read_only_check_in_from_parallel_ticks():
    from concurrent.futures import ThreadPoolExecutor

    due_mission()
    events.save_settings("tester", coach_on=True)
    with ThreadPoolExecutor(max_workers=3) as pool:
        list(pool.map(lambda _: event_tick(), range(3)))
    notifications = events.notifications("tester")
    assert len(notifications) == 1 and len(store.list_runs()) == 1
    run = store.get_run(notifications[0]["run_id"])
    assert run["checkpoint"]["waiting_for"] == "user"
    assert [s["tool"] for s in run["steps"]] == ["event", "read_mission", "ask_user"]
    run = coach.reply(run, "I finished it", chat=Script([call("propose_plan", **plan_args())], "Well done."))
    assert run["steps"][-1]["status"] == "failed"
    assert len(list(store.MISSIONS_DIR.glob("*.json"))) == 1


def test_the_demo_marks_simulated_time():
    from pathlib import Path

    text = (Path(__file__).parents[1] / "app/agents/demo.html").read_text()
    assert 'Tick date (simulated time)' in text and '>Simulated time<' in text


@pytest.mark.parametrize("expired", [False, True])
def test_a_child_keeps_decline_or_expiry_without_upgrading_evidence(expired):
    run = recruitment.decide(to_approval(), True, "recruiter")
    chat = Script([call("build_report", summary="The resume has no SQL proof.")])
    if expired:
        run = recruitment.expire(run, datetime.now(UTC) + timedelta(days=5), chat=chat)
    else:
        run = recruitment.candidate_reply(run, declined=True, chat=chat)
    answer = store.get_run(run["context"]["child_id"])["context"]["candidate_reply"]
    assert answer["consent"] is False and answer["evidence_level"] is None
    assert answer.get("expired", False) == expired and answer["declined"] != expired
    assert next(r for r in run["context"]["report"]["skills"] if r["skill"] == "SQL")["evidence_level"] == "missing"


def test_application_repeat_after_model_failure_returns_the_reserved_run():
    first = events.apply(ENTRY["id"], JOB, "tester", chat=Script(LLMUnavailable("offline"), LLMUnavailable("offline")))
    second = events.apply(ENTRY["id"], dict(JOB, skills=["SQL"]), "tester", chat=Script())
    assert first["run"]["status"] == "preparing"
    assert not second["started"] and second["run"]["id"] == first["run"]["id"]


def test_the_apply_endpoint_returns_the_event_and_existing_run(monkeypatch):
    from fastapi import FastAPI
    from fastapi.testclient import TestClient
    from app.api import agents

    app = FastAPI()
    app.dependency_overrides[agents.local_only] = lambda: None
    app.include_router(agents.router)
    monkeypatch.setitem(orchestrator.advance.__kwdefaults__, "chat", Script("Which skill?"))
    client = TestClient(app)
    payload = {"entry_id": ENTRY["id"], "job_title": JOB["title"], "skills": JOB["skills"]}
    first = client.post("/testing/agents/events/apply", json=payload)
    second = client.post("/testing/agents/events/apply", json=payload)
    assert first.status_code == second.status_code == 200
    assert first.json()["started"] and not second.json()["started"]
    assert first.json()["run"]["id"] == second.json()["run"]["id"]
    assert first.json()["event"]["payload"]["job_title"] == JOB["title"]
    assert client.post("/testing/agents/events/apply", json=dict(payload, entry_id="missing")).status_code == 404


def test_a_sql_reply_does_not_upgrade_sql_server():
    from app.agents.recruit_tools import Report, build_report

    ctx = {"job": JOB, "evidence": {"skills": [{"skill": "SQL Server", "evidence_level": "missing", "proof": None}]},
           "candidate_reply": {"skill": "SQL", "reply": "I practised joins.", "consent": True,
                               "evidence_level": "self_reported", "link": None}}
    report, _ = build_report(ctx, Report(summary="Resume checked."))
    assert report["skills"][0]["evidence_level"] == "missing"


def test_an_old_due_event_without_a_step_number_still_checks_in():
    mission_id = uuid.uuid4().hex
    mission = {"id": mission_id, "owner_id": "tester", "steps": [{"n": 1, "task": "Practise SQL joins", "due": "2026-11-20"}]}
    store.save_mission(mission)
    event = {"id": "old-event", "type": "mission.step_due", "user_id": "tester",
             "payload": {"mission_id": mission_id, "task": "Practise SQL joins"}}
    run = coach.check_in(event)
    assert run["status"] == "paused_for_user" and "Practise SQL joins" in run["reply"]
    assert coach.check_in({**event, "id": "gone", "payload": {"mission_id": uuid.uuid4().hex, "task": "x"}}) is None
