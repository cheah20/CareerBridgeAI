from uuid import uuid4

import pytest
from fastapi import HTTPException

from app.agents import applicant_assistant as assistant
from app.api import jobs
from app.db import supabase as db
from app.llm import client

CONTEXT = "Job: Data Analyst\n\nResume:\nBuilt monthly sales dashboards in Power BI for 12 branches."


@pytest.fixture
def recorded(monkeypatch):
    runs = []
    monkeypatch.setattr(assistant, "material", lambda app, company: ({}, CONTEXT))
    monkeypatch.setattr(db, "rpc", lambda name, **kw: runs.append((name, kw)) or "run-1")
    return runs


def reply(data):
    return lambda *a, **k: client.LLMReply(data, cached=False, cost_usd=0.0)


def test_quotes_must_appear_in_the_material():
    kept, dropped = assistant.checked_quotes(
        ["Built monthly  sales dashboards", "Led a team of 50", 7, "in"], CONTEXT)
    assert kept == ["Built monthly  sales dashboards"] and dropped == 2


def test_answer_is_checked_and_recorded_as_a_brain_run(monkeypatch, recorded):
    seen = {}

    def chat(messages, **kw):
        seen.update(kw, prompt=messages[1]["content"])
        return client.LLMReply({"answer": "They built Power BI dashboards.", "found": True,
                                "quotes": ["Power BI for 12 branches", "Ten years at Google"]}, cached=False, cost_usd=0.0)

    monkeypatch.setattr(client, "chat_json", chat)
    out = assistant.ask("app-1", "co-1", "Has the applicant used Power BI?", "hr-1")
    assert out == {"answer": "They built Power BI dashboards.", "quotes": ["Power BI for 12 branches"],
                   "dropped": 1, "found": True, "run_id": "run-1"}
    assert seen["user_id"] == "hr-1" and seen["purpose"] == "applicant_assistant"
    assert seen["prompt"].endswith("Question: Has the applicant used Power BI?")
    name, run = recorded[0]
    assert name == "record_assistant_run" and run["ok"] is True and run["model_calls"] == 1
    assert [s["tool"] for s in run["steps"]] == ["read_application", "language_model", "check_answer"]
    # The question and answer text never go into the run record.
    assert "Power BI" not in str(run)


def test_without_quotes_the_answer_counts_as_not_found(monkeypatch, recorded):
    monkeypatch.setattr(client, "chat_json", reply({"answer": "Yes, an expert.", "found": True, "quotes": []}))
    assert assistant.ask("app-1", "co-1", "Is the applicant an expert?", "hr-1")["found"] is False


def test_model_failure_records_a_failed_run_and_returns_503(monkeypatch, recorded):
    def down(*a, **k):
        raise client.LLMUnavailable("AI explanations are not configured on this server.")

    monkeypatch.setattr(client, "chat_json", down)
    monkeypatch.setattr(jobs.store, "uid", lambda: "hr-1")
    with pytest.raises(HTTPException) as err:
        jobs.ask_assistant(uuid4(), uuid4(), jobs.Question(question="Any SQL?"))
    assert err.value.status_code == 503 and "not configured" in err.value.detail
    run = recorded[0][1]
    assert run["ok"] is False and run["steps"][-1] == run["steps"][1] and run["steps"][1]["status"] == "failed"
