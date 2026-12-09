# Task #72 - AI talent simulator counts: report

## What it does
For a job draft, it counts how many of 400 made-up job seekers meet **every** requirement, then removes one requirement at a time and counts again to show how many people each requirement shuts out. All numbers come from counting the profiles. This report compares two ways of matching skills: exact names, and names cleaned by the skill extraction from #71.

## Data
- **Profiles:** 400 made-up profiles made by `make_profiles.py` (seed 72), saved as `profiles.csv`. Each has an id (P001-P400), the skills as the person *wrote* them, years of experience, location (13 Malaysian states/territories) and education (SPM, Diploma, Bachelor's, Master's, PhD). No names, emails, phone numbers or IC numbers. No public dataset is used, so there is no licence to check.
- **Answer key:** the generator also stores the skills each profile *really* has (`true_skills`). This is what lets us say which candidates a method misses. The API never reads this column.
- **How the skills are written:** 35% of skill entries use another spelling (for example "PowerBI", "MS Excel", "REST APIs", "Flutter SDK", "NodeJS") and 3% of long skill names have a typo. **These rates, the skill frequencies and the education/location shares are my assumptions, not measurements of the real job market.** Real data will have different numbers, so treat the *size* of the differences below as an example, not a forecast.
- **Spellings:** I wrote some variants that the #71 list knows (PowerBI, RESTful API) and some it does not (REST Web Services, JS, Node), so the cleaning cannot fix everything.
- **Test jobs:** 5 job drafts (mobile, data, web, office analyst, backend), each with skills, minimum years, minimum education and locations. Education counts "Bachelor's or higher".

## Methods
| Method | How it works, in one sentence |
|---|---|
| A - exact names | A profile has a skill only if one of its written skills is exactly the name in the job (for example "Flutter"). |
| B - cleaned by #71 | Each written skill goes through the #71 extractor first, so "PowerBI", "ms excel" or "Flutter SDK" become the standard name before counting. |
| B+ - cleaned + fuzzy | Like B, plus the #71 fuzzy matching (`rapidfuzz`) for small typos. |

Counting rules: *total* = profiles meeting all requirements. For each requirement: `shut_out_alone` = profiles that fail it, `fit_without` = profiles that fit if it is removed, `unlocked` = `fit_without` - `total` = people that requirement alone shuts out.

## Results
Counts of candidates who fit, 5 test jobs. "True" is the count from the answer key.

| Job | True | A | B | B+ |
|---|---|---|---|---|
| Mobile developer | 12 | 3 | 9 | 9 |
| Data analyst | 10 | 4 | 10 | 10 |
| Web developer | 11 | 2 | 9 | 9 |
| Office analyst | 21 | 8 | 21 | 21 |
| Backend developer | 2 | 0 | 2 | 2 |
| **All jobs** | **56** | **17** | **51** | **51** |

Are the lists of fitting candidates the right people? (all jobs together)

| Method | Precision | Recall | F1 | Real candidates missed | Wrong candidates added |
|---|---|---|---|---|---|
| A (exact names) | 1.000 | 0.304 | 0.466 | 39 | 0 |
| B (cleaned by #71) | 1.000 | 0.911 | 0.953 | 5 | 0 |
| B+ (cleaned + fuzzy) | 1.000 | 0.911 | 0.953 | 5 | 0 |

What the simulator page would show for the mobile developer job (people each requirement alone shuts out):

| Requirement | True | A | B |
|---|---|---|---|
| Skill: Flutter | 1 | 3 | 1 |
| Skill: Dart | 5 | 8 | 5 |
| Skill: REST API | 9 | 4 | 12 |
| Experience: 1+ years | 2 | 1 | 2 |
| Education: Bachelor's or higher | 6 | 4 | 6 |
| Location: KL / Selangor | 7 | 0 | 5 |
| **Fit all requirements** | **12** | **3** | **9** |

## Which is better and why
**B (cleaned) is much better.** Exact names found only 17 of the 56 candidates who really fit, so a recruiter would see a pool about three times too small and think the job is nearly impossible to fill. B found 51. For this feature **recall matters most**: a missed candidate is a real person the recruiter never learns about, and the whole point of the page is to show the true size of the pool. Precision was 1.000 for every method because cleaning never added a skill a person did not have (in my made-up data; messier real text could cause some wrong matches, as #71 showed).

The per-requirement numbers also change with the method. Under A, "Location" looks like it shuts out nobody (0) only because almost everyone is already shut out by the skills; under B the same requirement shuts out 5. A wrong method can point the recruiter at the wrong requirement to relax.

B+ gave the same counts as B: the typos in these data were not close enough for fuzzy matching (threshold 88) to fix them, so it adds cost and no benefit here.

## Examples it got wrong
| Input (short) | Expected | Got | Why, I think |
|---|---|---|---|
| P152, P225, P234 wrote "REST Web Services" | has REST API | method B misses it | The spelling is not in the #71 list. Adding it to `SKILL_ALIASES` would fix three people. |
| P072 wrote "JS" | has JavaScript | B misses it | Too short and ambiguous to add safely without a rule. |
| P373 wrote "Node" | has Node.js | B misses it | "Node" alone is not in the list, because it can mean other things. |
| P109 wrote "EXCEL" (Office analyst job) | has Excel | A misses it | Exact matching is case-sensitive, so a different case counts as a different skill. B cleans it. |
| P262 wrote "PowerBI", P205 wrote "MS Power BI" | has Power BI | A misses both | A needs the exact spelling; B knows these spellings from #71. |
| P306 wrote "Dart language", P161 wrote "Google Flutter" | has Dart / Flutter | A misses both | Extra words around the skill name. B finds the name inside the entry. |

## How to run it
```
python make_profiles.py
python compare.py
```
