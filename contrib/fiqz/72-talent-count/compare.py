import json
from pathlib import Path

from talent_counter import fitting_ids, load_profiles, talent_counts
from metrics import skill_scores

HERE = Path(__file__).resolve().parent

JOBS = {
    "Mobile developer": {"skills": ["Flutter", "Dart", "REST API"], "min_years": 1,
                         "min_education": "Bachelor's", "locations": ["Kuala Lumpur", "Selangor"]},
    "Data analyst": {"skills": ["Python", "SQL", "Power BI"], "min_years": 2,
                     "min_education": "Bachelor's", "locations": ["Kuala Lumpur", "Selangor", "Penang"]},
    "Web developer": {"skills": ["JavaScript", "React", "Node.js"], "min_years": 1,
                      "min_education": "Diploma", "locations": ["Kuala Lumpur", "Selangor", "Johor"]},
    "Office analyst": {"skills": ["Excel", "Power BI"], "min_years": 0,
                       "min_education": "Diploma", "locations": []},
    "Backend developer": {"skills": ["Java", "Spring Boot", "Docker"], "min_years": 3,
                          "min_education": "Bachelor's", "locations": []},
}
METHODS = {"A (exact names)": "exact", "B (cleaned by #71)": "cleaned", "B+ (cleaned + fuzzy)": "fuzzy"}


def main():
    n = len(load_profiles())
    print(f"{n} made-up profiles, {len(JOBS)} test jobs\n")
    per_job, truth_ids = {}, {}
    pred_ids = {m: [] for m in METHODS}
    truth_list = []
    for job, req in JOBS.items():
        truth = fitting_ids(req, "truth")
        truth_ids[job] = truth
        truth_list.append(truth)
        row = {"true_count": len(truth)}
        for label, mode in METHODS.items():
            got = fitting_ids(req, mode)
            pred_ids[label].append(got)
            row[label] = {"count": len(got), "missed": len(set(truth) - set(got)), "wrong": len(set(got) - set(truth))}
        per_job[job] = row

    print(f"{'Job':<20}{'True':>6}" + "".join(f"{m.split(' ')[0]:>8}" for m in METHODS))
    for job, row in per_job.items():
        print(f"{job:<20}{row['true_count']:>6}" + "".join(f"{row[m]['count']:>8}" for m in METHODS))
    totals = {m: sum(r[m]["count"] for r in per_job.values()) for m in METHODS}
    true_total = sum(r["true_count"] for r in per_job.values())
    print(f"{'ALL JOBS':<20}{true_total:>6}" + "".join(f"{totals[m]:>8}" for m in METHODS))

    print("\nHow good are the lists of fitting candidates? (all jobs together)")
    print(f"{'Method':<24}{'Precision':>10}{'Recall':>8}{'F1':>7}{'Missed':>8}{'Wrong':>7}")
    scores = {}
    for label in METHODS:
        s = skill_scores(truth_list, pred_ids[label])
        missed = sum(r[label]["missed"] for r in per_job.values())
        wrong = sum(r[label]["wrong"] for r in per_job.values())
        scores[label] = {**s, "missed": missed, "wrong": wrong, "count": totals[label]}
        print(f"{label:<24}{s['precision']:>10.3f}{s['recall']:>8.3f}{s['f1']:>7.3f}{missed:>8}{wrong:>7}")

    job = "Mobile developer"
    print(f"\nWhat the simulator page shows for '{job}': people each requirement alone shuts out")
    detail = {m: talent_counts(JOBS[job], mode) for m, mode in {"truth": "truth", **METHODS}.items()}
    ids = [r["id"] for r in detail["truth"]["requirements"]]
    print(f"{'Requirement':<18}" + "".join(f"{m.split(' ')[0]:>8}" for m in detail))
    for i, rid in enumerate(ids):
        print(f"{rid:<18}" + "".join(f"{detail[m]['requirements'][i]['unlocked']:>8}" for m in detail))
    print(f"{'(all met)':<18}" + "".join(f"{detail[m]['total']:>8}" for m in detail))

    json.dump({"per_job": per_job, "scores": scores,
               "mobile_job_unlocked": {m: {r["id"]: r["unlocked"] for r in d["requirements"]} | {"_total": d["total"]}
                                       for m, d in detail.items()}},
              open(HERE / "results.json", "w"), indent=2)
    print("\nSaved results.json")


if __name__ == "__main__":
    main()
