import re
import zlib

import numpy as np
import pytest

from app.agents import recruit_tools
from app.agents.recruit_tools import SkillList, check_evidence, match_percent
from app.core.config import get_settings
from app.llm.profile_extract import from_dict
from app.matching import semantic
from app.matching.assess import assess
from app.matching.roles import find_role

JOBS = [{"title": "Admin Clerk", "organisation": "Fictional Sinar Trading", "start": "2023-01", "end": "2025-06",
         "type": "full-time", "highlights": ["Answered customer calls and handled complaints at the front desk",
                                             "Prepared monthly sales reports using spreadsheets"]}]
TEXT = ("## Experience\n- Answered customer calls and handled complaints at the front desk\n"
        "- Prepared monthly sales reports using spreadsheets\n## Skills\nCanva, Word, typing\n")


def person(jobs=JOBS, skills=("Canva",)):
    return from_dict({"headline": None, "skills": list(skills), "soft_skills": [], "experience": jobs,
                      "education": [{"level": "Diploma", "field": "Business Administration"}],
                      "certifications": [], "languages": [], "uncertain": []})


class WordEncoder:
    """Bag of hashed words, enough to test the plumbing without the model file."""

    threshold = 0.2

    def vectors(self, texts):
        out = np.zeros((len(texts), 512))
        for i, text in enumerate(texts):
            for word in re.findall(r"[a-z]+", text.lower()):
                out[i, zlib.crc32(word[:5].encode()) % 512] += 1
        return out / np.maximum(np.linalg.norm(out, axis=1, keepdims=True), 1e-9)


@pytest.fixture
def settings(monkeypatch, tmp_path):
    def use(on=False, credit=0.0, model=True):
        monkeypatch.setenv("SKILL_CLOSE_MATCH", str(on).lower())
        monkeypatch.setenv("SKILL_CLOSE_MATCH_CREDIT", str(credit))
        (tmp_path / "model.onnx").write_bytes(b"") if model else (tmp_path / "model.onnx").unlink(missing_ok=True)
        monkeypatch.setattr(semantic, "MODEL_DIR", tmp_path)
        monkeypatch.setattr(semantic, "_load", WordEncoder)
        get_settings.cache_clear()
    yield use
    get_settings.cache_clear()


def test_off_by_default_and_without_model(settings):
    settings()
    assert semantic.encoder() is None
    assert semantic.close_matches(["Customer service"], person(), TEXT) == {}
    settings(on=True, model=False)
    assert semantic.encoder() is None


def test_flag_off_keeps_scores_and_rows_as_before(settings, monkeypatch):
    role = find_role("Admin Executive")
    settings()
    off = assess(person(), TEXT, role, "junior").to_dict()
    monkeypatch.setattr(semantic, "close_matches", lambda *a: {})
    assert assess(person(), TEXT, role, "junior").to_dict() == off
    assert all("related" not in row for row in off["skills_detail"])


def test_close_match_is_shown_but_not_scored_unless_a_credit_is_set(settings):
    role = find_role("Admin Executive")
    settings()
    base = assess(person(), TEXT, role, "junior")
    settings(on=True)
    shown = assess(person(), TEXT, role, "junior")
    related = [row for row in shown.skills_detail if "related" in row]
    assert related and all(row["found"] is None for row in related)
    assert shown.score == base.score and shown.core_missing == base.core_missing
    settings(on=True, credit=0.5)
    assert assess(person(), TEXT, role, "junior").score > base.score


def test_recruiter_rows_carry_the_close_match(settings, monkeypatch):
    entry = {"profile": person().to_dict(), "clean_markdown": TEXT}
    monkeypatch.setattr(recruit_tools, "_entry", lambda ctx: entry)
    skills = SkillList(skills=["Customer service", "Payroll"], why="test")
    settings()
    before, _ = check_evidence({}, skills)
    assert all("related" not in r for r in before["skills"])
    settings(on=True)
    after, _ = check_evidence({}, skills)
    rows = {r["skill"]: r for r in after["skills"]}
    assert rows["Customer service"]["evidence_level"] == "missing"
    assert rows["Customer service"]["related"]["text"] == "Answered customer calls and handled complaints at the front desk"
    assert "related" not in rows["Payroll"]
    assert match_percent(after["skills"]) == match_percent(before["skills"]) == 0
    settings(on=True, credit=0.5)
    assert match_percent(after["skills"]) == 25


def test_snippets_split_lists_and_skip_names_and_short_items():
    md = "## Skills\nTools: Excel, Power BI, Google Data Studio\n- Led a team of five [NAME]\n- Built REST APIs with FastAPI. Wrote tests."
    lines = [t for _, t in semantic.snippets(person(jobs=[], skills=["Python"]), md)]
    assert "Google Data Studio" in lines and "Built REST APIs with FastAPI" in lines
    assert "Excel" in lines and "Python" in lines
    assert "Led a team of five" in lines
    assert semantic.neutral("Mrs. [NAME] trained her team and his interns") == "trained their team and their interns"


