"""Run Method A (exact) vs Method B (fuzzy) on the 30 labelled jobs.

    python compare.py                       # uses labelled_30_jobs.csv
    python compare.py ../75-label-jobs/jobs.csv

Accepts both CSV layouts: (job_id, description, required_skills, nice_to_have_skills)
and (id, text, required, nice_to_have).
"""
import json
import random
import re
import sys
from pathlib import Path

import pandas as pd

from extractor import canonicalize, extract_exact, extract_fuzzy, load_catalog
from metrics import skill_scores

HERE = Path(__file__).resolve().parent
DATA = sys.argv[1] if len(sys.argv) > 1 else str(HERE / "labelled_30_jobs.csv")


def parse_skills(raw) -> list[str]:
    if pd.isna(raw) or not str(raw).strip():
        return []
    text = str(raw)
    sep = "|" if "|" in text else ","
    return sorted({canonicalize(x) for x in text.split(sep) if x.strip()})


def load_rows(path: str) -> list[dict]:
    df = pd.read_csv(path)
    col = lambda *names: next(n for n in names if n in df.columns)
    t, r, n = col("description", "text"), col("required_skills", "required"), col("nice_to_have_skills", "nice_to_have")
    return [{"text": str(x[t]), "required": parse_skills(x[r]), "nice": parse_skills(x[n])}
            for _, x in df.iterrows()]


def add_typos(text: str, skills: list[str], seed: int = 7) -> str:
    """Stress test: swap two letters inside long skill names (e.g. Kubernetes -> Kubernetse)."""
    rng = random.Random(seed)
    for s in skills:
        if len(s) >= 7 and " " not in s and re.search(re.escape(s), text, re.IGNORECASE):
            i = rng.randint(2, len(s) - 3)
            typo = s[:i] + s[i + 1] + s[i] + s[i + 2:]
            text = re.sub(re.escape(s), typo, text, count=1, flags=re.IGNORECASE)
    return text


def evaluate(rows: list[dict], noisy: bool = False):
    true_all, req_true, nice_true = [], [], []
    preds = {"A": ([], [], []), "B": ([], [], [])}  # all, required, nice
    errors = []
    for row in rows:
        text = add_typos(row["text"], row["required"] + row["nice"]) if noisy else row["text"]
        true_all.append(sorted(set(row["required"]) | set(row["nice"])))
        req_true.append(row["required"])
        nice_true.append(row["nice"])
        for key, fn in (("A", extract_exact), ("B", extract_fuzzy)):
            out = fn(text)
            preds[key][0].append(sorted(set(out["required"]) | set(out["nice_to_have"])))
            preds[key][1].append(out["required"])
            preds[key][2].append(out["nice_to_have"])
            if key == "A" and not noisy:
                got = set(out["required"]) | set(out["nice_to_have"])
                want = set(true_all[-1])
                if got != want:
                    errors.append({"text": text[:90], "missed": sorted(want - got), "extra": sorted(got - want)})
    res = {}
    for key, name in (("A", "Method A (Exact Matching)"), ("B", "Method B (Fuzzy Matching)")):
        res[name] = {
            "all skills": skill_scores(true_all, preds[key][0]),
            "required only": skill_scores(req_true, preds[key][1]),
            "nice_to_have only": skill_scores(nice_true, preds[key][2]),
        }
    return res, errors


def show(title: str, res: dict):
    print(f"\n{title}")
    print(f"{'Method':<28}{'Precision':>11}{'Recall':>9}{'F1':>7}")
    for name, parts in res.items():
        s = parts["all skills"]
        print(f"{name:<28}{s['precision']:>11.3f}{s['recall']:>9.3f}{s['f1']:>7.3f}")


if __name__ == "__main__":
    rows = load_rows(DATA)
    print(f"{len(rows)} jobs, {len(load_catalog())} skill names in the catalogue")
    clean, errors = evaluate(rows)
    noisy, _ = evaluate(rows, noisy=True)
    show("Clean job descriptions (the main result)", clean)
    show("Same jobs with typos in long skill names (stress test)", noisy)
    print("\nRequired / nice_to_have split (clean):")
    for name, parts in clean.items():
        for bucket in ("required only", "nice_to_have only"):
            s = parts[bucket]
            print(f"  {name:<26}{bucket:<19}P={s['precision']:.3f} R={s['recall']:.3f} F1={s['f1']:.3f}")
    json.dump({"clean": clean, "typo_stress_test": noisy, "errors_method_a": errors},
              open(HERE / "results.json", "w"), indent=2)
    print("\nSaved results.json")