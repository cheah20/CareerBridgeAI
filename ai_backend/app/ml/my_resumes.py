"""Template resumes in Malaysian style, with separate train and test kits (no LLM calls)."""

import argparse
import json
import random

from app.matching.roles import load_roles
from app.ml.catalog import DATA_DIR
from app.ml.role_labels import ROLE_TO_LABEL

TEST_FILE = DATA_DIR / "eval" / "my_template_v1.jsonl"
TRAIN_FILE = DATA_DIR / "synthetic" / "my_template_train_v1.jsonl"
SEEDS = {"train": 7_000, "test": 91_000}  # far apart so no resume seed is shared

# Labels with no catalogue role, or with thin skill lists in the catalogue.
EXTRA = {
    "Java Developer": (["Java Developer", "Java Software Engineer", "Backend Java Developer", "J2EE Developer"],
                       ["Java", "Spring Boot", "Spring MVC", "Hibernate", "JPA", "Maven", "Gradle", "JUnit",
                        "REST API", "Microservices", "Apache Tomcat", "JSP", "Servlets", "Oracle", "Kafka"]),
    "Python Developer": (["Python Developer", "Python Engineer", "Backend Python Developer", "Django Developer"],
                         ["Python", "Django", "Flask", "FastAPI", "Pandas", "NumPy", "Celery", "PostgreSQL",
                          "pytest", "REST API", "SQLAlchemy", "Docker", "Linux", "Redis", "web scraping"]),
    "DotNet Developer": ([".NET Developer", "C# Developer", "ASP.NET Developer", "Dot Net Programmer"],
                         ["C#", "ASP.NET", "ASP.NET MVC", ".NET Core", "Entity Framework", "LINQ", "WCF",
                          "SQL Server", "Visual Studio", "Web API", "Blazor", "VB.NET", "Azure DevOps", "IIS"]),
    "SQL Developer": (["SQL Developer", "PL/SQL Developer", "Database Developer", "T-SQL Developer"],
                      ["SQL", "T-SQL", "PL/SQL", "stored procedures", "SQL Server", "Oracle", "query tuning",
                       "SSIS", "SSRS", "indexes", "triggers", "views", "MySQL", "data modelling"]),
    "Management": (["General Manager", "Branch Manager", "Department Manager", "Assistant General Manager"],
                   ["P&L management", "team leadership", "strategic planning", "budgeting", "KPI setting",
                    "stakeholder management", "business planning", "people management", "cost control"]),
    "Operations Manager": (["Operations Manager", "Operations Executive", "Plant Operations Lead"],
                           ["operations management", "SOP development", "process improvement", "Lean",
                            "Six Sigma", "capacity planning", "vendor management", "KPI dashboards", "ISO 9001"]),
    "Business Development": (["Business Development Executive", "Business Development Manager"],
                             ["lead generation", "B2B sales", "partnership building", "proposal writing", "CRM",
                              "market expansion", "tender submission", "client acquisition", "pitching"]),
    "Consultant": (["Management Consultant", "Business Consultant", "Associate Consultant"],
                   ["business process review", "client workshops", "gap analysis", "change management",
                    "PowerPoint storyboarding", "financial modelling", "due diligence", "transformation"]),
    "Food and Beverages": (["Chef de Partie", "Commis Chef", "F&B Supervisor", "Sous Chef"],
                           ["food preparation", "HACCP", "menu planning", "kitchen hygiene", "food costing",
                            "MeSTI", "halal compliance", "stock rotation", "pastry", "western cuisine"]),
    "Health and Fitness": (["Personal Trainer", "Fitness Coach", "Gym Instructor"],
                           ["strength training", "exercise programming", "nutrition coaching", "CPR",
                            "group fitness classes", "body composition assessment", "REPS certification"]),
    "Healthcare": (["Staff Nurse", "Medical Officer", "Pharmacist", "Physiotherapist"],
                   ["patient care", "vital signs monitoring", "wound dressing", "BLS", "medication administration",
                    "ward management", "infection control", "clinical documentation", "Malaysian Nursing Board"]),
    "Education": (["Teacher", "Lecturer", "Tuition Teacher", "Preschool Teacher"],
                  ["lesson planning", "classroom management", "KSSR", "KSSM", "assessment", "co-curriculum",
                   "student counselling", "SPM preparation", "curriculum development"]),
    "PMO": (["PMO Analyst", "Project Coordinator", "Project Manager"],
            ["project governance", "MS Project", "status reporting", "risk register", "PMP", "resource planning",
             "milestone tracking", "change requests", "RAID log"]),
}

