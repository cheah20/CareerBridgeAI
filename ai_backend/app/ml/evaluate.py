"""Re-check a saved model on its test set or the Malaysian template set."""

import argparse
import itertools
import json
import time

import numpy as np
import pandas as pd
from sklearn.metrics import f1_score
from sklearn.model_selection import train_test_split

from app.ml import registry
from app.ml.catalog import DATA_DIR, LABEL_MERGES, LABEL_TO_FIELD, MODELS_DIR
from app.ml.my_resumes import TEST_FILE
from app.ml.predict import _load
from app.ml.text_prep import clean_resume_text
from app.ml.train import SEED, TEST_SIZE, load_dataset


def expected_calibration_error(confidence: np.ndarray, correct: np.ndarray, bins: int = 15) -> float:
    edges = np.linspace(0, 1, bins + 1)
    total = 0.0
    for lo, hi in itertools.pairwise(edges):
        inside = (confidence > lo) & (confidence <= hi)
        if inside.any():
            total += inside.mean() * abs(correct[inside].mean() - confidence[inside].mean())
    return float(total)


def _distinct(row) -> list:
    return list(dict.fromkeys(row))


def measure(classes, proba: np.ndarray, y, merge: bool = False) -> dict:
    """Top-1/top-3, macro F1, field accuracy, calibration and the most common mix-ups."""
    order = np.argsort(-proba, axis=1)
    ranked = np.asarray(classes)[order]
    y = np.asarray(y)
    confidence = proba[np.arange(len(y)), order[:, 0]]
    if merge:
        # Score merged labels as one class in both the truth and the ranking.
        to_merged = np.vectorize(lambda label: LABEL_MERGES.get(label, label))
        ranked, y = to_merged(ranked), to_merged(y)
    ranked = [_distinct(row) for row in ranked]
    top1 = np.array([row[0] for row in ranked])
    to_field = lambda label: LABEL_TO_FIELD.get(label, label)
    fields = [_distinct(map(to_field, row)) for row in ranked]
    labels = sorted(set(y))
    per_class = f1_score(y, top1, labels=labels, average=None, zero_division=0)
    mixups = pd.crosstab(pd.Series(y, name="true"), pd.Series(top1, name="predicted")).stack()
    mixups = mixups[[t != p for t, p in mixups.index]].sort_values(ascending=False).head(10)
    return {
        "n": len(y),
        "top1": float(np.mean(top1 == y)),
        "top3": float(np.mean([t in row[:3] for row, t in zip(ranked, y)])),
        "f1_macro": float(f1_score(y, top1, labels=labels, average="macro", zero_division=0)),
        "field_top1": float(np.mean([row[0] == to_field(t) for row, t in zip(fields, y)])),
        "field_top3": float(np.mean([to_field(t) in row[:3] for row, t in zip(fields, y)])),
        "ece": expected_calibration_error(confidence, top1 == y),
        "per_class_f1": {label: round(float(f), 4) for label, f in zip(labels, per_class)},
        "top_confusions": [[t, p, int(n)] for (t, p), n in mixups.items() if n],
    }


def test_split(version: str, model):
    entry = next(v for v in registry.load()["versions"] if v["version"] == version)
    dataset = "kaggle-v1" if entry["dataset"]["name"].startswith("kaggle") else "combined-v2"
    df = load_dataset(dataset)
    _, x_test, _, y_test = train_test_split(df["text"], df["label"], test_size=TEST_SIZE,
                                            stratify=df["label"], random_state=SEED)
    if getattr(model, "wants_raw_text", False):
        # Same rows in the same order, with the original wording.
        raw = pd.read_csv(DATA_DIR / "kaggle_upload" / "careerbridge-resumes-v2" / "test.csv")
        assert raw["label"].tolist() == y_test.tolist(), "test split differs from the export"
        x_test = raw["text"]
    return list(x_test), y_test.to_numpy()


def malaysian_set(model):
    rows = [json.loads(line) for line in TEST_FILE.read_text(encoding="utf-8").splitlines() if line.strip()]
    raw = getattr(model, "wants_raw_text", False)
    return [r["text"] if raw else clean_resume_text(r["text"]) for r in rows], np.array([r["label"] for r in rows])


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("version")
    parser.add_argument("--set", choices=["test", "my"], default="test")
    parser.add_argument("--merge", action="store_true", help="score merged labels (catalog.LABEL_MERGES) as one")
    args = parser.parse_args()

    model = _load(args.version)
    texts, y = test_split(args.version, model) if args.set == "test" else malaysian_set(model)
    t0 = time.perf_counter()
    proba = model.predict_proba(texts)
    result = measure(model.classes_, proba, y, args.merge)
    result["ms_per_resume"] = round((time.perf_counter() - t0) * 1000 / len(texts), 3)

    print(json.dumps({k: round(v, 4) if isinstance(v, float) else v for k, v in result.items()
                      if k != "per_class_f1"}, indent=2))
    name = "evaluation" if args.set == "test" else "evaluation_my"
    out = MODELS_DIR / args.version / f"{name}{'_merged' if args.merge else ''}.json"
    out.write_text(json.dumps(result, indent=2), encoding="utf-8")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
