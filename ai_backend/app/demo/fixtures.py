import json
import os
import secrets
from datetime import UTC, date, datetime, timedelta
from io import BytesIO
from pathlib import Path

from app.demo.auth import Auth


ROLES = [
    ("Python Developer", "Information & Communication Technology", ["Python", "SQL"], "INFORMATION-TECHNOLOGY"),
    ("Junior Data Analyst", "Information & Communication Technology", ["SQL", "Excel"], "INFORMATION-TECHNOLOGY"),
    ("Customer Support Executive", "Call Centre & Customer Service", ["Communication", "Customer Service"], "BPO"),
    ("Accounts Assistant", "Accounting", ["Excel", "Bookkeeping"], "ACCOUNTANT"),
    ("Graphic Designer", "Design & Architecture", ["Design", "Illustration"], "DESIGNER"),
    ("Human Resources Executive", "Human Resources & Recruitment", ["Communication", "Recruitment"], "HR"),
    ("Digital Marketing Executive", "Marketing & Communications", ["Content Writing", "Analytics"], "DIGITAL-MEDIA"),
]
NAMES = ["Aina Lestari", "Daniel Rimba", "Mei Lin Senja", "Farid Bayu", "Kavita Embun", "Hakim Suria",
         "Sofia Meranti", "Arun Pelangi", "Nadia Bintang", "Wei Jun Awan", "Amira Purnama", "Ravi Cemara",
         "Hana Cempaka", "Zhi Wen Delima", "Iman Seruni", "Priya Kenari", "Adam Nilam", "Li Shan Seroja",
         "Yasmin Ranting", "Dev Angsana", "Sara Kasturi", "Jun Hao Melur", "Irfan Mentari", "Mira Kencana",
         "Rizal Teratai", "Anita Selasih", "Faris Sutera", "Jia Min Kemuning", "Lina Cendana", "Amir Pucuk"]
CITIES = ["Kuala Lumpur", "George Town", "Johor Bahru", "Ipoh", "Shah Alam", "Kuching", "Melaka", "Kota Kinabalu"]


def extra_seekers(connection):
    from docx import Document
    from app.demo import storage

    auth = Auth()
    for index in range(1, 30):
        email = ("fictional-maple" if index == 1 else "fictional-willow" if index == 2 else f"seeker-{index + 1:02}") + "@example.test"
        auth.create_user(connection, {"email": email, "password": secrets.token_urlsafe(24),
                                      "data": {"role": "job_seeker"}})
    for index in range(1, 6):
        auth.create_user(connection, {"email": f"recruiter-{index + 1:02}@example.test",
                                      "password": secrets.token_urlsafe(24), "data": {"role": "recruiter"}})
    seekers = connection.execute("select id from public.profiles where role='job_seeker' order by email='seeker@example.test' desc,email").fetchall()
    for index, (owner,) in enumerate(seekers):
        title, field, skills, label = ROLES[index % len(ROLES)]
        connection.execute("update public.profiles set full_name=%s,location=%s,created_at=current_date-36 where id=%s", (NAMES[index], CITIES[index % 8], owner))
        connection.execute("""update public.seeker_profiles set headline=%s,summary=%s,skills=%s,
            education=%s::jsonb,experience=%s::jsonb,years_experience=%s,preferred_locations=%s where user_id=%s""",
            (title, "Synthetic profile: enjoys practical projects and working with a small team.", skills,
             json.dumps([{"level": "Diploma", "institution": "Fictional Meranti Learning College", "field": field}]),
             json.dumps([{"title": title, "organisation": "Fictional Senja Project Studio", "start": "2024-01", "end": "2025-12", "type": "Practice project", "highlights": ["Completed synthetic practice projects."]}]),
             (index % 3 if title.startswith("Junior") else index % 8), [CITIES[index % 8], CITIES[(index + 3) % 8]], owner))
        if index in (1, 2, 3):
            document = Document()
            document.add_heading(NAMES[index], 0)
            document.add_paragraph("Synthetic resume for local demonstration only.")
            document.add_paragraph(title + ": " + ", ".join(skills))
            document.add_paragraph("Diploma at Fictional Meranti Learning College. Completed practice projects with a small team.")
            output = BytesIO()
            document.save(output)
            content = output.getvalue()
            mime = "application/vnd.openxmlformats-officedocument.wordprocessingml.document"
            resume = connection.execute("select to_jsonb(public.reserve_resume(%s,%s,%s,%s))", (owner, "practice-resume.docx", mime, len(content))).fetchone()[0]
            storage.upload(connection, "resumes", resume["storage_path"], content, mime, False)
            connection.execute("select public.complete_resume_upload(%s,%s)", (owner, resume["id"]))
    recruiters = connection.execute("select id from public.profiles where role='recruiter' order by email='recruiter@example.test' desc,email").fetchall()
    for index, (owner,) in enumerate(recruiters):
        connection.execute("update public.profiles set full_name=%s,created_at=current_date-36 where id=%s", ("Fictional " + ["Nur Cahaya", "Ben Kenari", "Lily Embun", "Rajan Bayu", "Siti Delima", "Jun Senja"][index], owner))


