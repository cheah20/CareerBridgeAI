# Database checks

## `rls_check.sql`: permission (RLS) test

Creates temporary users (2 Job Seekers, 2 Recruiters, 1 Admin, 1 user who tries to sign up as Admin) and sample companies, jobs, resumes and applications inside one transaction. It then checks what each role and a guest can read or change, and **rolls everything back**, so no data is left in the database.

Covers 44 checks: sign-up role rules, Job Seeker / Recruiter / Admin / Guest visibility, blocked direct writes (role change, application status, company verification, job creation), status history, 5-resume limit, 10 MB limit, and duplicate applications.

Resume fixtures reserve pending uploads and complete them before applications are created. Recruiters read only the resume submitted to their company after the jobs migration. The accepted five-resume fixture and rejected sixth reservation check both sides of the upload limit. This script remains necessary for signup guards, company and membership isolation, direct-write denials, status history, file size and duplicate applications. The newer check files do not cover all of those cases.

### Run

From the project root, with the Supabase CLI linked to a project:

```bash
supabase db query --linked -f supabase/checks/rls_check.sql
```

### Read the result

The script reports its result **as an error on purpose**: raising an error is what guarantees the rollback. Ignore `unexpected status 400` and the `--debug` hint, and look for this line:

```
RLS CHECK DONE (rolled back): 0 failed of 44
```

- `0 failed` → all checks passed.
- Any `FAIL n. ...` line shows which rule broke, with the expected and actual value.

Run it again after every change to RLS policies, grants, or triggers.

### Running it in your own Supabase project (team members)

The main project's keys are not shared. To run the checks yourself:

1. Create a free project at [supabase.com](https://supabase.com) (enable **automatic RLS**, disable **automatically expose new tables**).
2. Install the [Supabase CLI](https://supabase.com/docs/guides/cli), then from the project root:

   ```bash
   supabase login
   supabase link --project-ref <your-project-ref>
   supabase db push          # creates the same schema from supabase/migrations
   supabase db query --linked -f supabase/checks/rls_check.sql
   ```

### Jobs and applications

`jobs_applications_check.sql` runs inside a rolled-back transaction with synthetic fixtures. It checks job review, owned completed resumes, duplicate applications, manual status changes, interview details, immutable status history, company review, submitted-file access, removed members and disabled accounts. It also checks private preparation, explicit request sharing and exact draft approval, including changed versions, expiry, foreign actors and replay. A deliberately broadened evidence policy proves the isolation assertion detects a leak. Every assertion prints ok or WRONG; the final result prints PASS or raises FAIL.

Request drafts in this round are entered by a recruiter. These functions do not send messages, invoke a model, or authorise automatic contact. Model drafting and automated actions still require the separate standing-rule checks before they can be added. All mutation actors must come from verified backend identities. Direct clients cannot execute the write functions.

### Recruiter backend

`recruiter_backend_check.sql` adds checks for job close, reopen and deletion, private run checkpoints, stale writes, duplicate preparation, seeker-only job coverage, linked questions, current standing rules and revoked membership. Reopened jobs need another admin review. Model questions need an enabled, unexpired rule in the approval scope allowing `prepare_evidence_request`; recruiter approval of the exact question is still required before sharing. Candidate replies do not update reports until the recruiter explicitly continues preparation. Run this check on a disposable database after all migrations; its fixtures roll back.

### Status actors and error records

`jobs_applications_check.sql` also checks the actor on apply, every forward status change and withdrawal, and refuses backward changes and skipped stages. `rejection_reasons_check.sql` checks the recruiter actor on rejection.

`review_fixes_check.sql` checks immutable structural error events, browser read and write isolation, and recent server-error alerts. Incident preparation requires a current enabled rule, the expected rule and source versions, and a source event within ten minutes. Refused requests are audited but do not count as server failures. Duplicate incident preparation is refused. All fixtures roll back.

`remaining_names_check.sql` checks the company-scoped applicant-name projection, Admin user and deletion names, role refusals, direct RLS isolation and refused client impersonation. Replay it only on the disposable database.

### Outside listings

`external_jobs_check.sql` checks that a listing seen again keeps one row and its first sighting, listings not seen for 14 days are removed, the row cap drops the oldest first, active seekers can read but not write, recruiters see nothing and browsers cannot save listings. Its fixtures roll back.

### Rejection reasons

`missing_certificate_check.sql` checks that "missing certificate" is a fixed rejection reason next to the five earlier ones, that only the owning recruiter can use it, that the history keeps one rejection, that the admin trends hide a count of one and that browsers cannot call the function. Its fixtures roll back. Run it after applying `20261212100000_missing_certificate_reason.sql`.

### Super admin and admin accounts

`super_admin_check.sql` checks the admin-account lifecycle: the first active admin is promoted by the migration, a super admin creates an invited admin, the temporary password state expires and locks, reset and unlock issue a fresh first login, plain admins cannot change roles or touch admin accounts, the last super admin cannot request deletion, and sensitive list/read functions stay backend-only. Its fixtures roll back.
