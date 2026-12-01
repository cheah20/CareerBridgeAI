"""
Task #62: Resume Layout Check (Resume X-ray) — Method Comparison

Usage:
    python generate_dataset.py
    python compare.py

Notes:
- Parses all 10 synthetic PDF resumes with `pdfplumber` and detects ATS layout
  risks (tables, two-column splits, low selectable text).
- Compares two methods across all 10 PDFs:
    1. Rule-Based Heuristics (simple pdfplumber table + wide-gap rules)
    2. Random Forest Classifier (12 pdfplumber layout geometry features,
       evaluated via 5-fold Stratified Cross-Validation across all 10 PDFs)
- Outputs a per-resume Resume X-ray diagnostic table, comparison scores,
  feature importances, mistakes, and saves `results.json`.
"""

import json
from collections import Counter
from pathlib import Path

import numpy as np
import pandas as pd
import pdfplumber
from sklearn.ensemble import RandomForestClassifier
from sklearn.model_selection import StratifiedKFold, cross_val_predict

from metrics import classification_scores

LABELS_CSV = Path("labels.csv")

FEATURE_COLS = [
    "num_pages",
    "word_count",
    "num_tables",
    "num_rects",
    "num_lines",
    "wide_gap_line_ratio",
    "multi_word_split_ratio",
    "avg_right_seg_chars",
    "max_right_seg_chars",
    "x0_start_std",
    "distinct_col_starts",
    "font_size_std",
]


def group_words_into_lines(words: list[dict], y_tol: float = 4.5) -> list[list[dict]]:
    if not words:
        return []
    sorted_words = sorted(words, key=lambda w: (w["top"], w["x0"]))
    lines: list[list[dict]] = []
    current_line = [sorted_words[0]]
    current_top = sorted_words[0]["top"]

    for w in sorted_words[1:]:
        if abs(w["top"] - current_top) <= y_tol:
            current_line.append(w)
        else:
            lines.append(sorted(current_line, key=lambda item: item["x0"]))
            current_line = [w]
            current_top = w["top"]
    lines.append(sorted(current_line, key=lambda item: item["x0"]))
    return lines


def extract_pdf_features(pdf_path: str) -> dict:
    """Inspect a PDF resume with pdfplumber and return layout geometry features."""
    num_pages = 0
    total_words = 0
    total_images = 0
    total_tables = 0
    total_rects = 0
    total_lines = 0

    total_text_lines = 0
    wide_gap_lines = 0
    multi_word_split_lines = 0
    right_seg_char_lengths: list[int] = []
    line_x0_starts: list[float] = []
    col_start_buckets: list[int] = []
    font_sizes: list[float] = []

    with pdfplumber.open(pdf_path) as pdf:
        num_pages = len(pdf.pages)
        for page in pdf.pages:
            page_w = float(page.width) or 595.0
            words = page.extract_words(extra_attrs=["size"])
            total_words += len(words)
            total_images += len(page.images)
            total_tables += len(page.find_tables())
            total_rects += len(page.rects)
            total_lines += len(page.lines)

            for w in words:
                sz = w.get("size")
                if sz is not None:
                    font_sizes.append(float(sz))

            lines = group_words_into_lines(words)
            total_text_lines += len(lines)

            for line in lines:
                first_x0 = float(line[0]["x0"])
                line_x0_starts.append(first_x0)
                col_start_buckets.append(int(round(first_x0 / 25.0) * 25))

                if len(line) < 2:
                    continue

                max_gap = 0.0
                split_idx = -1
                for i in range(len(line) - 1):
                    gap = float(line[i + 1]["x0"]) - float(line[i]["x1"])
                    if gap > max_gap:
                        max_gap = gap
                        split_idx = i + 1

                if max_gap > 0.10 * page_w and split_idx > 0:
                    wide_gap_lines += 1
                    left_words = line[:split_idx]
                    right_words = line[split_idx:]
                    right_text = " ".join(w["text"] for w in right_words)
                    right_chars = len(right_text)
                    right_seg_char_lengths.append(right_chars)

                    right_x0 = float(right_words[0]["x0"])
                    col_start_buckets.append(int(round(right_x0 / 25.0) * 25))

                    # True two-column rows have substantial text on both sides (unlike short dates)
                    if len(left_words) >= 2 and len(right_words) >= 3 and right_chars >= 18:
                        multi_word_split_lines += 1

    denom = max(total_text_lines, 1)
    bucket_counts = Counter(col_start_buckets)
    distinct_cols = sum(1 for _, cnt in bucket_counts.items() if cnt >= 3)

    return {
        "num_pages": num_pages,
        "word_count": total_words,
        "num_images": total_images,
        "num_tables": total_tables,
        "num_rects": total_rects,
        "num_lines": total_lines,
        "wide_gap_line_ratio": round(wide_gap_lines / denom, 4),
        "multi_word_split_ratio": round(multi_word_split_lines / denom, 4),
        "avg_right_seg_chars": round(float(np.mean(right_seg_char_lengths)), 2) if right_seg_char_lengths else 0.0,
        "max_right_seg_chars": max(right_seg_char_lengths) if right_seg_char_lengths else 0,
        "x0_start_std": round(float(np.std(line_x0_starts)), 2) if line_x0_starts else 0.0,
        "distinct_col_starts": distinct_cols,
        "font_size_std": round(float(np.std(font_sizes)), 2) if font_sizes else 0.0,
    }


