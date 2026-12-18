import pytest

from app.services import skills

# Rows copied from contrib/fiqz/71-skill-extraction/labelled_30_jobs.csv.
ROWS = [
    ("Build cross-platform mobile apps using Flutter and Dart and connect to REST APIs. Experience with Git and Firebase is a plus.",
     ["Dart", "Flutter", "REST API"], ["Firebase", "Git"]),
    ("Analyze sales and operational data using SQL, Excel, and PowerBI. Knowledge of Python or Tableau is preferred.",
     ["Excel", "Power BI", "SQL"], ["Python", "Tableau"]),
    ("Develop backend services with Python, FastAPI, and PostgreSQL. Docker and CI/CD experience would be an advantage.",
     ["FastAPI", "PostgreSQL", "Python"], ["CI/CD", "Docker"]),
    ("Create responsive web interfaces using HTML, CSS, JavaScript, and React. Familiarity with TypeScript is a bonus.",
     ["CSS", "HTML", "JavaScript", "React"], ["TypeScript"]),
]


@pytest.mark.parametrize(("text", "required", "nice"), ROWS)
def test_extract_splits_required_and_nice_to_have(text, required, nice):
    assert skills.extract(text) == {"required": required, "nice_to_have": nice}


def test_required_wins_when_a_skill_is_in_both_places():
    out = skills.extract("You must know SQL. SQL is a plus.")
    assert out == {"required": ["SQL"], "nice_to_have": []}


def test_extract_finds_nothing_in_plain_text():
    assert skills.extract("We are a friendly team near the beach.") == {"required": [], "nice_to_have": []}


def test_canonical_maps_spellings_and_keeps_unknown_names():
    assert skills.canonical(" PowerBI ") == "Power BI"
    assert skills.canonical("NodeJS") == "Node.js"
    assert skills.canonical("Basket weaving") == "Basket weaving"


def test_single_letter_skill_needs_a_capital_on_its_own():
    assert "C" in skills.names_in("Write firmware in C.")
    assert "C" not in skills.names_in("Join the c-suite and take vitamin c.")
