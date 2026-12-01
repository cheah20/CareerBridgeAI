# Backend (Python, FastAPI)

The part that reads resumes, scores them and talks to the AI. The website calls it.

| Folder | What is inside |
|---|---|
| `app/api/` | The "doors" (web addresses) the website calls |
| `app/services/` | Reading resume files: PDF, Word and photos (OCR) |
| `app/matching/` | The fit score rules |
| `app/llm/` | AI writing with DeepSeek: reading the resume, coach tips |
| `app/ml/` | The career direction model (machine learning) |
| `app/catalog/` | Job titles and skill lists, built from public job data |
| `app/core/` | Settings, login checks, error messages |
| `app/schemas/` | The shape of the data sent to the website |
| `app/cli/` | Small tools to run from the terminal |
| `tests/` | Automatic checks (`python -m pytest`) |
| `tests_e2e/` | A full check against the real running system |
| `data/` | **On the developer's computer only:** datasets, caches, logs, test results |

Model experiments (the training report, GPU training scripts and notebook) are in [research/](../research/README.md).

## Setup (Windows)

Full steps are in the main [README](../README.md#run-it-on-your-computer-windows). Short version, in **Anaconda Prompt**:

```bat
conda activate careerbridge-ai
cd %USERPROFILE%\Downloads\CareerBridgeAI-main\ai_backend
python -m pip install -r requirements.txt
copy .env.example .env
fastapi dev app\main.py
```

Without an AI key in `.env`, the AI parts are skipped and the simple scoring rules are used.

## Inside each folder

### Web addresses the website calls (`app/api/`)

| File | What it is |
|---|---|
| `health.py` | `/health`: is the backend running? |
| `users.py` | `/me`: who is logged in |
| `home.py` | Home page numbers for each user type |
| `testing.py` | Resume analysis in testing mode (only on the developer's computer) |

### Reading resume files (`app/services/`)

| File | What it is |
|---|---|
| `resume_text.py` | Gets the text out of PDF, Word and photo files |
| `layout.py` | Reads columns in the right order |
| `resume_markdown.py` | Tidies the text and removes personal details before the AI sees it |
| `logbook.py` | Saves test results on this computer |

### Fit score rules (`app/matching/`)

| File | What it is |
|---|---|
| `assess.py` | **The main score**: skills, experience and education |
| `roles.py` | Loads the list of job titles |
| `fit.py` | Older, simpler score (used when the AI is not available) |
| `score_resume.py` | Terminal tool to score one resume |

### AI writing (DeepSeek) (`app/llm/`)

| File | What it is |
|---|---|
| `client.py` | Sends questions to DeepSeek, keeps a cache and a usage limit |
| `profile_extract.py` | AI reads the resume into jobs, skills and education |
| `advice.py` | AI writes the short coach tips |
| `redact.py` | Removes personal details |
| `fill_catalog.py` | AI helps fill in skill lists for rare job titles |

The AI does not learn from our data. The cache of its answers is kept in `ai_backend/data/llm/` on the developer's computer.

### Career direction model (machine learning) (`app/ml/`)

| File | What it is |
|---|---|
| `predict.py` | Uses the trained model to guess a career area |
| `train.py` | Trains the models |
| `evaluate.py` | Measures how accurate a model is |
| `compare_models.py` | Compares models side by side |
| `registry.py` | Remembers which model version is in use |
| `other files` | Helpers for preparing data and test resumes |

Training results and the full report are in [research/](../research/README.md). Training logs are kept in `ai_backend/data/training_runs/` on the developer's computer.

### Job titles and skill lists (`app/catalog/`)

| File | What it is |
|---|---|
| `build_roles.py` | Builds the job title list |
| `build_skills.py` | Builds the skill list for each job |
| `skillnames.py` | Cleans skill names and knows that AI = Artificial Intelligence |
| `seed.py` | Loads the lists into the database |
