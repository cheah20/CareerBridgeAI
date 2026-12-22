# Notes — Task #65 (Safety Test Cases)

## What I did
- Updated `SAFETY_TEST_CASES.md` from 15 tests to **20 simple, clear safety tests** covering **`#54`–`#64`**.
- Used easy English so everyone in the team and the report readers can understand each test.
- Split the tests into 5 groups:
  1. Who Can See What (Access) — `TC-01` to `TC-04`
  2. Trick Questions for AI — `TC-05` to `TC-08`
  3. Bad Files and Bad Text — `TC-09` to `TC-14`
  4. Keeping Secrets Safe (Privacy) — `TC-15` to `TC-17`
  5. Following the Rules — `TC-18` to `TC-20`
- Added **Safe Testing Rules** (fake data only, local computer only, rename `dummy.txt` to `resume.pdf` instead of using a real virus), a **Quick Summary Table**, and an honest **Status** column (`Ready to Test`, `Fake Data Only`, `Test Later`).
- Added missing tests from `#54`–`#64`: `#64` code-in-text-box check (`escapeHTML`) and Excel formula CSV safety, `#62` password-locked PDF (`Error 422`), `#57` hiding personal info and Error 429 backup advice, and `#54`/`#55` two-check publishing rule.

## Notes
- Most backend and AI tests are marked `Test Later` or `Fake Data Only` until we connect FastAPI (`#60`). I did not mark anything `Pass` before testing it for real.
- Check if the final report needs this table as Markdown, Word (`.docx`), or Excel (`.xlsx`), then fill in the real `Pass` / `Fail` results and screenshots.