def catalog(state):
    folder = state / "runtime" / "catalog"
    folder.mkdir(parents=True, exist_ok=True, mode=0o700)
    source = Path(os.environ.get("RELAY_CATALOG_DIR") or Path(__file__).resolve().parents[2] / "data/catalog")
    public = json.loads((source / "roles.json").read_text(encoding="utf-8"))
    roles = public["roles"]
    by_name = {}
    for role in roles:
        for name in (role["id"], role["title"], *role["aka"]):
            by_name.setdefault(name.lower(), role)
    for title, field, skills, _ in ROLES:
        role = by_name.get(title.lower())
        if role is None:
            roles.append({"id": title.lower().replace(" ", "-"), "title": title, "field": field, "aka": [],
                          "postings": {"total": 0}, "skills": {"essential": [{"name": skill, "weight": 1} for skill in skills],
                          "optional": [], "tools": [], "soft": [], "market_core": [], "market_common": []}})
            continue
        groups = role["skills"]
        known = {item["name"].lower() for group in ("essential", "tools", "market_core", "market_common")
                 for item in groups.get(group) or [] if isinstance(item, dict) and item.get("name")}
        missing = [{"name": skill, "weight": 1} for skill in skills if skill.lower() not in known]
        if missing:
            groups["essential"] = (groups.get("essential") or []) + missing
    (folder / "roles.json").write_text(json.dumps(public), encoding="utf-8")


def seed_analysis(owner):
    from docx import Document

    from app.api.testing import enrich
    from app.core import scope
    from app.llm.profile_extract import from_dict
    from app.matching.assess import assess
    from app.matching.fit import LEVEL_LABELS
    from app.matching.roles import find_role
    from app.services import logbook

    name = "Fictional Aina Lestari"
    employer = "Fictional Embun Analytics"
    work = "Used Python for data analysis and prepared weekly sales summaries."
    clean = f"Synthetic resume for local demonstration.\n\n## Experience\n- {work}\n\n## Skills\n- Tableau"
    markdown = f"# {name}\n\n{clean}"
    profile = from_dict({
        "headline": "Junior Data Analyst",
        "experience": [{"title": "Data Analyst", "organisation": employer, "type": "full-time",
                        "start": "2024-01", "end": "2025-12", "highlights": [work]}],
        "skills": ["Python", "Data Analysis", "Tableau"],
    })
    role = find_role("Data Analyst")
    level = "junior"
    filename = "synthetic-data-analyst.docx"
    document = Document()
    document.add_heading(name, 0)
    document.add_paragraph("Synthetic resume for local demonstration.")
    document.add_heading("Experience", 1)
    document.add_paragraph(f"Data Analyst at {employer}, 2024-01 to 2025-12")
    document.add_paragraph(work)
    document.add_heading("Skills", 1)
    document.add_paragraph("Tableau")
    output = BytesIO()
    document.save(output)
    with scope.use(scope.Scope(str(owner), "job_seeker")):
        entry = enrich({
            "format": 2, "id": logbook.new_id(), "created_at": datetime.now(UTC).isoformat(timespec="seconds"),
            "file": {"name": filename, "kind": "docx", "method": "Synthetic example", "pages": 1,
                     "ocr_pages": 0, "warnings": [], "words": sum(len(p.text.split()) for p in document.paragraphs)},
            "markdown": markdown, "clean_markdown": clean, "profile": profile.to_dict(), "profile_error": None,
            "role": {key: role[key] for key in ("id", "title", "field")}, "level": level, "level_label": LEVEL_LABELS[level],
            "assessment": assess(profile, clean, role, level).to_dict(), "marker": "Prepared automatically",
            "directions": {"model_version": None, "items": []}, "advice_requested": False,
            "advice": None, "advice_error": None, "feedback": [], "timings": {},
        })
        logbook.save(entry, output.getvalue(), filename)


