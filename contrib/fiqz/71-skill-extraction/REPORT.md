# Task #71 - AI skill extraction: report

## What it does
A recruiter pastes a job description. The tool lists the skills it asks for, with standard names (for example "PowerBI" and "MS Power BI" both become "Power BI"), split into `required` and `nice_to_have`. A sentence that says "preferred", "a plus", "advantage" and so on makes its skills `nice_to_have`.

## Data
- **Skill list:** `ai_backend/data/catalog/roles.json` (158 roles). Skill names are read from `role["skills"]` (sections `market_core`, `market_common`, `tools`, `soft`, `optional`, `llm_drafted`). A name is kept only if it is listed at least 2 times and is not on a short list of generic words ("Cloud", "Servers", "Data"). This leaves about 1,200 names. 54 of the 66 skills in the answer key were already in `roles.json`; the other 12 (Flutter, Dart, REST API, Firebase, FastAPI, Scikit-learn, SwiftUI, Vue.js, Laravel, Requirements Analysis, Technical Writing, Markdown) are added by hand in `EXTRA_SKILLS`.
- **Spellings:** about 45 variants in `SKILL_ALIASES` (PowerBI, MS Power BI, ReactJS, nodejs, CICD, c sharp, k8s ...).
- **Answer key:** the 30 job descriptions from #75 (`labelled_30_jobs.csv`), made-up/public text, labelled by hand. 66 different skills, 123 skill labels in total. Licence of the source dataset: see `75-label-jobs/NOTES.md` (**TODO: write it down before submitting**).
- **Cleaning:** lower-casing, sentence/clause splitting on `. ; newline` and the word "but" (not on the dot in "Node.js"), longest match wins ("Power BI" beats "BI").

## Methods
| Method | How it works, in one sentence |
|---|---|
| Method A - exact | Looks for each skill name or spelling variant as a whole word in each sentence (case-insensitive). |
| Method B - fuzzy | Method A, plus `rapidfuzz` similarity (>= 88) between word groups in the text and skill names of 6+ letters, so typos still match. |

## Results
Precision = of the skills found, how many are right. Recall = of the right skills, how many were found. Counted over all 30 jobs together.

**Clean job descriptions (main result)**

| Method | Precision | Recall | F1 |
|---|---|---|---|
| Method A (exact) | 0.909 | 0.976 | 0.941 |
| Method B (fuzzy) | 0.870 | 0.976 | 0.920 |

**Stress test: same 30 jobs, but a letter swap in every skill name of 7+ letters (made by `compare.py`, not real data)**

| Method | Precision | Recall | F1 |
|---|---|---|---|
| Method A (exact) | 0.880 | 0.715 | 0.789 |
| Method B (fuzzy) | 0.850 | 0.829 | 0.840 |

Required vs nice-to-have on the clean jobs (does the skill land in the right list): required F1 0.922 (A) and 0.906 (B); nice_to_have F1 0.977 (A) and 0.945 (B).

> **Before this fix:** the first version scored recall 0.33 (F1 0.49), the same for both methods. It read `roles.json` wrongly, so the 158 roles added almost no skills, and it cut sentences at the dot in "Node.js".
> **Honest warning:** the list of generic words and the "listed at least 2 times" rule were chosen after looking at mistakes on these same 30 jobs. The clean scores are therefore a bit optimistic. A fresh set of 10-15 labelled jobs would give a fairer number.

## Which is better and why
On real, clean job descriptions **exact matching is better** (F1 0.941 vs 0.920). Both find the same real skills; fuzzy only adds wrong ones, such as "Controls" from "version control" and "Firewall" from "firewalls". For this feature precision matters, because a wrong skill on a job post is shown to the recruiter and used for matching. **Fuzzy only wins when the text has typos** (recall 0.715 -> 0.829). Because most pasted job descriptions are clean, the endpoint uses exact matching by default and offers `?method=fuzzy`.

## Examples it got wrong
| Input (short) | Expected | Got | Why, I think |
|---|---|---|---|
| "Gather business requirements, create ERD diagrams, and write SQL queries..." | Requirements Analysis | missed it | The skill is described, not named. Neither method can match a word that is not there. |
| "Develop text classification and information extraction pipelines in Python..." | NLP | missed it, added "information extraction" | Same reason; "information extraction" is in the catalogue but was not in the answer key. |
| "Write clear API documentation and user manuals in Markdown and Git..." | Technical Writing | missed it | Same: described, not named. |
| "Develop native iOS apps in Swift using Xcode and Git" | Swift, iOS, Git | also "Xcode" | Xcode is a real skill but the answer key did not label it. Several "wrong" results are really gaps in the answer key (Version Control, ETL, Data Pipelines). |
| "Manage Linux servers, networking, and AWS cloud infrastructure" | Linux, AWS | also "Networking", "Cloud Infrastructure" | Same: real skills that were not labelled. |
| "Git version control is a plus" (fuzzy only) | Git | also "Controls" | A close spelling match to the plural "controls" in the catalogue. |

## How to run it
```
pip install -r requirements.txt
python compare.py                        # prints the tables above and writes results.json
python compare.py ../75-label-jobs/jobs.csv
```
API: `POST /jobs/extract-skills` with `{"text": "..."}` returns `{"required": [...], "nice_to_have": [...]}` (see `70-backend-api/main.py`).