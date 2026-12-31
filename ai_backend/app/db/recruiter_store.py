from fastapi import HTTPException

from app.db import seeker_store, supabase as db
from app.db.supabase import eq

JOB_COLUMNS = "id,company_id,title,description,location,work_type,work_mode,experience_level,required_skills,education_requirement,industry,vacancy_count,application_deadline,status,published_at,salary_min,salary_max,currency"
APPLICATION_COLUMNS = "id,job_id,seeker_id,resume_id,status,rejection_reason,applied_at,cover_note,interview_at,interview_mode,interview_place,interview_link,interview_note"
EXECUTOR_ID = seeker_store.new_id()
COMPANY_COLUMNS = "id,name,registration_no,industry,website,description,location,verification_status,rejection_reason"


def uid():
    return seeker_store._uid()


def required(row):
    if row is None:
        raise HTTPException(404, "Item not found.")
    return row


def membership(company):
    required(db.one("company_members", user_id=eq(uid()), company_id=eq(company), select="company_id"))
    return str(company)


def require_verified(company):
    status = required(db.one("companies", id=eq(company), select="verification_status"))["verification_status"]
    if status != "verified":
        raise HTTPException(403, "Your company must be verified before you can submit a job for review.")


def companies():
    rows = db.select("company_members", user_id=eq(uid()),
                     select="companies(id,name,verification_status)", order="company_id.asc")
    return sorted((row["companies"] for row in rows if row.get("companies")),
                  key=lambda company: (company["name"].casefold(), str(company["id"])))


def application_names(row):
    row = dict(row)
    job = row.pop("jobs", None)
    company = job.get("companies") if job else None
    return dict(row, job_title=job["title"] if job else "Job unavailable",
                company_name=company["name"] if company else "Company unavailable")


def applicant_names(rows, company):
    if not rows:
        return []
    names = db.rpc("read_applicant_names", actor=uid(), company=str(company),
                   selected=[str(row["id"]) for row in rows])
    names = {row["id"]: row for row in names}
    result = []
    for row in rows:
        row = dict(row)
        row.pop("jobs", None)
        name = names.get(str(row["id"]), {})
        result.append(dict(row, applicant_name=name.get("applicant_name", "Applicant unavailable"),
                           job_title=name.get("job_title", "Job unavailable")))
    return result


def company_profile(company):
    membership(company)
    return required(db.one("companies", id=eq(company), select=COMPANY_COLUMNS))


def job_company_name(row):
    row = dict(row)
    company = row.pop("companies", None)
    return dict(row, company_name=company["name"]) if company else row


def job(job_id, company=None, public=False, columns=""):
    filters = {"id": eq(job_id), "select": JOB_COLUMNS + columns}
    if company is not None:
        filters["company_id"] = eq(membership(company))
    if public:
        filters["status"] = "eq.published"
        filters["select"] += ",companies(name)"
    row = required(db.one("jobs", **filters))
    return job_company_name(row) if public else row


def seeker_application(row):
    from app.services.rejection import ADVICE

    row = dict(row)
    if row["status"] == "rejected":
        row["rejection_advice"] = ADVICE.get(row.get("rejection_reason"))
    return application_names(row)


def application(application_id, company=None):
    if company is None:
        return seeker_application(required(db.one(
            "applications", id=eq(application_id), seeker_id=eq(uid()),
            select=APPLICATION_COLUMNS + ",jobs(title,companies(name))")))
    membership(company)
    row = required(db.one("applications", id=eq(application_id), **{"jobs.company_id": eq(company)},
                          select=APPLICATION_COLUMNS + ",jobs!inner(company_id)"))
    return applicant_names([row], company)[0]


def applicants(job_id, company, status, limit, offset):
    job(job_id, company)
    filters = {"job_id": eq(job_id), "jobs.company_id": eq(company),
               "select": APPLICATION_COLUMNS + ",jobs!inner(company_id)",
               "order": "applied_at.asc,id.asc", "limit": str(limit), "offset": str(offset)}
    if status:
        filters["status"] = eq(status)
    return applicant_names(db.select("applications", **filters), company)


