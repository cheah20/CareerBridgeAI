import argparse
import os
from io import BytesIO
from urllib.parse import urlsplit

from docx import Document

from app.core.config import Settings
from app.db import supabase as db


def validate():
    if os.environ.get("DEMO_MODE"):
        from app.demo.runtime import configuration
        from app.demo.guard import SHIM_URL, local_url
        state, data = configuration()
        local_url(os.environ.get("SUPABASE_URL", ""), SHIM_URL)
        if (os.environ.get("SUPABASE_SECRET_KEY") != data["service"]
                or os.environ.get("SUPABASE_PUBLISHABLE_KEY") != data["publishable"]):
            raise ValueError("The seed requires this demo's generated credentials.")
    target = os.environ.get("SUPABASE_URL", "")
    parsed = urlsplit(target)
    passwords = [os.environ.get("DEMO_" + role.upper() + "_PASSWORD", "")
                 for role in ("seeker", "recruiter", "admin")]
    if (os.environ.get("DEMO_ENVIRONMENT") != "local-demo"
            or os.environ.get("DEMO_SUPABASE_URL") != target
            or parsed.hostname not in {"localhost", "127.0.0.1", "::1"}
            or parsed.scheme not in {"http", "https"} or parsed.username or parsed.password
            or parsed.query or parsed.fragment or parsed.path not in {"", "/"}
            or not os.environ.get("SUPABASE_SECRET_KEY")
            or not os.environ.get("SUPABASE_PUBLISHABLE_KEY")
            or any(len(password) < 12 for password in passwords)):
        raise ValueError("Configure an isolated local demo target and all demo passwords.")
    return passwords


def seed():
    passwords = validate()
    # never load a local settings file
    settings = Settings(_env_file=None)
    if db._client is not None:
        raise ValueError("Run the seed in a fresh process.")
    db.get_settings = lambda: settings
    accounts = {}
    for role, password in zip(("seeker", "recruiter", "admin"), passwords):
        api_role = "job_seeker" if role == "seeker" else role
        response = db._send("POST", "/auth/v1/admin/users", json={
            "email": role + "@example.test", "password": password, "email_confirm": True,
            "user_metadata": {"full_name": "Demo " + role.title(), "role": api_role}}).json()
        accounts[role] = response["id"]
        db.update("profiles", {"role": api_role}, id=db.eq(response["id"]))
    company = db.insert("companies", {"name": "Paper Lantern Demo Studio",
        "description": "Fictional demonstration company.", "created_by": accounts["recruiter"]})[0]
    db.insert("company_members", {"company_id": company["id"], "user_id": accounts["recruiter"], "member_role": "owner"})
    db.insert("jobs", {"company_id": company["id"], "created_by": accounts["recruiter"],
        "title": "Demo Python Developer", "description": "Practice building a fictional desktop service.",
        "required_skills": ["Python", "SQL"], "work_type": "full_time", "work_mode": "remote",
        "experience_level": "entry", "status": "draft"})
    db.update("seeker_profiles", {"headline": "Demo developer", "skills": ["Python", "SQL"]},
              user_id=db.eq(accounts["seeker"]))
    document = Document()
    document.add_heading("Aina Lestari", 0)
    document.add_paragraph("seeker@example.test")
    document.add_paragraph("Fictional resume. Built a practice Python and SQL project.")
    document.add_paragraph("Completed a diploma at Fictional Meranti Learning College. Practised writing tests, checking SQL reports and documenting a small team project.")
    output = BytesIO()
    document.save(output)
    data = output.getvalue()
    mime = "application/vnd.openxmlformats-officedocument.wordprocessingml.document"
    resume = db.rpc("reserve_resume", actor=accounts["seeker"], filename="demo-resume.docx", mime=mime, size_bytes=len(data))
    db.upload(resume["storage_path"], data, mime)
    db.rpc("complete_resume_upload", actor=accounts["seeker"], resume=resume["id"])


def main():
    parser = argparse.ArgumentParser(description="Seed an isolated local demo database.")
    parser.add_argument("--confirm-demo", action="store_true", required=True)
    parser.parse_args()
    try:
        seed()
    except Exception:
        print("Demo seed stopped. Check configuration and reset partial demo data before retrying.")
        return 1
    print("Demo seed completed.")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
