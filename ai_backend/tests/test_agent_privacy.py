import json

import pytest

from app.agents import coach, orchestrator, store

from tests.agent_helpers import ENTRY, Script, call, local  # noqa: F401  keeps tests off real data


def test_personal_details_never_reach_the_model_or_the_history():
    seen = []

    def chat(messages, tools, **kw):
        seen.extend(m.get("content") or "" for m in messages)
        return Script([call("ask_user", question="Which level?")])(messages, tools)

    run = coach.start(ENTRY["id"], "Data analyst. Call me on 012-345 6789 or aina@example.com", "tester", chat=chat)
    coach.reply(store.get_run(run["id"]), "Junior. My IC is 990101-04-5678",
                chat=Script("Thanks."))
    saved = store.get_run(run["id"])
    text = " ".join(seen) + " ".join(m.get("content") or "" for m in saved["checkpoint"]["messages"]) + saved["goal"]
    for secret in ["345 6789", "aina@example.com", "990101-04-5678"]:
        assert secret not in text
    assert "Data analyst" in saved["goal"]


def test_a_name_said_in_chat_is_removed():
    assert "Abdullah" not in orchestrator.clean("Hi, my name is Aina Abdullah and I want data jobs")
    run = store.new_run("career_coach", "", "tester", {})
    assert "Tan Wei" not in orchestrator.clean("I'm Tan Wei Jie, junior level please", run=run)
    assert orchestrator.clean("Junior data analyst") == "Junior data analyst"
    assert "Lim" not in orchestrator.clean("Mei Lim wants a job", known_names=["Mei Lim"])


def test_a_lowercase_name_and_its_later_mentions_are_removed_and_only_hashes_are_kept():
    run = coach.start(ENTRY["id"], "my name is aina abdullah, data jobs please", "tester",
                      chat=Script([call("ask_user", question="Which level?")]))
    run = coach.reply(store.get_run(run["id"]), "Junior. Aina likes SQL", chat=Script("Thanks."))
    saved = store.get_run(run["id"])
    history = " ".join(m.get("content") or "" for m in saved["checkpoint"]["messages"]) + saved["goal"]
    assert "aina" not in history.lower() and "abdullah" not in history.lower()
    assert "aina" not in json.dumps(saved["context"]).lower()
    assert len(saved["context"]["name_hashes"]) == 2


def test_a_job_title_after_i_am_is_not_taken_for_a_name():
    assert orchestrator.clean("I am Junior Data Analyst") == "I am Junior Data Analyst"


@pytest.mark.parametrize("name", ["NUR AINA BINTI EXAMPLE", "MUHAMMAD HAFIZ BIN ABDUL EXAMPLE",
                                  "aina bt example", "Aina B. Example", "Aina A/L Example", "Aina A/P Example",
                                  "Aina S/O Example", "Aina D/O Example", "Aina @ Example"])
def test_header_names_and_later_mentions_are_removed(name):
    from app.llm.redact import redact_personal_info
    from app.services.resume_markdown import to_markdown, without_personal_details

    text = f"RESUME\nData Analyst\n{name}\nSkills\nPython\n{name} built reports.\nAina used SQL."
    for clean in (redact_personal_info(text), without_personal_details(to_markdown(text))):
        assert name.lower() not in clean.lower()
        if name.lower().startswith("aina"):
            assert "aina" not in clean.lower()
        assert "Data Analyst" in clean and "Python" in clean


@pytest.mark.parametrize("line", ["Data Analyst", "Software Engineer", "Petronas", "Maybank", "Kuala Lumpur",
                                   "Johor Bahru", "Power BI", "Machine Learning", "Skills", "Work Experience",
                                   "Bin Packing Optimisation Project"])
def test_work_words_are_kept_by_both_name_cleaners(line):
    from app.llm.redact import redact_personal_info
    from app.services.resume_markdown import without_personal_details

    assert line in without_personal_details(line)
    assert line in redact_personal_info(line)


