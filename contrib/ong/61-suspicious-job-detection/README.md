# Task #61 — Suspicious Job Detection

Compares two machine learning classifiers (**Logistic Regression** vs. **Random Forest**) using TF-IDF text features to detect fraudulent job postings for CareerBridge's `#55 Job Review` risk score pipeline.

| File | What it is |
|---|---|
| `compare.py` | Cleans job text, trains both models on an 80/20 stratified split, prints scores, top scam signals, and sample mistakes, and writes `results.json`. |
| `metrics.py` | Shared classification evaluation helper (`accuracy`, `precision`, `recall`, `f1`). |
| `requirements.txt` | Python dependencies (`pandas`, `scikit-learn`). |
| `REPORT.md` | Evaluation report and model selection justification. |
| `results.json` | Generated metrics and top signals from running `compare.py`. |

## How to run

1. Download `fake_job_postings.csv` from Kaggle: https://www.kaggle.com/datasets/shivamb/real-or-fake-fake-jobposting-prediction and place it inside this folder (do not commit the CSV to GitHub).
2. Run in Anaconda Prompt:
   ```bat
   conda activate careerbridge-team
   pip install -r requirements.txt
   python compare.py fake_job_postings.csv