def models(state):
    import joblib
    from sklearn.feature_extraction.text import TfidfVectorizer
    from sklearn.linear_model import LogisticRegression
    from sklearn.pipeline import make_pipeline

    folder = state / "models"
    folder.mkdir(parents=True, exist_ok=True, mode=0o700)
    versions = []
    for number in (1, 2):
        version = f"v{number}"
        target = folder / version
        target.mkdir(exist_ok=True)
        model = make_pipeline(TfidfVectorizer(), LogisticRegression(random_state=number))
        model.fit([title + " " + " ".join(skills) for title, field, skills, label in ROLES],
                  [label for title, field, skills, label in ROLES])
        joblib.dump(model, target / "model.joblib")
        versions.append({"version": version, "status": "deployed" if number == 2 else "previous",
                         "algorithm": "Synthetic practice classifier", "dataset": {"name": "Fictional role examples"},
                         "created_at": (date.today() - timedelta(days=28 if number == 1 else 7)).isoformat(), "metrics": {}})
    (folder / "registry.json").write_text(json.dumps({"deployed": "v2", "versions": versions}))


def proofs(connection):
    from app.demo import storage

    for name, registration, path in connection.execute("select name,registration_no,proof_document_path from public.companies where verification_status='pending'").fetchall():
        text = "BT /F1 14 Tf 50 750 Td (Fictional company proof for local demonstration only) Tj 0 -30 Td (" + name + ") Tj 0 -30 Td (" + registration + ") Tj ET"
        stream = text.encode("ascii")
        objects = [b"<</Type /Catalog /Pages 2 0 R>>",
                   b"<</Type /Pages /Count 1 /Kids [3 0 R]>>",
                   b"<</Type /Page /Parent 2 0 R /MediaBox [0 0 595 842] /Resources <</Font <</F1 4 0 R>>>> /Contents 5 0 R>>",
                   b"<</Type /Font /Subtype /Type1 /BaseFont /Helvetica>>",
                   b"<</Length " + str(len(stream)).encode() + b">>\nstream\n" + stream + b"\nendstream"]
        content = b"%PDF-1.4\n"
        offsets = []
        for number, body in enumerate(objects, 1):
            offsets.append(len(content))
            content += str(number).encode() + b" 0 obj\n" + body + b"\nendobj\n"
        start = len(content)
        content += b"xref\n0 6\n0000000000 65535 f \n"
        content += b"".join(f"{offset:010} 00000 n \n".encode() for offset in offsets)
        content += b"trailer <</Size 6 /Root 1 0 R>>\nstartxref\n" + str(start).encode() + b"\n%%EOF"
        storage.upload(connection, "company-documents", path, content, "application/pdf", False)
