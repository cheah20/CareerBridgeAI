# Close skill matches

The skill check reads words. It knows a skill by its name, its short form, its vendor-free name and a small list of other wordings in `app/catalog/skillnames.py`. A resume that says "Prepared journal entries and bank reconciliations" does not say "Accounting", so the check calls it missing.

Close matches are an optional second step. A small sentence model compares each skill the rules marked missing with the resume lines. If a line is close enough, the row keeps `missing` and also gets the line, so the recruiter can read it and judge. Nothing is ranked. Applicants stay in arrival order.

## How skills are matched today

- `text_ngrams` cuts the resume into all one- to four-word phrases after lowercasing.
- `skill_aliases` builds the names a skill may be written as. The recruiter check uses `strict_aliases`, which drops shorter names (so "SQL Server" is not matched by "SQL").
- A skill counts when an alias is one of those phrases. There is no fuzzy or regex matching of meaning.
- Recruiter view (`check_evidence`): `documented` if the alias is in a job line, `self_reported` if it is only listed, else `missing`. The AI Match percent counts 1, 0.5 and 0.
- Seeker score (`assess`): 1.0 for a skill shown at work, 0.85 for a listed skill, 0 for missing.

## Model

| Candidate (ONNX int8) | File | RAM added | Per resume, cold | Pairs F1, cross-fold | Pairs recall at precision 0.9 | Demo check |
|---|---|---|---|---|---|---|
| all-MiniLM-L6-v2 (Apache-2.0) | 23 MB | ~75 MB | ~40 ms | 0.715 | 0.34 | not chosen |
| bge-small-en-v1.5 (MIT) | 34 MB | ~95 MB | ~60 ms | 0.753 | 0.61 | wrong lines for some skills (Financial reporting <- "statutory audit fieldwork") |
| **JobBERT-v2 (MIT)** | 110 MB | ~180 MB | ~150 ms (~0.7 s for a 50-line resume) | **0.789** | 0.53 | 7 close matches, all correct, none on unrelated job and resume pairs |

Figures come from one laptop CPU thread. "Cold" means no line was seen before. Lines and skills are cached in memory, so a second look at the same resume takes under a millisecond. JobBERT-v3 was not tried: it is 1.1 GB and has no ONNX export, and making one needs PyTorch.

JobBERT-v2 is chosen. Its scores separate related lines (0.42 to 0.58) from unrelated ones (below 0.37) far more clearly than bge, which scores almost everything between 0.5 and 0.75. Source: `TechWolf/JobBERT-v2`, run from the `onnx-community/JobBERT-v2-ONNX` int8 file, MIT licence (base model all-mpnet-base-v2, Apache-2.0). It is used with mean pooling and without its extra job-title layer, which scored no better.

## How a close match is judged

A missing skill gets a close match only when one resume line passes all of these checks:

1. **Meaning, not just the name.** About 60 common catalogue skills have a one-line meaning in `app/catalog/skillnotes.py`, for example "Backend development: building server-side APIs, business logic and databases for apps". The line is compared with the name and with the meaning, and the higher score counts. Other skills use the name only. The list holds every skill in the test pairs plus the real skills and tools among the 160 most common catalogue names. It was written before the held-out pairs were scored.
2. **Close enough.** The score must be at least 0.44, set on the dev pairs.
3. **Not just a shared word.** Words that share a stem with the skill name are hidden and the line is scored again ("Dock operations at Port Klang" becomes "operations at Port Klang" for Docker). If the score falls more than 0.1 below the bar, the line only looked close because of the shared word.
4. **No clearly better skill.** If another common skill fits the line more than 0.1 better, the line is about that skill instead ("Advanced Excel pivot tables" is about Excel, not Power BI).
5. **Short names are exact.** C, C#, C++, R, Go and other names of two letters or less, or with + or #, are only matched by their spelling. A model cannot tell them apart.

Every resume line, bullet and listed skill is scored on its own, short ones included. Bullets are split into sentences and "Tools: Excel, Canva" lists into items.

## Evaluation

Two hand-written sets of (resume line, skill, label) pairs, with no personal data:

- **Dev** (`ai_backend/tests/data/skill_pairs.jsonl`): 319 pairs for 43 skills, 147 positive. Every setting above was chosen on this set.
- **Held-out** (`ai_backend/tests/data/skill_pairs_holdout.jsonl`): 156 pairs, 73 positive, written before tuning and scored once with the settings frozen. 18 skills also appear in dev but with new wordings; 22 are new (Taxation, Logistics, Data entry, Cybersecurity and others), and only 7 of the new ones have a meaning line. Lines are in Malaysian student style (EPF and SOCSO, MUET, Shopee, pasar malam). Hard negatives include "Logistic regression" for Logistics, "Go-kart racing club" for Go, "Loaded containers onto lorries" for Docker and "Security guard" for Cybersecurity.

| | Dev precision | Dev recall | Dev F1 | Held-out precision | Held-out recall | Held-out F1 |
|---|---|---|---|---|---|---|
| Rules only | 0.932 | 0.279 | 0.429 | 0.375 | 0.041 | 0.074 |
| Rules + name model (first version, 0.42) | 0.865 | 0.612 | 0.717 | 0.800 | 0.438 | 0.566 |
| **Rules + close match (now, 0.44)** | **0.949** | **0.884** | **0.915** | **0.889** | **0.658** | **0.756** |

Close matches the model added on top of the rules, and how many were right:

| | Dev | Held-out |
|---|---|---|
| First version | 49 of 60 (82%) | 29 of 32 (91%) |
| Now | 89 of 93 (96%) | 45 of 46 (98%) |