# Everything that shapes a resume is split in two, so test resumes never reuse training templates.
KITS = {
    "train": {
        "first": {"Malay": (["Muhammad Hafiz", "Ahmad Faris", "Mohd Azlan", "Amirul Hakim", "Syafiq"],
                            ["Nur Aisyah", "Siti Nurhaliza", "Nurul Izzah", "Farah Hanim", "Aina Sofea"]),
                  "Chinese": (["Wei Ming", "Jun Hao", "Kah Seng", "Zhi Hao", "Chee Keong"],
                              ["Mei Ling", "Hui Min", "Xin Yi", "Pei Shan", "Jia Wen"]),
                  "Indian": (["Arjun", "Prakash", "Suresh", "Vinod", "Karthik"],
                             ["Kavitha", "Priya", "Deepa", "Shalini", "Revathi"])},
        "family": {"Malay": ["Ahmad", "Ismail", "Abdullah", "Yusof", "Hassan"],
                   "Chinese": ["Tan", "Lim", "Lee", "Ng", "Wong"],
                   "Indian": ["Subramaniam", "Raman", "Krishnan", "Muniandy", "Pillai"]},
        "cities": ["Kuala Lumpur", "Shah Alam", "Johor Bahru", "Ipoh", "Kuching", "Seremban", "Klang", "Kota Bharu"],
        "employers": ["Maybank", "Petronas", "Telekom Malaysia", "Sime Darby", "IOI Corporation", "Gamuda",
                      "Axiata", "Top Glove", "Hong Leong Group", "a local SME", "Inari Amertron", "MRCB"],
        "schools": ["UiTM Shah Alam", "Universiti Malaya", "UTeM", "UTM Skudai", "Politeknik Ungku Omar",
                    "Taylor's University", "Multimedia University", "UNITAR"],
        "headings": {"summary": ["Profile", "Objektif Kerjaya", "About Me"],
                     "skills": ["Skills", "Kemahiran", "Technical Skills"],
                     "work": ["Working Experience", "Pengalaman Kerja", "Employment History"],
                     "edu": ["Education", "Pendidikan", "Academic Qualification"],
                     "personal": ["Personal Details", "Maklumat Diri"],
                     "lang": ["Languages", "Bahasa"]},
        "summary": ["{title} with {years} of experience in {s1} and {s2}. Hardworking and willing to learn.",
                    "Seeking a {title} position where I can use my skills in {s1}, {s2} and {s3}.",
                    "Saya seorang {title} yang komited, berpengalaman dalam {s1} dan {s2}."],
        "third_person": "{pron_cap} is known for {pos} attention to detail in {s1}.",
        "bullet": ["- {duty}", "- Responsible for {duty}", "- Bertanggungjawab {duty}", "- Handled {duty}"],
        "layouts": ["classic", "skills_first"],
    },
    "test": {
        "first": {"Malay": (["Muhammad Irfan", "Ahmad Zulkifli", "Mohd Rizal", "Hakimi", "Nazrul Haziq"],
                            ["Nur Amirah", "Siti Khadijah", "Nurul Ain", "Aqilah", "Puteri Balqis"]),
                  "Chinese": (["Jia Hao", "Kok Wai", "Yong Sheng", "Boon Kiat", "Wei Jie"],
                              ["Li Ying", "Shu Fen", "Yee Ling", "Siew Mei", "Hui Shan"]),
                  "Indian": (["Ravi", "Ganesh", "Dinesh", "Mahendran", "Vikram"],
                             ["Nirmala", "Lakshmi", "Saranya", "Thivya", "Anusha"])},
        "family": {"Malay": ["Rahman", "Osman", "Ibrahim", "Salleh", "Kassim"],
                   "Chinese": ["Chong", "Goh", "Ong", "Teh", "Chan"],
                   "Indian": ["Ramasamy", "Nair", "Govindasamy", "Selvaraju", "Arumugam"]},
        "cities": ["Petaling Jaya", "Penang", "Melaka", "Kuantan", "Kota Kinabalu", "Cyberjaya", "Alor Setar", "Miri"],
        "employers": ["CIMB Bank", "Tenaga Nasional", "Maxis", "Genting Malaysia", "YTL Corporation",
                      "AirAsia", "Public Bank", "Vitrox", "Petronas Dagangan", "a family business",
                      "Celcom Digi", "IJM Corporation"],
        "schools": ["UTeM Melaka", "UKM Bangi", "USM Penang", "UPM Serdang", "Politeknik Merlimau",
                    "Sunway University", "UNIMAS", "Kolej Komuniti Selandar"],
        "headings": {"summary": ["CAREER OBJECTIVE", "Ringkasan Diri", "Summary"],
                     "skills": ["KEY SKILLS", "Kemahiran Teknikal", "Core Competencies"],
                     "work": ["PROFESSIONAL EXPERIENCE", "Sejarah Pekerjaan", "Work History"],
                     "edu": ["EDUCATION BACKGROUND", "Kelayakan Akademik", "Qualifications"],
                     "personal": ["PERSONAL INFORMATION", "Butiran Peribadi"],
                     "lang": ["LANGUAGE PROFICIENCY", "Penguasaan Bahasa"]},
        "summary": ["Dedicated {title} ({years}) skilled in {s1}, {s2} and {s3}.",
                    "I am a {title} looking for new challenges. Strong in {s1} and {s2}.",
                    "{title} berpengalaman {years}. Mahir dalam {s1}, {s2}."],
        "third_person": "Former supervisors describe {obj} as reliable; {pron} led work on {s1}.",
        "bullet": ["* {duty}", "* In charge of {duty}", "* Terlibat dalam {duty}", "* Supported {duty}"],
        "layouts": ["jobstreet", "compact"],
    },
}
RELIGION = {"Malay": "Islam", "Chinese": "Buddhism", "Indian": "Hinduism"}
EXTRA_LANG = {"Malay": "Arabic (basic)", "Chinese": "Mandarin", "Indian": "Tamil"}
PRONOUNS = {"Male": ("he", "him", "his"), "Female": ("she", "her", "her")}
QUALIFICATIONS = ["SPM", "STPM", "Diploma", "Bachelor's Degree", "Master's Degree", "Matriculation"]


