"""CSV report exports for admins and recruiters."""

import csv
import io
from datetime import UTC, datetime

from app.db import recruiter_store as store
from app.db import supabase as db

MAX_ROWS = "5000"

# kind: (table, columns asked from the database, CSV headers, how to read each row)
ADMIN = {
    "users": ("profiles", "id,full_name,email,role,account_status,created_at",
              ["User ID", "Name", "Email", "Role", "Status", "Joined"],
              lambda r: [r["id"], r.get("full_name"), r.get("email"), r.get("role"), r.get("account_status"),
                         r.get("created_at")]),
    "companies": ("companies", "id,name,registration_no,industry,location,verification_status,created_at",
                  ["Company ID", "Name", "Registration no", "Industry", "Location", "Verification", "Joined"],
                  lambda r: [r["id"], r.get("name"), r.get("registration_no"), r.get("industry"), r.get("location"),
                             r.get("verification_status"), r.get("created_at")]),
    "jobs": ("jobs", "id,title,status,work_type,work_mode,published_at,application_deadline,created_at,companies(name)",
             ["Job ID", "Title", "Company", "Status", "Work type", "Work mode", "Published", "Closing date", "Created"],
             lambda r: [r["id"], r.get("title"), (r.get("companies") or {}).get("name"), r.get("status"),
                        r.get("work_type"), r.get("work_mode"), r.get("published_at"), r.get("application_deadline"),
                        r.get("created_at")]),
    "applications": ("applications", "id,status,applied_at,jobs(title,companies(name))",
                     ["Application ID", "Job", "Company", "Status", "Applied"],
                     lambda r: [r["id"], (r.get("jobs") or {}).get("title"),
                                ((r.get("jobs") or {}).get("companies") or {}).get("name"), r.get("status"),
                                r.get("applied_at")]),
    "ai_usage": ("agent_runs", "id,agent,status,model_calls,started_at,finished_at",
                 ["Run ID", "AI helper", "Status", "Model calls", "Started", "Finished"],
                 lambda r: [r["id"], r.get("agent"), r.get("status"), r.get("model_calls"), r.get("started_at"),
                            r.get("finished_at")]),
    "job_reports": ("job_reports", "id,job_id,reason,status,created_at,handled_at",
                    ["Report ID", "Job", "Reason", "Status", "Reported", "Handled"],
                    lambda r: [r["id"], r.get("job_title"), r.get("reason"), r.get("status"),
                               r.get("created_at"), r.get("handled_at")]),
}
ORDER = {"profiles": "created_at.desc", "companies": "created_at.desc", "jobs": "created_at.desc",
         "applications": "applied_at.desc", "agent_runs": "started_at.desc", "job_reports": "created_at.desc"}


def cell(value) -> str:
    text = "" if value is None else str(value)
    # Spreadsheets run cells that start with these signs as formulas.
    return "'" + text if text[:1] in ("=", "+", "-", "@", "\t", "\r") else text


def to_csv(headers: list[str], rows: list[list]) -> str:
    out = io.StringIO()
    writer = csv.writer(out, lineterminator="\r\n")
    writer.writerow(headers)
    writer.writerows([[cell(v) for v in row] for row in rows])
    return out.getvalue()


def _result(name: str, headers: list[str], rows: list[list]) -> dict:
    day = datetime.now(UTC).date().isoformat()
    return {"file": f"careerbridge-{name}-{day}.csv", "rows": len(rows), "csv": to_csv(headers, rows)}


def admin_export(kind: str, actor: str) -> dict:
    table, columns, headers, read = ADMIN[kind]
    found = db.select(table, select=columns, order=f"{ORDER[table]},id", limit=MAX_ROWS)
    if kind == "job_reports" and found:
        titles = {j["id"]: j["title"] for j in db.select(
            "jobs", id=f"in.({','.join(sorted({r['job_id'] for r in found}))})", select="id,title")}
        found = [r | {"job_title": titles.get(r["job_id"])} for r in found]
    rows = [read(r) for r in found]
    db.rpc("record_export", actor=actor, kind=kind, row_count=len(rows))
    return _result(kind.replace("_", "-"), headers, rows)


def company_applicants(company, actor: str) -> dict:
    rows = db.select("applications", **{"jobs.company_id": f"eq.{company}"},
                     select=store.APPLICATION_COLUMNS + ",jobs!inner(company_id)",
                     order="applied_at.desc,id", limit=MAX_ROWS)
    named = store.applicant_names(rows, company)
    out = [[r["id"], r.get("applicant_name"), r.get("job_title"), r.get("status"), r.get("applied_at"),
            r.get("interview_at")] for r in named]
    db.rpc("record_export", actor=actor, kind="company_applicants", row_count=len(out), company=str(company))
    return _result("applicants", ["Application ID", "Applicant", "Job", "Status", "Applied", "Interview"], out)