def detect_xray_issues(row: pd.Series) -> list[str]:
    """Return human-readable Resume X-ray layout warnings extracted via pdfplumber."""
    issues = []
    if row["num_tables"] >= 1:
        issues.append(f"table({int(row['num_tables'])})")
    if row["multi_word_split_ratio"] >= 0.12:
        issues.append("two_column")
    elif row["x0_start_std"] >= 35 or (row["wide_gap_line_ratio"] >= 0.15 and row["max_right_seg_chars"] >= 20):
        issues.append("two_column_sidebar")
    if row["word_count"] < 40:
        issues.append("low_text")
    return issues if issues else ["ats_friendly"]


def rule_based_predict(df_features: pd.DataFrame) -> list[str]:
    """
    Method 1: Simple transparent pdfplumber layout rules.
    Flags a resume as `complex` if:
      - any table is detected (`num_tables >= 1`), OR
      - selectable text is very low (`word_count < 40`), OR
      - >= 15% of text lines have a wide internal gap (`wide_gap_line_ratio >= 0.15`).
    """
    preds = []
    for _, row in df_features.iterrows():
        is_complex = (
            row["num_tables"] >= 1
            or row["word_count"] < 40
            or row["wide_gap_line_ratio"] >= 0.15
        )
        preds.append("complex" if is_complex else "clean")
    return preds