MODEL = semantic.MODEL_DIR
needs_model = pytest.mark.skipif(not (MODEL / "model.onnx").exists(), reason="model not downloaded")


@pytest.fixture(scope="module")
def model():
    return semantic.Encoder(MODEL)


@needs_model
def test_names_gender_and_race_words_change_nothing(settings, monkeypatch):
    from app.services.resume_markdown import without_personal_details

    settings(on=True)
    monkeypatch.setattr(semantic, "MODEL_DIR", MODEL)
    monkeypatch.setattr(semantic, "_load", lambda: semantic.Encoder(MODEL))
    skills = ["Customer service", "Social media marketing", "Accounting", "Malay language", "Mandarin",
              "Tamil language", "Graphic design"]
    lines = ["{n} managed Instagram and TikTok accounts for {p} family cafe",
             "Prepared journal entries and bank reconciliations; {s} also trained new clerks",
             "Answered customer calls and handled complaints at the counter"]
    results = []
    for n, p, s in [("Ahmad bin Ali", "his", "he"), ("Tan Mei Ling", "her", "she"), ("Priya a/p Raju", "her", "she"),
                    ("Nurul Aina binti Hassan", "her", "she"), ("Alex Wong", "their", "they")]:
        text = [x.format(n=n, p=p, s=s) for x in lines]
        md = without_personal_details(f"# {n}\n\n## Experience\n" + "\n".join("- " + x for x in text))
        assert n not in md and "[NAME]" in md
        jobs = [dict(JOBS[0], highlights=[x[2:] for x in md.split("\n") if x.startswith("- ")])]
        results.append(semantic.close_matches(skills, person(jobs=jobs, skills=()), md))
    assert results[0] and all(r == results[0] for r in results)
    assert not {"Malay language", "Mandarin", "Tamil language"} & set(results[0])


def test_short_names_and_shared_words():
    assert semantic.guarded("C++") and semantic.guarded("R") and semantic.guarded("Go") and semantic.guarded("C#")
    assert not semantic.guarded("Docker") and not semantic.guarded("SQL")
    assert semantic.without_shared_words("Dock operations at Port Klang", "Docker") == "operations at Port Klang"
    assert semantic.without_shared_words("Set up video conferencing", "Video editing") == "Set up conferencing"
    assert semantic.without_shared_words("Built REST APIs with FastAPI", "Backend development") is None


def test_guarded_names_never_get_a_close_match(settings):
    settings(on=True)
    md = "## Experience\n- Wrote C programs and C# games for class"
    assert semantic.close_matches(["C++", "R"], person(jobs=[], skills=()), md) == {}


@needs_model
@pytest.mark.parametrize("skill, text, ok", [
    ("Backend development", "Built REST APIs with FastAPI", True),
    ("Microsoft Excel", "Prepared monthly sales reports using spreadsheets", True),
    ("Customer service", "Handled customer enquiries and complaints at the counter", True),
    ("Accounting", "Prepared journal entries and bank reconciliations", True),
    ("Docker", "Dock operations at Port Klang", False),
    ("Video editing", "Set up video conferencing for meetings", False),
    ("Microsoft Office", "Office administration and filing", False),
    ("C++", "C# games in Unity", False),
    ("Microsoft Power BI", "Advanced Excel pivot tables", False),
])
def test_known_close_and_false_matches(model, skill, text, ok):
    assert (semantic.judge(model, skill, [text]) is not None) == ok


@needs_model
@pytest.mark.parametrize("held_out", [False, True])
def test_close_matches_beat_the_first_version_on_labelled_pairs(model, held_out):
    from app.ml.skill_eval import HELD_OUT, PAIRS, load, predictions, scores

    rows = load(HELD_OUT if held_out else PAIRS)
    y = np.array([r["label"] for r in rows])
    out = predictions(rows, model)
    alone, first, now = (scores(out[k], y) for k in ("rules", "names only (first version)", "rules + close match"))
    assert now["precision"] > first["precision"] and now["recall"] > first["recall"]
    assert now["recall"] > alone["recall"] + 0.5
    added = out["close"] & ~out["rules"]
    # Lines the model adds are almost always right.
    assert (added & (y == 1)).sum() >= 0.95 * added.sum()


def test_api_rows_add_related_only_when_found():
    from app.schemas.jobs import SkillEvidence

    plain = {"skill": "SQL", "evidence_level": "missing", "proof": None, "source": None}
    close = dict(plain, related={"where": "Skills", "text": "Queried database tables for reports", "similarity": 0.45})
    assert SkillEvidence(**plain).model_dump() == plain
    assert SkillEvidence(**close).model_dump(mode="json")["related"]["similarity"] == 0.45
