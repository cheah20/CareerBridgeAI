import csv
import random
from pathlib import Path

SEED = 72
N = 400
VARIANT_RATE = 0.35   # share of skill entries written in a different spelling
TYPO_RATE = 0.03      # share of long skill names with two letters swapped

# profile type -> (share of pool, {skill: chance a profile of this type has it})
TYPES = {
    "mobile": (0.20, {"Flutter": .85, "Dart": .80, "REST API": .75, "Firebase": .40, "Git": .60, "Kotlin": .20, "Swift": .15}),
    "web": (0.25, {"JavaScript": .90, "HTML": .90, "CSS": .90, "React": .60, "Node.js": .45, "TypeScript": .35, "Git": .60, "REST API": .40, "MySQL": .30}),
    "data": (0.20, {"Python": .90, "SQL": .85, "Excel": .60, "Power BI": .45, "Tableau": .30, "Git": .30, "PostgreSQL": .20}),
    "backend": (0.20, {"Java": .60, "Spring Boot": .40, "SQL": .60, "MySQL": .50, "Docker": .40, "Git": .60, "REST API": .50, "AWS": .30, "Linux": .30}),
    "other": (0.15, {"Excel": .60, "Figma": .25, "PHP": .20, "Laravel": .15, "Linux": .20, "Git": .20}),
}

# other ways people write a skill (some are in the #71 spelling list, some are not)
VARIANTS = {
    "Flutter": ["flutter", "FLUTTER", "Flutter SDK", "Google Flutter"],
    "Dart": ["dart", "DART", "Dart language", "Dart lang"],
    "REST API": ["REST APIs", "RESTful API", "restful apis", "Rest API", "REST API development", "REST-API", "REST Web Services"],
    "Power BI": ["PowerBI", "MS Power BI", "power bi", "Microsoft Power BI", "Power-BI"],
    "Excel": ["MS Excel", "Microsoft Excel", "excel", "EXCEL", "Excel spreadsheets"],
    "Node.js": ["NodeJS", "node.js", "Node JS", "Node"],
    "React": ["ReactJS", "React.js", "react", "React JS"],
    "Spring Boot": ["SpringBoot", "spring boot", "Spring-Boot"],
    "JavaScript": ["javascript", "Java Script", "JS"],
}

LOCATIONS = {"Kuala Lumpur": 22, "Selangor": 25, "Johor": 10, "Penang": 10, "Perak": 6, "Melaka": 5,
             "Sabah": 4, "Sarawak": 4, "Negeri Sembilan": 4, "Kelantan": 3, "Terengganu": 3, "Pahang": 2, "Kedah": 2}
EDUCATION = {"SPM": 8, "Diploma": 25, "Bachelor's": 52, "Master's": 13, "PhD": 2}


def write_skill(skill: str, rng: random.Random) -> str:
    r = rng.random()
    if r < TYPO_RATE and len(skill) >= 6 and " " not in skill:
        i = rng.randint(2, len(skill) - 3)
        return skill[:i] + skill[i + 1] + skill[i] + skill[i + 2:]
    if r < VARIANT_RATE:
        return rng.choice(VARIANTS.get(skill, [skill.lower(), skill.upper()]))
    return skill


def make_profiles() -> list[dict]:
    rng = random.Random(SEED)
    kinds = list(TYPES)
    weights = [TYPES[k][0] for k in kinds]
    rows = []
    for n in range(1, N + 1):
        kind = rng.choices(kinds, weights)[0]
        pool = TYPES[kind][1]
        true = [s for s, p in pool.items() if rng.random() < p]
        while len(true) < 2:
            true.append(rng.choice(list(pool)))
            true = list(dict.fromkeys(true))
        written = [write_skill(s, rng) for s in true]
        rng.shuffle(written)
        rows.append({
            "id": f"P{n:03d}",
            "skills_written": "|".join(written),
            "years_experience": min(15, max(0, round(rng.gauss(3.2, 2.6)))),
            "location": rng.choices(list(LOCATIONS), list(LOCATIONS.values()))[0],
            "education": rng.choices(list(EDUCATION), list(EDUCATION.values()))[0],
            "true_skills": "|".join(true),  # answer key for compare.py only; the API never reads it
        })
    return rows


if __name__ == "__main__":
    rows = make_profiles()
    out = Path(__file__).resolve().parent / "profiles.csv"
    with out.open("w", newline="", encoding="utf-8") as f:
        w = csv.DictWriter(f, fieldnames=list(rows[0]))
        w.writeheader()
        w.writerows(rows)
    print(f"Wrote {len(rows)} made-up profiles to {out}")