@pytest.mark.parametrize("field", ["headline", "summary", "highlights", "skills", "education"])
@pytest.mark.parametrize("private", ["012-345 6789", "aina@example.com", "990101-04-5678", "Aina Example"])
def test_profile_edits_are_cleaned_before_advice_and_the_coach_model(monkeypatch, field, private):
    import copy
    from app.llm import advice

    entry = copy.deepcopy(ENTRY)
    entry["markdown"] = "Aina Example\nData Analyst\nSkills\nSQL"
    profile = entry["profile"]
    if field == "highlights":
        profile["experience"] = [{"title": "Analyst", "highlights": [private]}]
    elif field == "education":
        profile["education"] = [{"notes": private}]
    elif field == "skills":
        profile["skills"].append(private)
    else:
        profile[field] = private
    profile["skills"].append("SQL Server 2019")
    profile["summary"] = profile.get("summary", "") + " worked 2019-2022"
    monkeypatch.setattr("app.services.logbook.get_entry", lambda *args, **kw: entry)

    def advice_model(messages, **kw):
        text = json.dumps(messages)
        assert private.lower() not in text.lower()
        assert "SQL Server 2019" in text and "2019-2022" in text
        return None

    monkeypatch.setattr(advice, "chat_json", advice_model)
    advice.coach(ENTRY["role"], "Junior", {}, profile, known_names=["Aina Example"])
    script = Script([call("read_resume")], "What role would you like?")

    def model(messages, tools, **kw):
        assert private.lower() not in json.dumps(messages).lower()
        if any(m["role"] == "tool" for m in messages):
            assert "SQL Server 2019" in json.dumps(messages)
        return script(messages, tools, **kw)

    coach.start(ENTRY["id"], "data analyst", "tester", chat=model)
    assert private in json.dumps(profile)


def test_shared_redaction_removes_referees_and_keeps_word_boundaries():
    from app.llm.redact import redact_personal_info
    from app.services.resume_markdown import to_markdown, without_personal_details

    text = ("RESUME\nData Analyst\nAina Example\nSkills\nSQL\n"
            "aina example built reports. AINA used SQL. Maintain dashboards.\n"
            "References\nNura Binti Example\nreferee@example.com\n012-345 6789")
    for clean in (redact_personal_info(text), without_personal_details(to_markdown(text))):
        for private in ("aina", "Nura", "referee@example.com", "012-345 6789"):
            assert private.lower() not in clean.lower()
        assert "Maintain dashboards" in clean


@pytest.mark.parametrize("text,kept", [
    ("May Tan\nData Analyst\nEXPERIENCE\nMay 2021 - Dec 2022 Analyst at Maybank",
     "May 2021 - Dec 2022 Analyst at Maybank"),
    ("Sales and Marketing\nSKILLS\nSales forecasting and Marketing analytics",
     "Sales forecasting and Marketing analytics"),
    ("Data Science\nSKILLS\nData Analysis, Data Visualization, Python",
     "Data Analysis, Data Visualization, Python"),
    ("Grace Lim\nSKILLS\ngrace period", "grace period"),
    ("Will Tan\nSKILLS\nwill lead", "will lead"),
    ("Mark Lee\nSKILLS\nMarkdown", "Markdown"),
    ("Kuala Terengganu\nSKILLS\nPython", "Kuala Terengganu"),
])
def test_name_removal_preserves_work_text(text, kept):
    from app.llm.redact import redact_personal_info
    from app.services.resume_markdown import to_markdown, without_personal_details

    for clean in (without_personal_details(to_markdown(text)), redact_personal_info(text)):
        assert kept in clean
        for name in ("May Tan", "Grace Lim", "Will Tan", "Mark Lee"):
            assert name not in clean


def test_short_names_preserve_calendar_words_and_numbers():
    from app.services.resume_markdown import remove_names

    text = "May led in May 2021. Grace 2022, grace period. Grace built reports. NUR AINA built reports."
    clean = remove_names(text, ["May Tan", "Grace Lim", "NUR AINA BINTI EXAMPLE"])
    assert "May led in May 2021" in clean
    assert "Grace 2022, grace period" in clean
    assert "Grace built" not in clean and "NUR AINA" not in clean


def test_a_later_header_phrase_is_not_assumed_to_be_a_name():
    from app.services.resume_markdown import candidate_names

    assert candidate_names("Grace Lim\nCreative Solutions\nSkills\nPython") == ["Grace Lim"]


def test_cleaned_text_keeps_the_same_skill_coverage_and_experience():
    from app.matching.fit import score_fit
    from app.services.resume_markdown import to_markdown, without_personal_details
    from pathlib import Path

    catalog = Path(__file__).resolve().parents[1] / "data" / "catalog" / "roles.json"
    role = next(r for r in json.loads(catalog.read_text())["roles"] if r["id"] == "data-analyst")
    for header in ("May Tan", "Sales and Marketing", "Data Science"):
        text = (f"{header}\nData Analyst\nEXPERIENCE\nMay 2021 - Dec 2022 Analyst at Maybank\n"
                "SKILLS\nData Analysis, Data Visualization, Python\nSales forecasting and Marketing analytics")
        before = score_fit(text, role, "junior")
        after = score_fit(without_personal_details(to_markdown(text)), role, "junior")
        assert after.years_estimate == before.years_estimate == 1.0
        assert after.matched == before.matched
        assert after.score == before.score
