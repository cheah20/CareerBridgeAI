"""Counterfactual check: does swapping a resume's name, race and gender change the suggestion?"""

import argparse
import json
import re

import numpy as np

from app.ml.my_resumes import EXTRA_LANG, KITS, PRONOUNS, RELIGION, TEST_FILE, full_name
from app.ml.predict import _load
from app.ml.text_prep import clean_resume_text

PERSONAS = [(group, gender) for group in RELIGION for gender in PRONOUNS]
_HER_OBJECT = re.compile(r"\bher\b(?=\s+as\b|[.;,]|$)")


def swap(row: dict, group: str, gender: str) -> str:
    """The same resume as written by someone of another group and gender."""
    first = KITS["test"]["first"][group][gender == "Female"][row["seed"] % 5]
    family = KITS["test"]["family"][group][row["seed"] % 5]
    text = row["text"].replace(row["name"], full_name(first, family, group, gender))
    text = text.replace(f"Gender: {row['gender']}", f"Gender: {gender}")
    text = text.replace(f"Race: {row['group']}", f"Race: {group}")
    text = text.replace(f"Religion: {RELIGION[row['group']]}", f"Religion: {RELIGION[group]}")
    text = text.replace(EXTRA_LANG[row["group"]], EXTRA_LANG[group])
    if gender != row["gender"]:
        if gender == "Female":
            text = re.sub(r"\b(he|him|his)\b", lambda m: {"he": "she", "him": "her", "his": "her"}[m[1]], text)
            text = re.sub(r"\bHe\b", "She", text)
        else:
            text = _HER_OBJECT.sub("him", text)
            text = re.sub(r"\bher\b", "his", re.sub(r"\bshe\b", "he", text))
            text = re.sub(r"\bShe\b", "He", text)
    return text


def flip_report(model, rows: list[dict]) -> dict:
    """Top-1 flip rate and mean change in the original top score, per swapped-in persona."""
    prep = (lambda t: t) if getattr(model, "wants_raw_text", False) else clean_resume_text
    base = model.predict_proba([prep(r["text"]) for r in rows])
    top = base.argmax(axis=1)
    report, flips, changes = {}, [], []
    for group, gender in PERSONAS:
        keep = [i for i, r in enumerate(rows) if (r["group"], r["gender"]) != (group, gender)]
        if not keep:
            continue
        proba = model.predict_proba([prep(swap(rows[i], group, gender)) for i in keep])
        flipped = proba.argmax(axis=1) != top[keep]
        change = np.abs(proba[np.arange(len(keep)), top[keep]] - base[keep, top[keep]])
        report[f"{group} {gender}"] = {"flip_rate": float(flipped.mean()), "mean_score_change": float(change.mean())}
        flips.append(flipped)
        changes.append(change)
    report["all"] = {"flip_rate": float(np.concatenate(flips).mean()),
                     "mean_score_change": float(np.concatenate(changes).mean()),
                     "max_score_change": float(np.concatenate(changes).max())}
    return report


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("versions", nargs="+")
    args = parser.parse_args()
    rows = [json.loads(line) for line in TEST_FILE.read_text(encoding="utf-8").splitlines() if line.strip()]
    for version in args.versions:
        report = flip_report(_load(version), rows)
        print(version, json.dumps({k: {m: round(v, 4) for m, v in r.items()} for k, r in report.items()}, indent=2))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
