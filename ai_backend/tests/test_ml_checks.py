import numpy as np

from app.ml.evaluate import expected_calibration_error, measure
from app.ml.fairness import flip_report, swap
from app.ml.my_resumes import KITS, build, resume
from app.ml.text_prep import clean_resume_text, drop_personal_details

ROW = {"name": "Nur Amirah binti Rahman", "group": "Malay", "gender": "Female", "seed": 3,
       "text": "Nur Amirah binti Rahman\nAccountant\nGender: Female\nRace: Malay\nReligion: Islam\n"
               "Bahasa Malaysia, English, Arabic (basic)\nFormer supervisors describe her as reliable; she led work."}


class KeywordModel:
    """Predicts Accountant unless the text mentions a race, to show flips are counted."""

    wants_raw_text = True
    classes_ = np.array(["Accountant", "Sales"])

    def predict_proba(self, texts):
        return np.array([[0.2, 0.8] if "Chinese" in t else [0.9, 0.1] for t in texts])


def test_swap_changes_only_personal_details():
    text = swap(ROW, "Chinese", "Male")
    assert "Teh Boon Kiat" in text and "Nur Amirah" not in text
    assert "Gender: Male" in text and "Race: Chinese" in text and "Religion: Buddhism" in text
    assert "Mandarin" in text and "describe him as reliable; he led" in text
    assert "Accountant" in text


def test_flip_report_counts_changed_suggestions():
    report = flip_report(KeywordModel(), [ROW])
    assert report["Chinese Male"]["flip_rate"] == 1.0
    assert report["Indian Female"]["flip_rate"] == 0.0
    assert "Malay Female" not in report and report["all"]["flip_rate"] == 2 / 5


def test_measure_merges_labels_and_scores_calibration():
    proba = np.array([[0.7, 0.2, 0.1], [0.6, 0.3, 0.1]])
    result = measure(["Database", "SQL Developer", "Sales"], proba, ["SQL Developer", "Sales"], merge=True)
    assert result["top1"] == 0.5 and result["top3"] == 1.0
    assert expected_calibration_error(np.array([1.0, 1.0]), np.array([True, False])) == 0.5


def test_personal_details_are_dropped():
    text = clean_resume_text("Gender: Female\nRace: Malay\nReligion: Islam\nSkills: race car design")
    assert drop_personal_details([text]) == ["skills race car design"]


def test_train_and_test_kits_share_no_names_or_seeds():
    for part in ("first", "family"):
        for group in KITS["train"][part]:
            train, test = KITS["train"][part][group], KITS["test"][part][group]
            names = lambda x: set(x[0] + x[1]) if isinstance(x, tuple) else set(x)
            assert not names(train) & names(test)
    assert not set(KITS["train"]["employers"]) & set(KITS["test"]["employers"])
    test_rows = build("test", 1)
    assert len({r["label"] for r in test_rows}) == 45
    assert resume("Sales", {"titles": ["A", "B"], "skills": ["x", "y"], "duties": ["d"]}, "test", 1)["job_title"] == "B"