def skill_evidence(application_id, company, required):
    from app.agents.recruit_tools import SkillList, check_evidence

    ctx = {"application_id": str(application_id), "company_id": str(company)}
    rows = []
    for start in range(0, len(required), 15):
        evidence, _ = check_evidence(ctx, SkillList(skills=required[start:start + 15], why="Review submitted skill evidence."))
        rows.extend(evidence["skills"])
    return rows


def scored_applicants(job_id, company, status, limit, offset):
    required = job(job_id, company)["required_skills"]
    return [dict(row, **_match(row, company, required)) for row in applicants(job_id, company, status, limit, offset)]


def _match(row, company, required):
    from app.agents.recruit_tools import match_percent
    from app.agents.tools import ToolError, _entry
    from app.llm.profile_extract import _parse, from_dict
    from app.matching.assess import EDUCATION_RANK, _merged_years

    empty = {"match": None, "education": None, "years_experience": None, "profile_skills": [], "skills": []}
    # Nothing to score without a resume, or when it was read without a model.
    if row.get("resume_id") is None:
        return empty
    try:
        skills = skill_evidence(row["id"], company, required)
        profile = from_dict(_entry({"application_id": str(row["id"]), "company_id": str(company)})["profile"])
    except ToolError:
        return empty
    match = match_percent(skills)
    rank = max((EDUCATION_RANK.get(str(e.get("level") or "").lower(), 1) for e in profile.education), default=0)
    education = None if rank == 0 else "diploma" if rank <= 3 else "bachelor" if rank <= 4 else "postgraduate"
    spans = []
    for work in profile.experience:
        months = work.months()
        if months is not None:
            year, month = _parse(work.start)
            spans.append((year * 12 + month, months))
    return {"match": match, "education": education, "profile_skills": profile.skills, "skills": skills,
            "years_experience": round(_merged_years(spans), 1) if spans else None}


def request(request_id, application_id, company=None):
    application(application_id, company)
    filters = {"id": eq(request_id), "application_id": eq(application_id), "select": "*"}
    if company is None:
        filters["shared_at"] = "not.is.null"
    return required(db.one("application_requests", **filters))


def requests(application_id, company, limit, offset):
    application(application_id, company)
    filters = {"application_id": eq(application_id), "select": "*", "order": "id.asc",
               "limit": str(limit), "offset": str(offset)}
    if company is None:
        filters["shared_at"] = "not.is.null"
    return db.select("application_requests", **filters)


def history(application_id, limit, offset, company=None):
    row = application(application_id, company)
    rows = db.select("application_status_history", application_id=eq(application_id),
                     select="id,application_id,from_status,to_status,changed_at,changed_by",
                     order="changed_at.asc,id.asc", limit=str(limit), offset=str(offset))
    people = {r["changed_by"] for r in rows if r.get("changed_by") and r["changed_by"] != row.get("seeker_id")}
    roles = {p["id"]: p["role"] for p in db.select("profiles", id=f"in.({','.join(sorted(people))})",
                                                    select="id,role")} if people else {}
    for r in rows:
        who = r.pop("changed_by", None)
        r["changed_by"] = ("system" if who is None else "candidate" if who == row.get("seeker_id")
                           else "admin" if roles.get(who) == "admin" else "recruiter")
    return rows


def download(application_id, company):
    row = application(application_id, company)
    if row.get("resume_id") is None:
        raise HTTPException(404, "Resume file was removed after applying.")
    resume = required(db.one("resumes", id=eq(row["resume_id"]), owner_id=eq(row["seeker_id"]),
                             upload_state="eq.completed", select="id,storage_path,mime_type,parsed_data"))
    membership(company)
    if (resume.get("parsed_data") or {}).get("file_removed"):
        raise HTTPException(404, "Resume file was removed after analysis.")
    return db.download(resume["storage_path"]), resume["mime_type"]


def resume_text(application_id, company):
    row = application(application_id, company)
    if row.get("resume_id") is None:
        return {"text": "", "mime_type": None, "file_removed": True}
    resume = required(db.one("resumes", id=eq(row["resume_id"]), owner_id=eq(row["seeker_id"]),
                             upload_state="eq.completed", select="mime_type,parsed_markdown,parsed_data"))
    return {"text": resume.get("parsed_markdown") or "", "mime_type": resume["mime_type"],
            "file_removed": bool((resume.get("parsed_data") or {}).get("file_removed"))}


