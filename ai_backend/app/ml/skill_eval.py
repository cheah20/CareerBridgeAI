"""Check close matches on hand-labelled (resume line, skill) pairs: rules alone vs rules + model."""

import argparse
import json
import time
from pathlib import Path

import numpy as np

from app.agents.recruit_tools import strict_aliases
from app.catalog.skillnames import text_ngrams
from app.core.config import BACKEND_DIR
from app.matching.semantic import MODEL_DIR, Encoder, judge

DATA = BACKEND_DIR / "tests" / "data"
PAIRS = DATA / "skill_pairs.jsonl"
HELD_OUT = DATA / "skill_pairs_holdout.jsonl"


def scores(pred: np.ndarray, y: np.ndarray) -> dict:
    tp, fp, fn = int((pred & (y == 1)).sum()), int((pred & (y == 0)).sum()), int((~pred & (y == 1)).sum())
    p = tp / (tp + fp) if tp + fp else 1.0
    r = tp / (tp + fn) if tp + fn else 0.0
    return {"precision": round(p, 3), "recall": round(r, 3), "f1": round(2 * p * r / (p + r), 3) if p + r else 0.0,
            "false_positives": fp}


def load(path: Path = PAIRS) -> list[dict]:
    return [json.loads(line) for line in path.read_text(encoding="utf-8").splitlines() if line.strip()]


def predictions(rows: list[dict], enc: Encoder, threshold: float | None = None) -> dict:
    """Rules, the plain name model the first version used, and the full close-match check, per pair."""
    rules = np.array([bool(strict_aliases(r["skill"]) & text_ngrams(r["text"])) for r in rows])
    if threshold is not None:
        enc.threshold = threshold
    start = time.perf_counter()
    close = np.array([judge(enc, r["skill"], [r["text"]]) is not None for r in rows])
    ms = 1000 * (time.perf_counter() - start) / len(rows)
    sim = (enc.vectors([r["text"] for r in rows]) * enc.vectors([r["skill"] for r in rows])).sum(1)
    plain = sim >= 0.42
    # The first version skipped short lines.
    plain[[len(r["text"].split()) < 3 for r in rows]] = False
    return {"rules": rules, "names only (first version)": rules | plain, "rules + close match": rules | close,
            "close": close, "ms": ms}


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--model", type=Path, default=MODEL_DIR)
    parser.add_argument("--held-out", action="store_true", help="score the held-out pairs instead of the dev pairs")
    parser.add_argument("--sweep", action="store_true", help="show other thresholds too")
    args = parser.parse_args()

    rows = load(HELD_OUT if args.held_out else PAIRS)
    enc = Encoder(args.model)
    y = np.array([r["label"] for r in rows])
    print(f"{len(rows)} pairs, {int(y.sum())} positive")
    for t in (np.round(np.arange(0.40, 0.53, 0.02), 2) if args.sweep else [enc.threshold]):
        out = predictions(rows, enc, float(t))
        print(f"threshold {t:.2f}, {out['ms']:.1f} ms per pair")
        for name in ("rules", "names only (first version)", "rules + close match"):
            print(f"  {name:28}", scores(out[name], y))
        added = out["close"] & ~out["rules"]
        print(f"  close matches shown: {int(added.sum())}, right: {int((added & (y == 1)).sum())}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