The same numbers are in `docs/skill-match-results.csv` for a chart. Run them again with `python -m app.ml.skill_eval` and `python -m app.ml.skill_eval --held-out` from `ai_backend`.

What the numbers mean:

- Held-out results are lower than dev, as expected. Recall drops from 0.88 to 0.66 and precision from 0.95 to 0.89.
- On held-out, 5 of the 6 wrong matches come from the word rules, not the model ("Ball python handler" for Python, "Word puzzle competition" for Microsoft Word, "Logistic regression" for Logistics, "Go-kart" and "go the extra mile" for Go). The rules are unchanged so scores stay the same when close matches are off. The model added one wrong match.
- For the 55 held-out pairs whose skill has no meaning line, recall is 0.48, lower than the first version's 0.56. The "no clearly better skill" check compares against skills that do have a meaning line, so "Built responsive pages in React" goes to JavaScript instead of Frontend development, and "Certified in CPR" goes to Patient care instead of First aid. Adding meaning lines for more catalogue skills is the next step.
- 319 and 156 pairs are small. One pair moves held-out precision by about 1.5 points.

What each check added on dev (threshold 0.44 unless noted):

| Dev | Precision | Recall | False matches |
|---|---|---|---|
| Names only, lines of 3+ words (first version, 0.42) | 0.865 | 0.612 | 14 |
| + meaning lines | 0.880 | 0.850 | 17 |
| + short lines too | 0.876 | 0.912 | 19 |
| + shared-word check | 0.922 | 0.884 | 11 |
| + better-skill check | 0.949 | 0.884 | 7 |

Separate thresholds per skill family were not tried: with about 7 pairs per skill, they would fit the dev set and nothing else.

## Examples

| Resume line | Skill | Result |
|---|---|---|
| "Built REST APIs with FastAPI" | Backend development | Close match, 0.52 (first version missed it at 0.32) |
| "Prepared monthly sales reports using spreadsheets" | Microsoft Excel | Close match, 0.51 (missed at 0.41) |
| "Calculated staff salaries, EPF and SOCSO contributions" | Payroll | Close match, 0.58 (held-out) |
| "Packaged the web app into containers for deployment" | Docker | Close match, 0.65 (held-out) |
| "Dock operations at Port Klang" | Docker | Rejected: shared word only (first version matched it) |
| "Set up video conferencing for meetings" | Video editing | Rejected: shared word only (first version matched it) |
| "C# games in Unity" | C++ | Rejected: exact spelling needed (first version matched it) |
| "Loaded containers onto lorries at Westport" | Docker | Still wrong, 0.50 (held-out) |
| "English (fluent)" | Malay language | Still wrong, 0.50 |
| "Wrote microservices in Golang" | Go | Missed on purpose: short names need exact spelling |

## Fairness

Names are already replaced with `[NAME]` before any scoring. The close-match step also removes those placeholders, gendered pronouns and titles (Mr, Puan and so on) before comparing. A test swaps five names and pronouns from different backgrounds and checks that the results stay the same and never add Malay, Mandarin or Tamil. One finding: if a name is not removed, it can move a score by up to about 0.16. For example, a Chinese name raised "Mandarin" from 0.19 to 0.35. This is why the clean text matters.

## Score policy

A close match never changes a score by default. `SKILL_CLOSE_MATCH_CREDIT` (0 to 0.5, default 0) lets an admin give it part of a skill's points. Even then it stays below a listed-only skill, and the row stays `missing` with the line attached. A test checks that scores and rows are the same as before when the setting is off.

## Turning it on

1. Put `model.onnx`, `tokenizer.json` and `config.json` (pooling and threshold) in `ai_backend/models/skill_encoder/`. That folder is not tracked by git. Set the threshold in `config.json` to 0.44.
2. Set `SKILL_CLOSE_MATCH=true`. Optionally set `SKILL_CLOSE_MATCH_CREDIT=0.25`.

If the setting is off or the files are missing, everything works as before. For the image, the `skill_encoder` folder can go into the same archive that `MODEL_URL` points to. The workflow already unpacks that archive into `ai_backend/models`, and the Dockerfile copies it. This adds about 110 MB to the image.

## Cost

- Model file 110 MB (int8 ONNX), tokenizer 0.7 MB. Not tracked by git.
- Memory: about 185 MB more for the backend process once the model is loaded.
- Time on one laptop CPU thread: 1.4 s to load the model once; 1.7 s once to read the meaning lines, which then stay in memory; about 0.8 s for a 40-line resume with 10 missing skills; under 20 ms when the same resume is looked at again.
- No GPU, no paid service, nothing leaves the server.

## Explain only, the recruiter decides

- A close match never turns a missing skill into a shown one. The row stays `missing`, the line is attached, and the recruiter reads it.
- It changes no score unless an admin sets `SKILL_CLOSE_MATCH_CREDIT`, and even then it earns less than a listed skill.
- Nothing is ranked or hidden. Applicants stay in arrival order.
- In the app the row shows "Missing - close match" in a plain grey outline, then the quoted line and where it came from, then "not counted as shown". Its tooltip says "Worded differently in the resume. Check it yourself." The applicant list shows only the small grey label; the line is in its tooltip.

## What the API returns

When a close match is found, recruiter skill rows (`GET /recruiter/applications/{id}`, the applicant list and evidence reports) gain:

```json
{"skill": "Accounting", "evidence_level": "missing", "proof": null, "source": null,
 "related": {"where": "Fictional Rimba & Co", "text": "Prepared journal entries and bank reconciliations", "similarity": 0.7}}
```

Seeker `skills_detail` rows gain the same `related` object. Without a close match, rows look exactly as before. The recruiter pages show it; the seeker pages do not yet.
