import csv
import io

from app.db import supabase as db
from app.services import exports


def read(text):
    return list(csv.reader(io.StringIO(text)))


def test_cells_cannot_run_as_formulas():
    out = read(exports.to_csv(["A", "B"], [["=HYPERLINK(\"x\")", "+60 12"], [None, "Plain"]]))
    assert out == [["A", "B"], ["'=HYPERLINK(\"x\")", "'+60 12"], ["", "Plain"]]


def test_admin_export_reads_table_and_records_it(monkeypatch):
    calls = []
    monkeypatch.setattr(db, "select", lambda table, **p: calls.append((table, p)) or [
        {"id": "j1", "title": "Data Clerk", "status": "published", "companies": {"name": "Demo Co"}}])
    monkeypatch.setattr(db, "rpc", lambda name, **kw: calls.append((name, kw)))
    out = exports.admin_export("jobs", "admin-1")
    rows = read(out["csv"])
    assert rows[0][:3] == ["Job ID", "Title", "Company"] and rows[1][:4] == ["j1", "Data Clerk", "Demo Co", "published"]
    assert out["rows"] == 1 and out["file"].startswith("careerbridge-jobs-") and out["file"].endswith(".csv")
    assert calls[0][0] == "jobs" and calls[0][1]["limit"] == "5000"
    assert calls[1] == ("record_export", {"actor": "admin-1", "kind": "jobs", "row_count": 1})


def test_every_admin_kind_has_matching_headers(monkeypatch):
    monkeypatch.setattr(db, "rpc", lambda name, **kw: None)
    for kind, (_, _, headers, read_row) in exports.ADMIN.items():
        monkeypatch.setattr(db, "select", lambda table, **p: [{"id": "x", "job_id": "j", "title": "T"}])
        assert len(read_row({"id": "x"})) == len(headers), kind
        assert exports.admin_export(kind, "a")["rows"] == 1


def test_company_export_uses_applicant_names(monkeypatch):
    calls = []
    monkeypatch.setattr(db, "select", lambda table, **p: calls.append(p) or [{"id": "a1", "status": "interview"}])
    monkeypatch.setattr(exports.store, "applicant_names",
                        lambda rows, company: [dict(rows[0], applicant_name="Aina", job_title="Data Clerk")])
    monkeypatch.setattr(db, "rpc", lambda name, **kw: calls.append((name, kw)))
    out = exports.company_applicants("c1", "hr-1")
    assert read(out["csv"])[1][:4] == ["a1", "Aina", "Data Clerk", "interview"]
    assert calls[0]["jobs.company_id"] == "eq.c1"
    assert calls[1] == ("record_export", {"actor": "hr-1", "kind": "company_applicants", "row_count": 1, "company": "c1"})


def test_job_report_export_adds_job_titles(monkeypatch):
    def select(table, **p):
        if table == "job_reports":
            return [{"id": "r1", "job_id": "j1", "reason": "asks_for_money", "status": "open"}]
        assert p["id"] == "in.(j1)"
        return [{"id": "j1", "title": "Easy Online Job"}]

    monkeypatch.setattr(db, "select", select)
    monkeypatch.setattr(db, "rpc", lambda name, **kw: None)
    assert read(exports.admin_export("job_reports", "a")["csv"])[1][:3] == ["r1", "Easy Online Job", "asks_for_money"]
