"""Agent brain tests with a scripted model."""

import pytest

from app.agents import activity, events, recruitment, store
from app.llm.client import ToolReply


ENTRY = {
    "id": "20261106-000000-abcdef",
    "role": {"id": "data-analyst", "title": "Data Analyst", "field": "Data & Artificial Intelligence"},
    "level": "junior",
    "profile": {"headline": "Graduate", "skills": ["Python", "Excel", "Statistics"], "soft_skills": ["Teamwork"],
                "experience": [], "education": []},
    "clean_markdown": "SKILLS\nPython, Excel, Statistics\n",
    "assessment": {"total_years": 0.5},
    "directions": {"items": [{"name": "Data and Analytics", "probability": 0.71}]},
}


def call(name, **args):
    return {"id": f"c-{name}-{len(args)}", "name": name, "arguments": args}


class Script:
    """Answers each model turn from a list, like a recorded conversation."""

    def __init__(self, *turns):
        self.turns = list(turns)

    def __call__(self, messages, tools, **kw):
        turn = self.turns.pop(0)
        if isinstance(turn, Exception):
            raise turn
        calls = turn if isinstance(turn, list) else []
        text = turn if isinstance(turn, str) else ""
        msg = {"role": "assistant", "content": text,
               "tool_calls": [{"id": c["id"], "type": "function", "function": {"name": c["name"], "arguments": "{}"}} for c in calls]}
        return ToolReply(text, calls, msg, 0.0)


@pytest.fixture(autouse=True)
def local(tmp_path, monkeypatch):
    monkeypatch.setattr(activity, "ACTIVITY_FILE", tmp_path / "agents" / "activity.jsonl")
    monkeypatch.setattr(events, "EVENTS_DIR", tmp_path / "agents")
    monkeypatch.setattr(store, "RUNS_DIR", tmp_path / "runs")
    monkeypatch.setattr(store, "MISSIONS_DIR", tmp_path / "missions")
    # never read the real patrol records or the real logbook folder
    monkeypatch.setattr("app.agents.patrol_store.PATROL_DIR", tmp_path / "patrol")
    monkeypatch.setattr("app.services.logbook.LOGBOOK_DIR", tmp_path / "logbook")
    monkeypatch.setattr("app.services.logbook.get_entry", lambda entry_id, folder=None: ENTRY if entry_id == ENTRY["id"] else None)


def plan_args():
    return {"role_id": "data-analyst", "level": "junior", "why": "ready to plan",
            "steps": [{"task": "SQL project", "weeks": 2}, {"task": "Power BI dashboard", "weeks": 2}],
            "message": "You cover 40% now. SQL helps most."}


JOB = {"title": "Junior Data Analyst", "skills": ["Python"],
       "description": "You will use SQL and Excel every day. Power BI is a plus."}


def start_recruit(*turns):
    return recruitment.start(ENTRY["id"], JOB, "tester", chat=Script(*turns))


def due_mission(count=1, due="2026-11-06", owner="tester"):
    mission = {"id": "a" * 32, "owner_id": owner, "steps": [
        {"n": n, "task": f"Example project {n}", "due": due, "status": "todo"} for n in range(1, count + 1)]}
    store.save_mission(mission)
    return mission