def main() -> None:
    if not LABELS_CSV.exists():
        raise FileNotFoundError("labels.csv not found. Please run `python generate_dataset.py` first.")

    meta_df = pd.read_csv(LABELS_CSV)
    print(f"Running pdfplumber Resume X-ray inspection on {len(meta_df)} PDF resumes...")

    feature_rows = [extract_pdf_features(path) for path in meta_df["filename"]]
    feat_df = pd.DataFrame(feature_rows)
    full_df = pd.concat([meta_df, feat_df], axis=1)

    positive_label = "complex"
    clean_count = int((full_df["label"] == "clean").sum())
    complex_count = int((full_df["label"] == "complex").sum())
    avatar_count = int((full_df["num_images"] > 0).sum())
    print(f"Total PDFs: {len(full_df)} | Clean: {clean_count} | Complex: {complex_count} | With Headshot: {avatar_count}")

    X = full_df[FEATURE_COLS]
    y = full_df["label"]

    # Method 1: Rule-Based Heuristics across all 10 PDFs
    rule_preds = rule_based_predict(X)
    rule_scores = classification_scores(y, rule_preds, positive_label)

    # Method 2: Random Forest evaluated via 5-fold Stratified Cross-Validation across all 10 PDFs
    cv = StratifiedKFold(n_splits=5, shuffle=True, random_state=42)
    rf_cv = RandomForestClassifier(n_estimators=200, random_state=42)
    rf_preds = list(cross_val_predict(rf_cv, X, y, cv=cv))
    rf_scores = classification_scores(y, rf_preds, positive_label)

    rf_full = RandomForestClassifier(n_estimators=200, random_state=42)
    rf_full.fit(X, y)

    print("\nResume X-ray Per-File Diagnostic (pdfplumber):")
    print("-" * 105)
    print(f"{'Resume File':<44}{'True':<9}{'Rule':<9}{'RF(CV)':<9}{'Detected Layout Issues'}")
    print("-" * 105)
    xray_reports = []
    for idx, row in full_df.iterrows():
        fname = Path(row["filename"]).name
        issues = detect_xray_issues(row)
        print(f"{fname:<44}{row['label']:<9}{rule_preds[idx]:<9}{rf_preds[idx]:<9}{', '.join(issues)}")
        xray_reports.append({
            "file": fname,
            "subtype": row["subtype"],
            "expected": row["label"],
            "rule_pred": rule_preds[idx],
            "rf_cv_pred": rf_preds[idx],
            "xray_issues": issues,
            "tables": int(row["num_tables"]),
            "images": int(row["num_images"]),
            "words": int(row["word_count"]),
            "wide_gap_ratio": float(row["wide_gap_line_ratio"]),
            "multi_word_split_ratio": float(row["multi_word_split_ratio"]),
        })

    results = {
        "Rule-Based Heuristics": rule_scores,
        "Random Forest (5-Fold CV)": rf_scores,
    }

    print("\n" + "=" * 72)
    print(f"{'Method':<28}{'Accuracy':>10}{'Precision':>11}{'Recall':>10}{'F1':>10}")
    print("-" * 72)
    for name, s in results.items():
        print(f"{name:<28}{s['accuracy']:>10.3f}{s['precision']:>11.3f}{s['recall']:>10.3f}{s['f1']:>10.3f}")
    print("=" * 72)

    importances = sorted(zip(rf_full.feature_importances_, FEATURE_COLS), reverse=True)
    top_features = [{"feature": f, "importance": round(float(imp), 4)} for imp, f in importances[:8]]
    print("\nTop 8 pdfplumber layout features (Random Forest importance):")
    for item in top_features:
        print(f"  - {item['feature']:<26} {item['importance']:.4f}")

    mistakes = {"Rule-Based Heuristics": [], "Random Forest (5-Fold CV)": []}
    for name, preds in [("Rule-Based Heuristics", rule_preds), ("Random Forest (5-Fold CV)", rf_preds)]:
        for idx, row in full_df.iterrows():
            if row["label"] != preds[idx]:
                mistakes[name].append({
                    "file": Path(row["filename"]).name,
                    "subtype": row["subtype"],
                    "expected": row["label"],
                    "got": preds[idx],
                })

    print("\nMistakes summary for REPORT.md:")
    for name, mlist in mistakes.items():
        print(f"  [{name}] ({len(mlist)} mistake(s)):")
        if not mlist:
            print("    None.")
        for m in mlist:
            print(f"    - {m['file']} ({m['subtype']}): expected={m['expected']}, got={m['got']}")

    best_model = max(results, key=lambda k: results[k]["f1"])
    output = {
        "dataset": "10 Full-Page Synthetic Zero-PII PDF Resumes for Resume X-ray (generate_dataset.py)",
        "summary": {
            "total_pdfs": len(full_df),
            "clean_pdfs": clean_count,
            "complex_pdfs": complex_count,
            "pdfs_with_headshot": avatar_count,
            "evaluation": "Full 10-resume evaluation (Rules direct; Random Forest via 5-fold Stratified CV)",
        },
        "results": results,
        "best_method_by_f1": best_model,
        "top_features": top_features,
        "xray_reports": xray_reports,
        "sample_mistakes": mistakes,
    }
    Path("results.json").write_text(json.dumps(output, indent=2, ensure_ascii=False), encoding="utf-8")
    print("\nSaved results.json")


if __name__ == "__main__":
    main()