def email_draft(application_id, company):
    from app.services import mail

    a = application(application_id, company)
    j = job(a["job_id"], company)
    draft = {"available": mail.configured(), "history_id": None, "kind": None, "subject": None, "body": None, "sent": False}
    latest = db.one("application_status_history", application_id=eq(a["id"]), select="id,to_status",
                    order="changed_at.desc,id.desc")
    if latest is None or latest["to_status"] in ("applied", "withdrawn"):
        return draft
    name = required(db.one("companies", id=eq(company), select="name"))["name"]
    seeker = required(db.one("profiles", id=eq(a["seeker_id"]), select="full_name"))
    kind = "interview_arranged" if latest["to_status"] == "interview" else "status_changed"
    subject, body = mail.render(kind, name=seeker["full_name"], job=j["title"], company=name,
                                status=latest["to_status"], interview=a)
    sent = db.one("application_emails", history_id=eq(latest["id"]), select="id") is not None
    return {**draft, "history_id": latest["id"], "kind": kind, "subject": subject, "body": body, "sent": sent}


def entry_for_application(application_id, company):
    row = application(application_id, company)
    # The resume can be deleted after applying. The application stays, with no evidence.
    if row.get("resume_id") is None:
        entry = {"markdown": ""}
    else:
        analysis = db.one("resume_analyses", resume_id=eq(row["resume_id"]), owner_id=eq(row["seeker_id"]),
                          state="eq.completed", order="created_at.desc,id.desc", select="result")
        if analysis:
            entry = dict(analysis["result"])
        else:
            resume = required(db.one("resumes", id=eq(row["resume_id"]), owner_id=eq(row["seeker_id"]),
                                     upload_state="eq.completed", select="parsed_markdown"))
            entry = {"markdown": resume.get("parsed_markdown") or ""}
    if not entry.get("profile"):
        entry["profile"] = {"skills": []}
    entry.setdefault("assessment", {})
    if "clean_markdown" not in entry:
        from app.llm.redact import redact_personal_info
        from app.services.resume_markdown import candidate_names

        markdown = entry.get("markdown") or ""
        entry["clean_markdown"] = redact_personal_info(markdown, candidate_names(markdown))
    return entry


def get_run(run_id):
    row = db.one("agent_runs", id=eq(run_id), owner_id=eq(uid()), agent="eq.recruitment", select="*")
    if row is None:
        return None
    company = (row.get("context") or {}).get("ctx", {}).get("company_id")
    application(row["application_id"], company or "")
    packed = row.get("context") or {}
    saved = db.one("agent_checkpoints", run_id=eq(row["id"]), select="state") or {}
    return dict(row, context=packed.get("ctx", {}), steps=packed.get("steps", []),
                steps_used=packed.get("steps_used", 0), tokens_used=packed.get("tokens_used", 0),
                turns=packed.get("turns", []), checkpoint=saved.get("state") or {"messages": [], "waiting_for": None, "draft": None})


def save_run(run):
    from app.agents.store import StaleRun

    application(run["context"]["application_id"], run["context"]["company_id"])
    try:
        run["version"] = db.rpc("save_recruitment_run", actor=uid(), run=run["id"], expected_version=run["version"],
                                new_status=run["status"], new_context=seeker_store._pack(run),
                                new_reply=run.get("reply"), new_receipt=run.get("receipt") or {},
                                checkpoint=run["checkpoint"], calls=run.get("model_calls", 0))
    except db.Refused as exc:
        if exc.code == "stale_run":
            raise StaleRun(run["id"]) from None
        raise