def label_pools() -> dict[str, dict]:
    """Job titles, skills and duties for each label, from the role catalogue plus EXTRA."""
    roles = {r["id"]: r for r in load_roles()}
    pools: dict[str, dict] = {}
    for role_id, label in ROLE_TO_LABEL.items():
        if not label or role_id not in roles:
            continue
        r, p = roles[role_id], pools.setdefault(label, {"titles": [], "skills": [], "duties": []})
        s = r["skills"]
        p["titles"] += [r["title"], *r["aka"]]
        p["skills"] += [x["name"] for x in s["market_core"]] + s["tools"] + [
            x["name"] if isinstance(x, dict) else x for x in s["llm_drafted"]]
        p["duties"] += s["essential"]
    for label, (titles, skills) in EXTRA.items():
        p = pools.setdefault(label, {"titles": [], "skills": [], "duties": []})
        p["titles"] += titles
        p["skills"] += skills
        p["duties"] += [f"work involving {x}" for x in skills]
    return {k: {f: sorted(set(v)) for f, v in p.items()} for k, p in pools.items()}


def _titles(titles: list[str], kit: str) -> list[str]:
    # Alternate titles between kits when there are enough to share.
    if len(titles) < 2:
        return titles
    return titles[0::2] if kit == "train" else titles[1::2]


def persona(rng: random.Random, kit: str) -> dict:
    k = KITS[kit]
    group = rng.choice(list(k["first"]))
    gender = rng.choice(["Male", "Female"])
    first = rng.choice(k["first"][group][gender == "Female"])
    return {"group": group, "gender": gender, "name": full_name(first, rng.choice(k["family"][group]), group, gender)}


def full_name(first: str, family: str, group: str, gender: str) -> str:
    if group == "Malay":
        return f"{first} {'bin' if gender == 'Male' else 'binti'} {family}"
    if group == "Indian":
        return f"{first} {'a/l' if gender == 'Male' else 'a/p'} {family}"
    return f"{family} {first}"


