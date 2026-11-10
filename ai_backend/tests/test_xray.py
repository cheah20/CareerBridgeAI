from types import SimpleNamespace

import numpy as np

from app.services import resume_text
from app.services.layout import Box, layout_problems
from app.services.xray import prepare
from tests.test_resume_text import make_text_pdf


def test_xray_keeps_pages_and_exact_skill_proof():
    data = make_text_pdf(["Skills: Python and SQL", "Experience includes data analysis and reporting"])
    result = prepare(data, {"profile": {"skills": ["Python", "Java", "Py"]}})
    assert len(result["pages"]) == 1
    assert result["pages"][0]["image"]
    assert result["proofs"][0]["line"] == "Skills: Python and SQL"
    assert result["proofs"][1]["page"] is None
    assert result["proofs"][2]["page"] is None


def test_ocr_keeps_boxes_confidence_and_order(monkeypatch):
    output = SimpleNamespace(txts=["SQL", "Python"], scores=[0.7, 0.98],
                             boxes=[[[20, 40], [100, 40], [100, 60], [20, 60]],
                                    [[20, 10], [100, 10], [100, 30], [20, 30]]])
    monkeypatch.setattr(resume_text, "_get_ocr", lambda: lambda image: output)
    text, scores, boxes = resume_text._ocr(np.zeros((100, 200, 3)))
    assert text.index("Python") < text.index("SQL")
    assert scores == [0.7, 0.98]
    assert boxes[0] == {"x0": 0.1, "y0": 0.4, "x1": 0.5, "y1": 0.6, "text": "SQL", "confidence": 0.7}


def test_layout_warnings_have_clean_counterexample():
    assert layout_problems([Box(0, 0, 100, 10, "a"), Box(0, 20, 100, 30, "b")]) == []
    assert "overlaps" in layout_problems([Box(0, 0, 100, 10, "a"), Box(20, 0, 80, 10, "b")])[0]
    assert "columns" in layout_problems([Box(0, 0, 40, 10, "a"), Box(80, 0, 120, 10, "b")])[0]


def test_saved_page_details_are_kept_without_another_ocr_pass(monkeypatch):
    from app.services import xray

    data = make_text_pdf(["Skills: Python and SQL", "Experience includes data analysis and reporting"])
    page = {"number": 1, "text": "Original SQL", "boxes": [], "confidence": 0.75}
    entry = {"file": {"page_details": [page], "method": "pdf-ocr", "warnings": []}, "profile": {"skills": ["SQL"]}}

    def no_extract(data):
        raise AssertionError("saved extraction must stay unchanged")

    monkeypatch.setattr(xray, "extract_text", no_extract)
    result = prepare(data, entry)
    assert result["pages"][0]["text"] == "Original SQL"
    assert result["pages"][0]["confidence"] == 0.75
    assert result["method"] == "pdf-ocr"
    assert "image" not in page


def test_rejection_inputs_refuse_free_text_and_missing_reasons():
    import pytest
    from pydantic import ValidationError

    from app.schemas.jobs import StatusChange
    from app.services.rejection import ADVICE, RejectionReason

    for reason in RejectionReason:
        assert StatusChange(status="rejected", rejection_reason=reason).rejection_reason == reason
        assert ADVICE[reason]
    for fields in ({"status": "rejected"}, {"status": "rejected", "rejection_reason": "unapproved words"},
                   {"status": "rejected", "rejection_reason": "skills", "note": "private words"},
                   {"status": "hired", "rejection_reason": "skills"}):
        with pytest.raises(ValidationError):
            StatusChange(**fields)
    assert StatusChange(status="under_review").rejection_reason is None
