"""
Task #61: Suspicious Job Detection — Model Comparison (Logistic Regression vs. Random Forest)

Usage:
    python compare.py fake_job_postings.csv
    python compare.py example.csv

Notes:
- Automatically detects Kaggle EMSCAD columns (`fraudulent` + text fields) or the starter `example.csv` schema (`text`, `label`).
- Evaluates both models on a stratified 80/20 split using Accuracy, Precision, Recall, and F1.
- Extracts top suspicious text signals (unigrams & bigrams) and prints misclassified examples for REPORT.md.
"""

import json
import re
import sys
from pathlib import Path

import pandas as pd
from sklearn.ensemble import RandomForestClassifier
from sklearn.feature_extraction.text import TfidfVectorizer
from sklearn.linear_model import LogisticRegression
from sklearn.model_selection import train_test_split
from sklearn.pipeline import make_pipeline

from metrics import classification_scores

# Default to Kaggle EMSCAD CSV if present; otherwise fall back to example.csv
DEFAULT_DATA = (
    "fake_job_postings.csv"
    if Path("fake_job_postings.csv").exists()
    else "example.csv"
)
DATA_PATH = sys.argv[1] if len(sys.argv) > 1 else DEFAULT_DATA

# Text columns combined from the Kaggle EMSCAD dataset
EMSCAD_TEXT_COLS = [
    "title",
    "location",
    "department",
    "salary_range",
    "company_profile",
    "description",
    "requirements",
    "benefits",
]


def clean_text(raw: str) -> str:
    """Lowercase text, strip URLs/HTML/punctuation noise, and normalize whitespace."""
    text = str(raw).lower()
    text = re.sub(r"https?://\S+|www\.\S+", " ", text)
    text = re.sub(r"<[^>]+>", " ", text)
    text = re.sub(r"[^a-z0-9\s]", " ", text)
    text = re.sub(r"\s+", " ", text).strip()
    return text


def load_dataset(path: str) -> tuple[pd.Series, pd.Series, pd.Series, str]:
    """
    Load either the Kaggle EMSCAD dataset (`fake_job_postings.csv`) or starter `example.csv`.
    Returns: (cleaned_text, raw_preview_title, binary_labels ['real'/'fake'], dataset_mode)
    """
    csv_file = Path(path)
    if not csv_file.exists():
        raise FileNotFoundError(
            f"Dataset file '{path}' not found.\n"
            "Download fake_job_postings.csv from:\n"
            "https://www.kaggle.com/datasets/shivamb/real-or-fake-fake-jobposting-prediction"
        )

    df = pd.read_csv(csv_file)

    # Case 1: Kaggle EMSCAD schema (contains 'fraudulent' target column)
    if "fraudulent" in df.columns:
        present_cols = [c for c in EMSCAD_TEXT_COLS if c in df.columns]
        # Join all relevant job fields into one document per posting
        combined = df[present_cols].fillna("").agg(" ".join, axis=1)
        cleaned = combined.apply(clean_text)

        # Short preview string for inspecting misclassified examples
        titles = df["title"].fillna("(No title)").astype(str)
        snippets = df["description"].fillna("").astype(str).str.replace(r"\s+", " ", regex=True).str.slice(0, 90)
        previews = titles + " — " + snippets

        labels = df["fraudulent"].map({1: "fake", 0: "real"})
        # Drop any rows with unexpected missing labels
        valid_mask = labels.notna()
        return cleaned[valid_mask], previews[valid_mask], labels[valid_mask], "EMSCAD"

    # Case 2: Starter example.csv schema ('text', 'label')
    if {"text", "label"}.issubset(df.columns):
        cleaned = df["text"].fillna("").apply(clean_text)
        previews = df["text"].fillna("").astype(str).str.slice(0, 110)
        labels = df["label"].astype(str).str.lower().str.strip()
        return cleaned, previews, labels, "Starter Example"

    raise ValueError(
        f"Unsupported CSV columns in '{path}'. Expected EMSCAD ('fraudulent' + text columns) "
        "or starter schema ('text', 'label')."
    )


