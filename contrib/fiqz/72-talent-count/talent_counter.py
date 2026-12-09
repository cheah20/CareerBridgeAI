import csv
import sys
from functools import lru_cache
from pathlib import Path

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE.parent / "71-skill-extraction"))
import extractor  # noqa: E402  (the skill extraction from task #71)

EDU_LEVELS = {"spm": 0, "diploma": 1, "bachelor": 2, "master": 3, "phd": 4}
MATCH_MODES = ("exact", "cleaned", "fuzzy")


def edu_level(text: str) -> int:
    t = text.strip().lower()
    for key, level in EDU_LEVELS.items():
        if t.startswith(key):
            return level
    raise ValueError(f"Unknown education level: {text!r}")


@lru_cache(maxsize=1)
def load_profiles(path: str | None = None) -> tuple[dict, ...]:
    with open(path or HERE / "profiles.csv", encoding="utf-8", newline="") as f:
        rows = []
        for r in csv.DictReader(f):
            rows.append({
                "id": r["id"],
                "written": [s for s in r["skills_written"].split("|") if s],
                "years": float(r["years_experience"]),
                "location": r["location"],
                "education": edu_level(r["education"]),
                "true_skills": {s for s in r.get("true_skills", "").split("|") if s},
            })
    return tuple(rows)


@lru_cache(maxsize=None)
def _clean(entry: str, mode: str) -> frozenset:
    fn = extractor.extract_fuzzy if mode == "fuzzy" else extractor.extract_exact
    out = fn(entry)
    return frozenset(out["required"]) | frozenset(out["nice_to_have"])


def profile_skills(p: dict, mode: str) -> set[str]:
    if mode == "truth":  # only for compare.py: the skills the profile really has (answer key)
        return set(p["true_skills"])
    if mode == "exact":
        return set(p["written"])
    if mode in ("cleaned", "fuzzy"):
        found: set[str] = set()
        for entry in p["written"]:
            found |= _clean(entry, mode)
        return found
    raise ValueError(f"match must be one of {MATCH_MODES}")


def build_checks(req: dict, mode: str) -> list[tuple[str, str, callable]]:
    """Turn the requirements into a list of (id, label, test(profile, skills) -> bool)."""
    checks = []
    for name in req.get("skills") or []:
        want = name.strip() if mode == "exact" else extractor.canonicalize(name)
        checks.append((f"skill:{want}", f"Skill: {want}", lambda p, sk, w=want: w in sk))
    if req.get("min_years"):
        y = float(req["min_years"])
        checks.append(("experience", f"Experience: {y:g}+ years", lambda p, sk, y=y: p["years"] >= y))
    if req.get("min_education"):
        lv = edu_level(req["min_education"])
        checks.append(("education", f"Education: {req['min_education']} or higher", lambda p, sk, lv=lv: p["education"] >= lv))
    if req.get("locations"):
        locs = {x.strip().lower() for x in req["locations"]}
        checks.append(("location", "Location: " + " / ".join(req["locations"]), lambda p, sk, l=locs: p["location"].lower() in l))
    return checks


def fitting_ids(req: dict, mode: str = "cleaned") -> list[str]:
    profiles = load_profiles()
    checks = build_checks(req, mode)
    return [p["id"] for p in profiles if all(t(p, profile_skills(p, mode)) for _, _, t in checks)]


def talent_counts(req: dict, mode: str = "cleaned") -> dict:
    """total = profiles meeting every requirement.
    For each requirement:
      shut_out_alone = profiles that fail this requirement (if it were the only one)
      fit_without    = profiles that fit if this requirement is removed
      unlocked       = fit_without - total = people this requirement alone shuts out
    """
    profiles = load_profiles()
    checks = build_checks(req, mode)
    skills = {p["id"]: profile_skills(p, mode) for p in profiles}
    passes = {cid: [t(p, skills[p["id"]]) for p in profiles] for cid, _, t in checks}
    n = len(profiles)
    all_ok = [all(passes[cid][i] for cid, _, _ in checks) for i in range(n)]
    total = sum(all_ok)
    out = []
    for cid, label, _ in checks:
        without = sum(all(passes[o][i] for o, _, _ in checks if o != cid) for i in range(n))
        out.append({
            "id": cid,
            "label": label,
            "shut_out_alone": n - sum(passes[cid]),
            "fit_without": without,
            "unlocked": without - total,
        })
    return {"pool_size": n, "match": mode, "total": total, "requirements": out}


if __name__ == "__main__":
    job = {"skills": ["Flutter", "Dart", "REST API"], "min_years": 1,
           "min_education": "Bachelor's", "locations": ["Kuala Lumpur", "Selangor"]}
    for m in MATCH_MODES:
        r = talent_counts(job, m)
        print(m, r["total"], [(x["id"], x["unlocked"]) for x in r["requirements"]])