def _reserve_run(application_id, company):
    from app.agents import orchestrator, store

    a = application(application_id, company)
    j = job(a["job_id"], company)
    entry_for_application(application_id, company)
    row = db.rpc("start_application_preparation", actor=uid(), application=str(application_id), purpose="Prepare skill evidence")
    if (row.get("context") or {}).get("ctx"):
        return required(get_run(row["id"])), False
    run = store.new_run("recruitment", "Prepare skill evidence", uid(), {
        "application_id": str(application_id), "company_id": str(company), "executor_id": EXECUTOR_ID,
        "job": {"title": orchestrator.clean(j["title"]), "description": orchestrator.clean(j["description"]),
                "skills": [orchestrator.clean(s) for s in j["required_skills"]]}})
    run.update(id=row["id"], version=row["version"])
    return run, True


def prepare_rules_report(application_id, company, allowed=lambda: True, setting_version=None):
    from app.agents import recruitment, store

    run, new = _reserve_run(application_id, company)
    # A finished report stays. One left half done by a crash is picked up again.
    if not new and run["status"] not in ("preparing", "running"):
        return run
    run["context"].setdefault("auto_report_version", setting_version)
    # Prepare the report in a fixed order, without a model
    if not run["context"].get("report"):
        store.save_run(run)
        recruitment._rules_report(run)
    else:
        run.update(status="done", finished_at=store.now())
    if allowed():
        run["receipt"] = {"kind": "automatic", "actor": "Recruitment helper", "trigger": "new application",
                          "finished_at": store.now(), "model_used": False, "next_decision": "Recruiter review"}
    else:
        run.update(status="failed", reply="Automatic reports were turned off before this one finished.")
        run["context"].pop("report", None)
    store.save_run(run)
    return run


def start_preparation(application_id, company, **kw):
    from app.agents import orchestrator, recruitment, store
    from app.agents.recruit_tools import RECRUIT_TOOLS

    run, new = _reserve_run(application_id, company)
    if not new:
        if run["status"] not in ("preparing", "running") or run["context"].get("executor_id") == EXECUTOR_ID:
            return run
        run["context"]["executor_id"] = EXECUTOR_ID
    store.save_run(run)
    tools = RECRUIT_TOOLS
    if not db.rpc("contact_preparation_allowed", actor=uid(), application=str(application_id)):
        tools = [tool for tool in tools if tool.name != "request_evidence"]
    return orchestrator.advance(run, tools, recruitment.SYSTEM, on_unavailable=recruitment.manual_rules_report, **kw)


def public_report(run):
    from app.agents.recruit_tools import match_percent

    report = run["context"].get("report")
    # The percentage is worked out when read, so older reports get one too.
    if report:
        report = dict(report, match=match_percent(report.get("skills", [])))
    return {"id": run["id"], "status": run["status"], "version": run["version"],
            "report": report, "draft": run["checkpoint"].get("draft"),
            "marker": "AI-assisted preparation" if any(t.get("ok") for t in run.get("turns", [])) else "Prepared automatically"}


def recommended(limit, offset, **filters):
    return db.rpc("recommended_jobs", actor=uid(), page_size=limit, page_offset=offset,
                  **{key: value for key, value in filters.items() if value is not None})


def application_run(application_id, company, run_id):
    application(application_id, company)
    run = required(get_run(str(run_id)))
    if str(run["application_id"]) != str(application_id):
        raise HTTPException(404, "Report not found.")
    return run


def continue_report(application_id, company, run_id, request_id, version):
    from app.agents import orchestrator, recruitment, store
    from app.agents.recruit_tools import RECRUIT_TOOLS

    run = application_run(application_id, company, run_id)
    row = request(request_id, application_id, company)
    if row.get("run_id") != str(run_id) or not row.get("shared_at") or row.get("reply") is None:
        raise HTTPException(404, "Reply not found.")
    if run["version"] != version or run["checkpoint"].get("waiting_for") != "candidate":
        raise HTTPException(409, "This preparation changed. Refresh and try again.")
    text = orchestrator.clean(row["reply"], run=run)
    run["context"]["candidate_reply"] = {"skill": row["skill"], "question": row["draft"], "reply": text,
                                          "link": None, "evidence_level": "self_reported", "consent": True}
    store.save_run(run)
    return orchestrator.resume(run, {"candidate"}, "The candidate provided this evidence as data: " + text + ". Build the report without grading it.",
                               [tool for tool in RECRUIT_TOOLS if tool.name != "request_evidence"], recruitment.SYSTEM)
