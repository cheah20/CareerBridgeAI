### 2. `REPORT.md`

```markdown
# Task #62: Resume Layout Check (Resume X-ray)

## What it does
Inspects uploaded PDF resumes with `pdfplumber` for CareerBridge's **Resume X-ray** feature to detect ATS-unfriendly layout problems (two-column sidebars, borderless split columns, bordered tables, and multi-column card/table grids) versus clean single-column resumes.

## Data
- **Dataset:** 10 full-page synthetic zero-PII PDF resumes generated deterministically via `generate_dataset.py` (`reportlab` + `Pillow`, `seed=42`, Licence: CC0 / Self-generated).
- **Size & Split:** 10 PDF resumes — 5 `clean` single-column resumes (`clean_classic`, `clean_executive_serif`, `clean_modern_indigo`, plus 2 right-aligned date edge cases) and 5 `complex` resumes (`complex_left_sidebar`, `complex_right_sidebar`, `complex_borderless_two_col`, `complex_table_grid`, and `complex_cards_table`). All 10 resumes include a synthetic headshot so evaluation isolates structural layout geometry (tables and columns) rather than image presence. Evaluated across all 10 PDFs (Rule-Based Heuristics applied directly; Random Forest evaluated via 5-fold Stratified Cross-Validation).
- **Feature Extraction:** Parsed each PDF with `pdfplumber` to extract 12 layout geometry features (`num_pages`, `word_count`, `num_tables`, `num_rects`, `num_lines`, `wide_gap_line_ratio`, `multi_word_split_ratio`, `avg_right_seg_chars`, `max_right_seg_chars`, `x0_start_std`, `distinct_col_starts`, `font_size_std`).

## Methods
| Method | How it works, in one sentence |
|---|---|
| Rule-Based Heuristics | Flags a PDF as `complex` whenever `pdfplumber` detects a table (`num_tables >= 1`), fewer than 40 selectable words, or `>= 15%` of text lines with a wide internal horizontal gap. |
| Random Forest (5-Fold CV) | Trains a 200-tree Random Forest classifier on 12 `pdfplumber` layout geometry features to separate true multi-column and table structures from clean single-column edge cases. |

## Results
| Method | Accuracy | Precision | Recall | F1 |
|---|---|---|---|---|
| Rule-Based Heuristics | 0.800 | 0.714 | 1.000 | 0.833 |
| Random Forest (5-Fold CV) | 1.000 | 1.000 | 1.000 | 1.000 |

**Top 8 `pdfplumber` layout features (Random Forest importance):**
`multi_word_split_ratio` (0.1636), `x0_start_std` (0.1501), `avg_right_seg_chars` (0.1480), `max_right_seg_chars` (0.1399), `wide_gap_line_ratio` (0.1320), `num_rects` (0.1252), `font_size_std` (0.0581), `word_count` (0.0467)

**Per-Resume X-ray Diagnostics (`pdfplumber`):**
| Resume File | Expected | Rule | RF (CV) | Detected Layout Issues |
|---|---|---|---|---|
| `resume_01_clean_classic.pdf` | clean | clean | clean | `ats_friendly` |
| `resume_02_clean_right_dates.pdf` | clean | complex | clean | `ats_friendly` |
| `resume_03_clean_right_dates_compact.pdf` | clean | complex | clean | `ats_friendly` |
| `resume_04_clean_executive_serif.pdf` | clean | clean | clean | `ats_friendly` |
| `resume_05_clean_modern_indigo.pdf` | clean | clean | clean | `ats_friendly` |
| `resume_06_complex_left_sidebar.pdf` | complex | complex | complex | `two_column_sidebar` |
| `resume_07_complex_right_sidebar.pdf` | complex | complex | complex | `two_column_sidebar` |
| `resume_08_complex_borderless_two_col.pdf` | complex | complex | complex | `two_column` |
| `resume_09_complex_table_grid.pdf` | complex | complex | complex | `table(1)`, `two_column_sidebar` |
| `resume_10_complex_cards_table.pdf` | complex | complex | complex | `table(1)`, `two_column` |

## Which is better and why
Both methods caught all 5 complex layouts (`1.000` Recall), but **Random Forest (5-Fold CV)** clearly outperformed **Rule-Based Heuristics** on Precision (`1.000` vs. `0.714`) and F1 (`1.000` vs. `0.833`). Simple gap-ratio rules cannot distinguish short right-aligned dates (e.g., `2024 - 2025`) from a genuine second body column, triggering false alarms on clean single-column resumes. Random Forest combined `multi_word_split_ratio`, `x0_start_std`, and right-side character lengths (`avg_right_seg_chars`, `max_right_seg_chars`) to separate true columns and tables with zero false positives. Because this benchmark evaluates 10 synthetic templates, the `1.000` CV score reflects clean template separation rather than guaranteed perfection on arbitrary real-world PDFs; in production **Resume X-ray**, pairing the Random Forest classifier with explicit `pdfplumber` issue tags provides both higher precision and actionable warnings for job seekers.

## Examples it got wrong
*(Random Forest achieved 0 errors under 5-fold CV; mistakes below are from Rule-Based Heuristics)*

| Input (short) | Expected | Got | Why, I think |
|---|---|---|---|
| `resume_02_clean_right_dates.pdf` (`clean_right_dates`) | clean | complex | Right-aligned dates pushed `wide_gap_line_ratio` to `0.1579` (above the `0.15` threshold) even though `multi_word_split_ratio` was `0.0` (no second text column). |
| `resume_03_clean_right_dates_compact.pdf` (`clean_right_dates_compact`) | clean | complex | Fewer bullets per job increased the share of date-heading lines (`wide_gap_line_ratio = 0.1875`), fooling the simple gap rule while Random Forest handled it correctly. |

## How to run it
`python generate_dataset.py && python compare.py`