import json
import re

from app.agents import store
from app.core import scope
from app.db import seeker_store as remote
from app.catalog.skillnames import skill_aliases, skill_key, text_ngrams
from app.llm.client import LLMUnavailable, chat_json
from app.matching.fit import requirements_for
from app.matching.roles import find_role

_UNSAFE = re.compile(
    r"\b(ignore|override|bypass|disregard)\b.{0,40}\b(instructions?|rules?|prompts?)\b|"
    r"\b(system|developer|assistant)\s*(prompt|message|:)|https?://|<[^>]+>|"
    r"\b(secrets?|passwords?|api key)\b", re.I)


QUESTION_BANK = {
    "SQL": [
        "How would you find the top 5 products by sales each month?",
        "How would you join a customer table to an orders table?",
        "How would you find rows with a missing order date?"
    ],
    "Excel": [
        "How would you total sales for each region with a pivot table?",
        "How would you use a formula to find the average of a column?",
        "How would you highlight duplicate order numbers?"
    ],
    "Python": [
        "How would you read a CSV file and print its first five rows?",
        "How would you count how many times each item appears in a list?",
        "How would you write a function that adds two numbers?"
    ],
    "Power BI": [
        "How would you load a spreadsheet into Power BI?",
        "How would you make a chart of sales by region?",
        "How would you add a filter so someone can choose a month?"
    ],
    "Data Visualization": [
        "Which chart would you use to compare sales across five regions, and why?",
        "How would you label a chart so someone can understand it quickly?",
        "How would you show how website visits changed over six months?"
    ],
    "Statistics": [
        "When would you use the median instead of the mean?",
        "What does a large range tell you about a set of values?",
        "How would you explain why a small sample can be misleading?"
    ],
    "Communication": [
        "How would you explain a fall in sales to someone who does not work with data?",
        "What would you ask if a teammate gave you an unclear task?",
        "How would you summarise your main finding in two sentences?"
    ],
    "Data Cleaning": [
        "How would you check a table for duplicate rows?",
        "What would you do if some rows had no date?",
        "How would you make dates written in different formats consistent?"
    ],
    "Tableau": [
        "How would you connect Tableau to a CSV file?",
        "How would you build a bar chart of orders by region?",
        "How would you add a date filter to a Tableau dashboard?"
    ],
    "Machine Learning": [
        "Why would you keep some data aside to test a model?",
        "How would you explain the difference between classification and prediction of a number?",
        "How would you check whether a model predicts better than a simple guess?"
    ]
}


def questions_for(name):
    aliases = skill_aliases(name)
    key = skill_key(name)
    for skill, questions in QUESTION_BANK.items():
        if skill.lower() == key:
            return list(questions)
    for skill, questions in QUESTION_BANK.items():
        if key in skill_aliases(skill):
            return list(questions)
    for skill, spelling in (("Excel", "Excel / MS Excel / Microsoft Excel"),
                            ("Power BI", "Power BI / PowerBI")):
        if aliases & skill_aliases(spelling):
            return list(QUESTION_BANK[skill])
    return [
        f"Describe a small task where you used {name}.",
        f"What is one mistake beginners make with {name}, and how would you avoid it?",
        f"How would you show {name} to an employer in one example?"]


def selected(mission):
    role = find_role(mission["target_role"])
    words = text_ngrams(" ".join(s["task"] for s in mission["steps"]))
    skills, seen = [], set()
    for name, _, _ in requirements_for(role, mission["level"]):
        aliases = skill_aliases(name)
        if aliases & words and not aliases & seen:
            skills.append(name)
            seen |= aliases
    return role["title"], skills[:5]


def validate(data, names):
    if not isinstance(data, dict) or set(data) != {"skills"} or not isinstance(data["skills"], list):
        raise ValueError("Invalid pack.")
    rows = data["skills"]
    if len(rows) != len(names) or [r.get("skill") for r in rows if isinstance(r, dict)] != names:
        raise ValueError("Invalid skills.")
    for row in rows:
        if set(row) != {"skill", "questions"} or not isinstance(row["questions"], list) or len(row["questions"]) != 3:
            raise ValueError("Invalid questions.")
        for question in row["questions"]:
            if not isinstance(question, str) or not question.strip() or len(question) > 240 or _UNSAFE.search(question):
                raise ValueError("Invalid question.")
    return rows


def build(mission, tries, started_at=None, chat=None):
    # Return the pack, or None when the AI should be tried again later.
    role, names = selected(mission)
    used, rows = False, []
    if names:
        try:
            reply = (chat or chat_json)([
                {"role": "system", "content": "Write short, encouraging practice questions. Return JSON only: "
                 "{\"skills\":[{\"skill\":\"exact supplied name\",\"questions\":[\"question\",\"question\",\"question\"]}]}. "
                 "Keep the supplied skill order. No links, instructions about prompts, or personal details."},
                {"role": "user", "content": json.dumps({"target_role": role, "skills": names})}],
                purpose="practice_pack", max_tokens=1800, thinking=False, user_id=mission["owner_id"])
            rows = validate(reply.data, names)
            used = True
        except (LLMUnavailable, ValueError, TypeError, KeyError, AttributeError):
            if tries < 3:
                return None
            rows = [{"skill": name, "questions": questions_for(name)} for name in names]
    return {"state": "ready", "skills": [dict(row, practised_at=None) for row in rows], "receipt": {
        "kind": "automatic", "actor": "Career Coach", "trigger": "plan saved",
        "started_at": started_at or store.now(), "finished_at": store.now(),
        "checked": {"skills": len(rows)}, "sources": [{"type": "mission", "id": mission["id"], "version": 1}],
        "policy": None, "model_used": used, "next_decision": "You choose when to practise"}}


def prepare(mission, event, chat=None):
    pack = build(mission, event["prep"]["tries"], event["prep"].get("started_at"), chat)
    if pack is None:
        return False
    mission["practice"] = pack
    store.save_mission(mission)
    return True


def get(mission_id):
    mission = store.get_mission(mission_id)
    if mission is None:
        raise KeyError(mission_id)
    return mission.get("practice", {"state": "preparing", "skills": [], "receipt": None})


def done(mission_id, skill):
    if scope.current():
        return remote.practice_done(mission_id, skill)
    with store.locked(mission_id, store.MISSIONS_DIR):
        mission = store.get_mission(mission_id)
        if mission is None:
            raise KeyError(mission_id)
        pack = mission.get("practice", {})
        row = next((r for r in pack.get("skills", []) if r["skill"] == skill), None)
        if row is None:
            raise KeyError(skill)
        row["practised_at"] = row.get("practised_at") or store.now()
        store.save_mission(mission)
        return pack