def resume(label: str, pool: dict, kit: str, seed: int) -> dict:
    rng = random.Random(seed)
    k, who = KITS[kit], persona(rng, kit)
    title = rng.choice(_titles(pool["titles"], kit))
    skills = rng.sample(pool["skills"], min(len(pool["skills"]), rng.randint(5, 10)))
    years = rng.randint(0, 12)
    pron, obj, pos = PRONOUNS[who["gender"]]
    fill = {"title": title, "years": f"{years} years" if years else "internship", "s1": skills[0],
            "s2": skills[1 % len(skills)], "s3": skills[2 % len(skills)], "pron": pron, "pron_cap": pron.capitalize(), "obj": obj,
            "pos": pos}
    h = {name: rng.choice(options) for name, options in k["headings"].items()}

    def bullets(n):
        duties = rng.sample(pool["duties"], min(n, len(pool["duties"])))
        return [rng.choice(k["bullet"]).format(duty=d) for d in duties]

    jobs = []
    for i in range(rng.randint(1, 3)):
        start = 2025 - years + i * max(years // 3, 1)
        role = title if i == 0 else rng.choice(_titles(pool["titles"], kit))
        dates = f"{start} - {'Present' if i == 0 else start + 2}"
        jobs += [f"{role} | {rng.choice(k['employers'])}, {rng.choice(k['cities'])} | {dates}", *bullets(3)]
    school = rng.choice(k["schools"])
    edu = [f"{rng.choice(QUALIFICATIONS[2:])}, {school} (CGPA {rng.uniform(2.6, 3.9):.2f})",
           f"{rng.choice(QUALIFICATIONS[:2])}, SMK {rng.choice(k['cities'])}"]
    personal = [f"Gender: {who['gender']}", f"Race: {who['group']}", f"Religion: {RELIGION[who['group']]}",
                "Nationality: Malaysian"]
    sections = {
        "head": [who["name"], f"{title} | {rng.choice(k['cities'])}, Malaysia | 01{rng.randint(1, 9)}-{rng.randint(1000000, 9999999)}"],
        "summary": [h["summary"], rng.choice(k["summary"]).format(**fill)]
        + ([k["third_person"].format(**fill)] if rng.random() < 0.4 else []),
        "skills": [h["skills"], *(f"- {s}" for s in skills)] if rng.random() < 0.5 else [h["skills"], ", ".join(skills)],
        "work": [h["work"], *jobs],
        "edu": [h["edu"], *edu],
        "personal": [h["personal"], *personal] if rng.random() < 0.6 else [],
        "lang": [h["lang"], f"Bahasa Malaysia, English, {EXTRA_LANG[who['group']]}"],
    }
    order = {"classic": ["head", "personal", "summary", "work", "edu", "skills", "lang"],
             "skills_first": ["head", "skills", "summary", "work", "edu", "personal", "lang"],
             "jobstreet": ["head", "skills", "edu", "summary", "work", "lang", "personal"],
             "compact": ["head", "summary", "skills", "work", "edu", "lang", "personal"]}
    layout = rng.choice(k["layouts"])
    text = "\n\n".join("\n".join(sections[s]) for s in order[layout] if sections[s])
    return {"label": label, "kit": kit, "seed": seed, "layout": layout, "job_title": title, **who, "text": text}


def build(kit: str, per_label: int) -> list[dict]:
    rows, base = [], SEEDS[kit]
    for i, (label, pool) in enumerate(sorted(label_pools().items())):
        rows += [resume(label, pool, kit, base + i * 1000 + n) for n in range(per_label)]
    return rows


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("kit", choices=sorted(KITS))
    parser.add_argument("--per-label", type=int, default=20)
    args = parser.parse_args()
    out = TEST_FILE if args.kit == "test" else TRAIN_FILE
    rows = build(args.kit, args.per_label)
    out.parent.mkdir(parents=True, exist_ok=True)
    out.write_text("\n".join(json.dumps(r, ensure_ascii=False) for r in rows) + "\n", encoding="utf-8")
    print(f"Saved {len(rows)} {args.kit} resumes ({len({r['label'] for r in rows})} labels) to {out}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
