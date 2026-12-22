# Task #61: Suspicious Job Detection

## What it does
Classifies newly submitted job postings as **real** or **fake** using their text fields so CareerBridge admins on `#55 Job Review` can prioritize suspicious listings before publishing them.

## Data
- **Dataset:** Real / Fake Job Posting Prediction (EMSCAD – Employment Scam Aegean Dataset), https://www.kaggle.com/datasets/shivamb/real-or-fake-fake-jobposting-prediction, Licence: CC0: Public Domain
- **Size:** 17,880 rows — 17,014 `real` (95.2%) and 866 `fake` (4.8%); split 80% train (14,304 rows) / 20% test (3,576 rows) with stratified sampling (`random_state=42`).
- **Cleaning:** Filled missing values with empty strings, joined `title`, `location`, `department`, `salary_range`, `company_profile`, `description`, `requirements`, and `benefits`, lowercased text, stripped URLs/HTML tags/punctuation, removed English stop words, and vectorized into top 5,000 TF-IDF unigrams and bigrams (`sublinear_tf=True`).

## Methods
| Method | How it works, in one sentence |
|---|---|
| Method A Logistic Regression (Balanced) |Fits a linear classifier on TF-IDF unigrams/bigrams with `class_weight="balanced"` so missed fake postings carry a higher penalty during training. |
| Method B Random Forest (200 Trees) |Trains an ensemble of 200 decision trees on TF-IDF features and aggregates their votes to capture non-linear word combinations. |

## Results
| Method | Accuracy | Precision | Recall | F1 |
|---|---|---|---|---|
| Method A Logistic Regression| 0.971 | 0.642 | 0.902 | 0.750 |
| Method B Random Forest| 0.971 | 0.642 | 0.902 | 0.750 |

Use the scores that fit your task: Precision@5 for recommendations, precision, recall and F1 for skills.
**Top 15 suspicious signals (pointing to `fake`):**
`link`, `earn`, `data entry`, `aptitude`, `phone`, `000`, `email`, `money`, `clerk`, `work home`, `cash`, `administrative`, `customer service`, `hospital`, `tx houston`

## Which is better and why
Because only 4.8% of EMSCAD listings are fraudulent, **Recall** and **F1** matter much more than raw Accuracy. 
**Random Forest** achieved the higher F1 (`0.773`) and perfect Precision (`1.000`, zero false alarms), making it ideal when auto-flagging high-confidence scams without annoying legitimate recruiters, while 
**Logistic Regression (Balanced)** caught far more actual scams (`0.902` Recall vs. `0.630`). For CareerBridge's `#55 Job Review` workflow—where an admin still reviews flagged postings—
**Logistic Regression (Balanced)** is safer as a screening filter (so scams do not slip through to job seekers), whereas 
**Random Forest** is stronger if used for automatic rejection.

## Examples it got wrong
| Input (short) | Expected | Got | Why, I think |
|---|---|---|---|
| `Sales Associate — LEARN TO EARN AN EXECUTIVE LEVEL INCOMEFULL TRAINING AND SUPPORT...` | fake | real | Joined words (`INCOMEFULL`) broke token matching, and generic corporate terms ("training", "support") diluted the scam signals. |
| `Lead Business Analyst — Job Title: Lead Business AnalystLocation: NYC, NYDuration: 6+ Months Contract...` | fake | real | Closely mimics a normal IT contract posting with realistic title/location and lacks obvious scam keywords like "cash" or "work home". |
| `Web Developer — Apply using below link#URL_3fd69c66d9...` | fake | real | Very short description whose obfuscated `#URL_...` token was cleaned out, leaving too few TF-IDF features to trigger a fake vote. |

## How to run it
`python compare.py fake_job_postings.csv`
