# Task #89 - Two fictional sample resumes

**What I made**
- Two one-page resumes, both on A4, each saved twice:
  - `resume_strong_mobile_developer.pdf` and `resume_strong_mobile_developer_print_A4.pdf` (Farah Nabilah Rahman, Mobile Developer (Flutter), Kuala Lumpur)
  - `resume_weak_data_analyst.pdf` and `resume_weak_data_analyst_print_A4.pdf` (Adam Irfan Lim, Data Analyst (entry level), Johor Bahru)
- Screen version: one column, 11.5 pt text, colour headings, so it reads well when judges scan it on a phone.
- Print version: same text, black and grey only, 20 mm margins, no coloured areas, fonts embedded, so it prints cleanly in black and white.
- `make_resumes.py` makes all four files (`pip install reportlab`, then `python make_resumes.py`). It looks for a font on your computer: Carlito files next to the script first (free, SIL Open Font Licence), otherwise Calibri, then Arial, from `C:\Windows\Fonts`. The PDFs in this folder were made with Carlito; on Windows the result looks almost the same with Calibri.

**Made-up data only**
- Names, companies (Kite Harbour Digital, Lanternworks Studio, Sunrise Trading, Corner Mart) and schools (Institut Teknologi Seri Bayu, Kolej Komuniti Pelita Timur) are invented. Emails use `example.com` and phone numbers use `000` so they cannot reach anyone. Each page says in its footer that it is fictional.
- I could not check that no real person or company has the same name, so these names are only "made up", not guaranteed unique.

**Why these two (for testing)**
- Strong: 4+ years, Bachelor's, Kuala Lumpur, and every skill has a proof line with a number (Flutter, Dart, REST API, Firebase, Git, CI/CD). It fits the mobile job used in #71 and #72.
- Weaker: Diploma, one 3-month internship, vague lines ("Responsible for data and reports"), no number anywhere, PowerBI and SQL only "basic", Python only "learning", no Power BI/SQL proof, in Johor Bahru. Useful for showing missing skills and weak evidence to the recruiter agent (#73, #74).

**What I was unsure about**
- The footer line makes the page a little less like a real resume. I kept it because the rules ask for made-up data to be clearly made up.
- The file lists Helvetica as a font, but no text uses it (reportlab adds it by default). All visible text uses the embedded font (Carlito, Calibri or Arial).

## Extras (not part of the two required resumes): a good and a bad example
Folder `extras/`. These follow a common resume checklist and are written from scratch; the wording is not copied from any guide.
- `resume_good_accounts_assistant.pdf` / `_print_A4.pdf` (Nadia Farisha Halim, Accounts Assistant, Shah Alam): professional email, area only (no full address), short summary, most recent job first, numbers as proof, full diploma and school name, references "on request", one consistent format.
- `resume_bad_receptionist.pdf` (Aiman Zulkifli, receptionist / admin): every problem is on purpose, so it works as an answer key for testing:
  1. full home address; 2. unprofessional email; 3. no phone number; 4. primary school listed; 5. certificate without a proper name or school; 6. mixed heading styles and date formats; 7. older job listed first; 8. responsibilities with no detail or result; 9. spelling and grammar mistakes ("i work", "1st", "Doing cash"); 10. interests unrelated to the job; 11. references with no job title or organisation.
- If Cheah wants only two resumes in this task, upload `extras/` separately or leave it out.