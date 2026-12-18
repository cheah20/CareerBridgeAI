"""LLM tests: redaction, logging, cache and monthly limit."""

import json

import httpx
import pytest

from app.core.config import Settings
from app.llm import client
from app.llm.redact import redact_personal_info


def test_redaction_removes_contact_details_and_ids():
    resume = """AINA BINTI RAHMAN
No 12, Jalan Merdeka, 75000 Melaka
aina.rahman@example.com | +60 12-345 6789 | linkedin.com/in/aina
IC No: 990101-04-5678
Date of birth: 1 Jan 1999
SKILLS
SQL, Python, Power BI
Data Analyst, Retail Group, 2024 - Present"""
    out = redact_personal_info(resume)
    for secret in ["AINA", "Jalan Merdeka", "example.com", "345 6789", "990101", "1 Jan 1999", "linkedin.com/in/aina"]:
        assert secret not in out
    # Details needed for advice are kept.
    for kept in ["SQL, Python, Power BI", "Data Analyst, Retail Group, 2024 - Present"]:
        assert kept in out


def test_known_names_are_removed_anywhere():
    out = redact_personal_info("Summary\nLim Wei Jie is a data analyst.", known_names=["Lim Wei Jie"])
    assert "Lim Wei Jie" not in out


@pytest.fixture
def llm(tmp_path, monkeypatch):
    from app.agents import activity
    monkeypatch.setattr(activity, "ACTIVITY_FILE", tmp_path / "activity.jsonl")
    monkeypatch.setattr(client, "LLM_DIR", tmp_path)
    monkeypatch.setattr(client, "CACHE_DIR", tmp_path / "cache")
    monkeypatch.setattr(client, "USAGE_LOG", tmp_path / "usage.jsonl")
    calls = []

    def fake_post(url, headers, json, timeout):
        calls.append(json)
        body = {"choices": [{"message": {"content": '{"summary": "ok"}'}}],
                "usage": {"prompt_tokens": 1000, "prompt_cache_hit_tokens": 0, "prompt_cache_miss_tokens": 1000,
                          "completion_tokens": 500}}
        return httpx.Response(200, json=body, request=httpx.Request("POST", url))

    monkeypatch.setattr(client.httpx, "post", fake_post)
    settings = Settings(supabase_url="https://x.supabase.co", supabase_publishable_key="k",
                        deepseek_api_key="sk-test", llm_monthly_budget_usd=1.0, testing_mode=False)
    return settings, calls


MESSAGES = [{"role": "user", "content": "Reply in json"}]


def test_reply_cost_is_logged(llm):
    settings, _ = llm
    reply = client.chat_json(MESSAGES, purpose="test", settings=settings)
    assert reply.data == {"summary": "ok"}
    assert reply.cost_usd == pytest.approx((1000 * 0.30 + 500 * 1.20) / 1e6)
    entry = json.loads(client.USAGE_LOG.read_text().splitlines()[0])
    assert entry["status"] == "ok" and entry["completion_tokens"] == 500


def test_identical_requests_are_served_from_cache(llm):
    settings, calls = llm
    client.chat_json(MESSAGES, purpose="test", settings=settings)
    second = client.chat_json(MESSAGES, purpose="test", settings=settings)
    assert second.cached and second.cost_usd == 0
    assert len(calls) == 1


def test_the_monthly_limit_blocks_every_request(llm):
    settings, calls = llm
    client.USAGE_LOG.write_text(json.dumps({"timestamp": client.datetime.now(client.UTC).isoformat(), "cost_usd": 1.5}) + "\n")
    with pytest.raises(client.BudgetExceeded):
        client.chat_json(MESSAGES, purpose="profile_extract", settings=settings)
    with pytest.raises(client.BudgetExceeded):
        client.chat_tools(MESSAGES, [], purpose="agent_recruitment", settings=settings)
    assert calls == []


def test_missing_key_gives_a_clear_message():
    settings = Settings(supabase_url="https://x.supabase.co", supabase_publishable_key="k", deepseek_api_key="")
    with pytest.raises(client.LLMUnavailable, match="not configured"):
        client.chat_json(MESSAGES, purpose="test", settings=settings)


def test_each_user_has_a_daily_limit(llm):
    settings, calls = llm
    settings.llm_daily_requests_per_user = 2
    for n in range(2):
        client.chat_json([{"role": "user", "content": f"Reply in json {n}"}], purpose="test", user_id="u1",
                         settings=settings)
    with pytest.raises(client.DailyLimitReached, match="reset tomorrow"):
        client.chat_json([{"role": "user", "content": "Reply in json 3"}], purpose="test", user_id="u1",
                         settings=settings)
    assert len(calls) == 2
    # Other users and developer tools keep their own calls.
    client.chat_json([{"role": "user", "content": "Reply in json 4"}], purpose="test", user_id="u2", settings=settings)
    client.chat_json([{"role": "user", "content": "Reply in json 5"}], purpose="test", settings=settings)
    assert len(calls) == 4


def test_cached_answers_do_not_use_the_daily_limit(llm):
    settings, calls = llm
    settings.llm_daily_requests_per_user = 1
    client.chat_json(MESSAGES, purpose="test", user_id="u1", settings=settings)
    # The same question is answered from the cache.
    client.chat_json(MESSAGES, purpose="test", user_id="u1", settings=settings)
    assert len(calls) == 1
    assert client.user_status("u1", settings) == {"used_today": 1, "daily_limit": 1, "left_today": 0}


def test_zero_means_no_daily_limit(llm):
    settings, calls = llm
    settings.testing_mode = False
    settings.llm_daily_requests_per_user = 0
    for n in range(3):
        client.chat_json([{"role": "user", "content": f"Reply in json {n}"}], purpose="test", user_id="u1", settings=settings)
    assert len(calls) == 3
    assert client.user_status("u1", settings) == {"used_today": 3, "daily_limit": None, "left_today": None}


@pytest.mark.parametrize("request_type", ["json", "tools"])
def test_testing_mode_skips_the_daily_limit(llm, request_type):
    settings, calls = llm
    settings.testing_mode = True
    settings.llm_daily_requests_per_user = 1
    for n in range(2):
        messages = [{"role": "user", "content": f"Reply in json {n}"}]
        if request_type == "json":
            client.chat_json(messages, purpose="test", user_id="u1", settings=settings)
        else:
            client.chat_tools(messages, [], purpose="test", user_id="u1", settings=settings)
    assert len(calls) == 2
    assert client.user_status("u1", settings) == {"used_today": 2, "daily_limit": None, "left_today": None}
    assert [json.loads(line)["status"] for line in client.USAGE_LOG.read_text().splitlines()] == ["ok", "ok"]
    settings.testing_mode = False
    with pytest.raises(client.DailyLimitReached):
        client._guard(settings, "test", "u1")


def test_testing_mode_keeps_the_monthly_limit(llm):
    settings, calls = llm
    settings.testing_mode = True
    settings.llm_daily_requests_per_user = 0
    client.USAGE_LOG.write_text(json.dumps({
        "timestamp": client.datetime.now(client.UTC).isoformat(), "cost_usd": 1.5,
    }) + "\n")
    with pytest.raises(client.BudgetExceeded):
        client.chat_tools(MESSAGES, [], purpose="test", user_id="u1", settings=settings)
    assert calls == []
    assert json.loads(client.USAGE_LOG.read_text().splitlines()[-1])["status"] == "blocked_budget"
