# Model report

This report summarises existing repository notes, not a new evaluation. Source: [research/README.md](../research/README.md), training scripts in `research/training/`, and runtime code in `app/ml/` and `app/matching/`. No private datasets, weights or local result files were opened.

The notes compare TF-IDF classic models with DeBERTa-v3-small across 45 career categories. They report held-out accuracy of 0.815 for v2 SVM and 0.8821 for v5 Transformer, with v5 macro F1 of 0.8677 and top-three accuracy of 0.9382 on 2,817 test resumes. The fp32 ONNX export preserves the reported PyTorch result. Full int8 quantisation reduced run A accuracy to 0.7835, so it was rejected. These are historical measurements, not validated release results.

The notes describe four epochs, effective batch size sixteen and validation macro F1 selection. Career categories overlap, labels can be noisy, and long resumes lose middle content at the 512-token limit. Local representativeness remains unverified; no hiring accuracy or fairness guarantee follows from these metrics. The registry selects the deployed version at runtime. This clean export cannot establish which model is deployed on an owner's machine.

Fit scoring uses explicit role and skill rules; it is distinct from career-category prediction. Model advice is optional and uses the backend provider client with redaction and existing usage and run limits. UI preparation markers depend on actual successful model responses. Model output never ranks or hides applicants and never authorises contact or hiring. Missing artifacts or unavailable providers must be reported rather than replaced with invented results. Automatic live model changes are not implemented.

Close skill matches use a separate small sentence model and are off by default; see [skill-match.md](skill-match.md).

## Retrain check: v1 against v2 (December 2026)

v2 is a LinearSVC on word TF-IDF, like v1, trained with three changes: 2,700 Malaysian-style template resumes added to the training split only, SQL Developer merged into Database, and gender, race and religion fields removed before scoring. It is registered as a candidate and is **not deployed**. At runtime the registry still deploys v1 (LinearSVC, `model.joblib`); no Transformer is installed, so `transformer.py` (whose docstring still says int8, while the research notes say v5 was exported as fp32) is not used.

The Malaysian set is 900 template resumes (20 per category) from `python -m app.ml.my_resumes test`. The LLM-written set in `synthetic_my_testset.py` needs a paid API, so it was not built. Test and training templates use different names, employers, cities, universities, headings, phrasing, layouts, job titles and seeds, but they share each category's skill lists from the role catalogue.

Both models are scored with SQL Developer and Database counted as one class (`python -m app.ml.evaluate vN --set test|my --merge`). Without the merge, v1 scores 0.815 top-1 and 0.809 macro F1 on the test split.

| Measure | Test split v1 | Test split v2 | Malaysian set v1 | Malaysian set v2 |
|---|---|---|---|---|
| Top-1 accuracy | **0.821** | 0.813 | 0.812 | **0.980** |
| Top-3 accuracy | 0.938 | **0.944** | 0.932 | **0.999** |
| Macro F1 | **0.815** | 0.802 | 0.798 | **0.980** |
| Field top-1 | **0.855** | 0.846 | 0.868 | **0.983** |
| Field top-3 | 0.964 | **0.967** | 0.970 | **1.000** |
| Calibration error (ECE, 15 bins) | 0.124 | **0.121** | **0.156** | 0.195 |

v2 is slightly worse on the held-out test split of 2,817 real resumes. Its high Malaysian score is optimistic because the augmentation comes from the same generator. The template score shows that v2 learned local formats, not that it is better on real Malaysian resumes. Both model files are about 66 MB, and both take about 1.5 ms per resume on CPU in batches. Word plus character n-grams, C of 0.25 or 1, isotonic calibration and no class weights did not beat these settings on a validation split.

**Main confusions.** Test split: SQL Developer and Database (15 between them, so merged), Apparel to Sales (8), Management to Consultant (5), Designing to Web Designing (5). Malaysian set, v1: Web Designing to Designing (20 of 20, all UI/UX titles), Finance to Banking (8), Apparel and Arts to Designing. Web Designing and Designing are kept apart because the app puts them in different fields (ICT and Design). Old models keep working because `friendly()` and `LABEL_TO_FIELD` still cover SQL Developer. The merge is listed in `catalog.LABEL_MERGES`.

**Name-swap check** (`python -m app.ml.fairness v1 v2`). Each Malaysian resume is rewritten with the names of six groups: Malay, Chinese and Indian, each male and female. The rewrite also changes bin, binti, a/l and a/p, gender, race, religion, the third language and he or she.

| Swap | v1 top-1 flip rate | v2 top-1 flip rate | v1 mean score change | v2 mean score change |
|---|---|---|---|---|
| To Malay | 2.4% | 0.1% | 0.008 | 0.003 |
| To Chinese | 0.9% | 0.1% | 0.008 | 0.003 |
| To Indian | 1.4% | 0.3% | 0.008 | 0.003 |
| All | 1.6% | 0.2% | 0.008 | 0.003 |

Removing the personal fields alone brings v1 down to 1.2%. Names still reach both models. This check covers template resumes only and does not show fairness on real applicants.

**Decision.** v1 stays live and v2 is not deployed. The merge is used only by the `--merge` flags of `train` and `evaluate`, and the Database display name is unchanged ("Database Administration"), so the live v1 suggestions look exactly as before. Before any v2 is deployed, it should beat v1 on the real test split and on real, consented Malaysian resumes.
