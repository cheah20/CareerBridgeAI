# Task #72: AI talent simulator counts

The numbers behind the talent simulator page. They come from **counting** made-up profiles, never from AI guessing.

| File | What it is |
|---|---|
| `make_profiles.py` | Makes 400 made-up job seeker profiles -> `profiles.csv` (same seed = same file) |
| `profiles.csv` | The 400 profiles: written skills, years, location, education, plus `true_skills` (answer key, used only by `compare.py`) |
| `talent_counter.py` | The counting: total fit, and for each requirement how many people it shuts out |
| `compare.py` | Compares exact names vs names cleaned by the #71 skill extractor; writes `results.json` |
| `metrics.py` | Score functions from the starter |
| `REPORT.md` | Data, scores, which method is better, examples it got wrong |

Keep this folder inside the repo (`contrib/fiqz/72-talent-count/`): it imports the skill extractor from `../71-skill-extraction/`.

```
pip install -r requirements.txt
python make_profiles.py     # only if you want to rebuild profiles.csv
python compare.py
```

API (in `contrib/fiqz/70-backend-api/main.py`): `POST /recruiter/talent-simulator`

```json
{"skills": ["Flutter", "Dart", "REST API"], "min_years": 1,
 "min_education": "Bachelor's", "locations": ["Kuala Lumpur", "Selangor"]}
```
returns `total` plus, for each requirement, `shut_out_alone`, `fit_without` and `unlocked`.
