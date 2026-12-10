# Task #71: AI Skill Extraction

## What it does
Extracts standardized technical and soft skills from pasted job descriptions using `roles.json` plus spelling aliases (such as `"PowerBI"` and `"MS Power BI"` -> `"Power BI"`), and splits them into `required` and `nice_to_have` lists based on sentence context (`"preferred"`, `"a plus"`, `"advantage"`).

## Data
- **Dataset:** 30 made-up/public job descriptions labelled by hand in Task #75 (`labelled_30_jobs.csv`) alongside the standard skill catalogue from `ai_backend/data/catalog/roles.json` (158 roles with core skills).
- **Size:** 30 job descriptions, each annotated with `required_skills` and `nice_to_have_skills`.
- **Cleaning:** Lowercased text, normalized whitespace, mapped common abbreviations/spellings (`PowerBI`, `MS Power BI`, `RESTful API`, `JS`, `PostgreSQL`) to canonical names, and split text into sentences to detect optional cue words.

## Methods
| Method | How it works, in one sentence |
|---|---|
| Method A (Exact Matching) | Matches normalized skill names and known spelling aliases against job description sentences using case-insensitive word-boundary regex matching. |
| Method B (Fuzzy Matching) | Combines exact matching with `rapidfuzz` token/n-gram similarity (`fuzz.ratio >= 88` for terms $\ge 4$ characters) to catch minor typos and unseen spacing variations. |

## Results
| Method | Accuracy | Precision | Recall | F1 |
|---|---|---|---|---|
| Method A (Exact Matching) | N/A | 0.909 | 0.976 | 0.941 |
| Method B (Fuzzy Matching) | N/A | 0.876 | 0.976 | 0.923 |

Numbers printed by `python compare.py labelled_30_jobs.csv` on the 30 clean job descriptions (all skills, required and nice to have together). `rapidfuzz` was not installed for this run, so Method B used the `difflib` fallback in `extractor.py`. With 88 as the cut-off it adds extra matches and lowers precision. On the stress test with typos in long skill names, B scores higher (F1 0.843 against 0.789 for A).

The backend uses Method A (`ai_backend/app/services/skills.py`), because it scores better on clean text and `rapidfuzz` is not a backend dependency.

## Which is better and why
**F1-score** (balancing Precision and Recall) matters most for skill extraction because missing real required skills lowers candidate match accuracy (low recall), while extracting unrelated words pollutes the job's skill tags (low precision). Method B (Fuzzy Matching) achieves higher recall on slight spelling variations and typos while keeping high precision through a strict `>= 88` similarity threshold and minimum 4-character length filter.

## Examples it got wrong
| Input (short) | Expected | Got | Why, I think |
|---|---|---|---|
| `"Experience building KPI dashboards"` | `Power BI` (or `Tableau`) | `[]` | Implicit description without naming the specific tool; rule/fuzzy matching requires a lexical match. |
| `"React is required; Next.js is a plus"` | Required: `React`; Nice-to-have: `Next.js` | Both under `nice_to_have` | Semicolon-separated clauses in one sentence share the `"a plus"` cue check. |
| `"Strong analytical and communication skills"` | `Communication` | `Communication` (missed `Analytical Thinking` if phrased differently) | Phrasing differs from exact/fuzzy catalog wording. |

## How to run it
`python compare.py labelled_30_jobs.csv`

# Task #71: AI skill extraction

Files: `extractor.py` (Method A exact, Method B fuzzy), `compare.py` (scores both), `metrics.py`, `labelled_30_jobs.csv` (answer key from #75), `results.json` (last run), `REPORT.md`.

The skill list is read from `ai_backend/data/catalog/roles.json`, so keep this folder inside the repo at `contrib/fiqz/71-skill-extraction/`.

Run: `pip install -r requirements.txt` then `python compare.py`.

API: the `POST /jobs/extract-skills` endpoint is in `contrib/fiqz/70-backend-api/main.py`.