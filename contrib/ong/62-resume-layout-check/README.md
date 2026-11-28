# Task #62 — Resume Layout Check (Resume X-ray)

Checks 10 fake PDF resumes (no real personal info) using `pdfplumber` to find layout problems like two columns and tables that can confuse ATS systems. This is for CareerBridge's **Resume X-ray** feature. It compares **Rule-Based Heuristics** (simple rules) against a **Random Forest Classifier (5-Fold CV)** trained on 12 layout features from `pdfplumber`.

| File | What it is |
|---|---|
| `generate_dataset.py` | Creates 10 fake full-page PDF resumes (`synthetic_resumes/` and `labels.csv`). Uses fake headshots in `avatars/` if the folder is there, or draws simple placeholder avatars automatically if not. |
| `compare.py` | Uses `pdfplumber` to read 12 layout features, prints the Resume X-ray check for each resume, compares both methods on all 10 PDFs, and saves `results.json`. |
| `metrics.py` | Shared helper to calculate `accuracy`, `precision`, `recall`, and `f1`. |
| `requirements.txt` | Python packages needed (`pdfplumber`, `reportlab`, `pillow`, `pandas`, `scikit-learn`). |
| `REPORT.md` | Test results, mistakes, and which method works better. |
| `results.json` | Saved scores, top features, and Resume X-ray results for each PDF. |

## How to run

```bat
conda activate careerbridge-team
pip install -r requirements.txt
python generate_dataset.py
python compare.py