def main() -> None:
    X_text, X_preview, y, mode = load_dataset(DATA_PATH)
    positive_label = "fake"

    total_rows = len(y)
    fake_count = int((y == "fake").sum())
    real_count = int((y == "real").sum())

    print(f"Loaded dataset: {DATA_PATH} [{mode}]")
    print(f"Total rows: {total_rows:,} | Real: {real_count:,} ({real_count/total_rows:.1%}) | Fake: {fake_count:,} ({fake_count/total_rows:.1%})")
    print("-" * 68)

    # Stratified 80/20 split to preserve the real-to-fake ratio across train and test sets
    X_train, X_test, y_train, y_test, _, prev_test = train_test_split(
        X_text,
        y,
        X_preview,
        test_size=0.20,
        random_state=42,
        stratify=y,
    )

    # Two classification pipelines sharing a clean TF-IDF unigram + bigram vectorizer
    methods = {
        "Logistic Regression": make_pipeline(
            TfidfVectorizer(
                lowercase=True,
                stop_words="english",
                ngram_range=(1, 2),
                max_features=5000,
                sublinear_tf=True,
            ),
            # class_weight='balanced' helps detect minority fake job postings (higher recall)
            LogisticRegression(max_iter=1000, class_weight="balanced", random_state=42),
        ),
        "Random Forest": make_pipeline(
            TfidfVectorizer(
                lowercase=True,
                stop_words="english",
                ngram_range=(1, 2),
                max_features=5000,
                sublinear_tf=True,
            ),
            RandomForestClassifier(
                n_estimators=200,
                random_state=42,
                n_jobs=-1,
            ),
        ),
    }

    results = {}
    predictions = {}

    for name, pipeline in methods.items():
        print(f"Training {name}...")
        pipeline.fit(X_train, y_train)
        y_pred = pipeline.predict(X_test)
        predictions[name] = y_pred
        results[name] = classification_scores(y_test, y_pred, positive_label)

    # Print comparison metrics table
    print("\n" + "=" * 68)
    print(f"{'Method':<24}{'Accuracy':>11}{'Precision':>11}{'Recall':>11}{'F1':>11}")
    print("-" * 68)
    for name, s in results.items():
        print(f"{name:<24}{s['accuracy']:>11.3f}{s['precision']:>11.3f}{s['recall']:>11.3f}{s['f1']:>11.3f}")
    print("=" * 68)

    # Extract top words/phrases pushing predictions towards 'fake' from Logistic Regression
    lr_pipe = methods["Logistic Regression"]
    feature_names = lr_pipe[0].get_feature_names_out()
    coef = lr_pipe[1].coef_[0]
    weights = coef if lr_pipe[1].classes_[1] == positive_label else -coef
    top_signals = [w for _, w in sorted(zip(weights, feature_names), reverse=True)[:15]]

    print("\nTop 15 suspicious signals (pointing to 'fake'):")
    print(", ".join(top_signals))

    # Pick the best model by F1 score to collect misclassified examples for REPORT.md
    best_model_name = max(results, key=lambda m: results[m]["f1"])
    best_preds = predictions[best_model_name]

    mistakes = []
    fn_count = 0
    fp_count = 0
    for preview, true_lbl, pred_lbl in zip(prev_test, y_test, best_preds):
        if true_lbl != pred_lbl:
            if true_lbl == "fake" and fn_count < 3:
                mistakes.append({"input": preview, "expected": true_lbl, "got": pred_lbl, "error_type": "False Negative (missed scam)"})
                fn_count += 1
            elif true_lbl == "real" and fp_count < 3:
                mistakes.append({"input": preview, "expected": true_lbl, "got": pred_lbl, "error_type": "False Positive (false alarm)"})
                fp_count += 1
        if fn_count >= 3 and fp_count >= 3:
            break

    print(f"\nSample mistakes from best-F1 model ({best_model_name}) for REPORT.md:")
    for idx, m in enumerate(mistakes, start=1):
        print(f"  {idx}. [{m['error_type']}] Expected={m['expected']} | Got={m['got']}")
        print(f"     Input: {m['input']}")

    # Save structured output to results.json
    output = {
        "dataset": DATA_PATH,
        "dataset_mode": mode,
        "summary": {
            "total_rows": total_rows,
            "real_rows": real_count,
            "fake_rows": fake_count,
            "train_rows": len(X_train),
            "test_rows": len(X_test),
        },
        "results": results,
        "best_model_by_f1": best_model_name,
        "top_signals": top_signals,
        "sample_mistakes": mistakes,
    }
    Path("results.json").write_text(json.dumps(output, indent=2, ensure_ascii=False), encoding="utf-8")
    print("\nSaved results.json")


if __name__ == "__main__":
    main()