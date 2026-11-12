# Database structure

Apply every file in `supabase/migrations/` in filename order to a disposable Supabase instance before production review. The migrations are the exact column, constraint, function, trigger and RLS contract. Do not replay checks against a live project. The check harness requires Supabase auth and Storage stubs when using plain Postgres. See `supabase/checks/README.md` for execution details.

Profiles reference Auth users. Seeker profiles, resumes, analyses, coach runs and missions belong to an owner. Companies have recruiter memberships; jobs belong to companies; applications join a seeker, published job and completed resume. Status history is immutable. Requests and versioned approvals belong to an application. Private recruitment reports remain separate from material shared with the candidate.

RLS restricts direct browser access. The backend service key bypasses RLS, so stores also name the owner or validate company membership before every resource traversal. Administrative and sensitive mutations use backend-only functions with active actor checks. No service key belongs in a browser. The private resumes bucket uses reserved server-generated paths. Pending uploads cannot be analysed or submitted. Automatic orphan cleanup is incomplete.

Tasks use bounded claims, expiry and fresh tokens. Completion checks source versions and claim ownership. Missions require explicit confirmation. Standing rules are versioned, revocable and expiring; deterministic patrol findings cannot authorise actions. Audit and rule event tables reject updates and deletes. Local patrol findings are disposable and restart loss is visible. Local testing files are separate from signed-in storage and never a fallback.

| Table | Introduced by migration |
|---|---|
| `admin_audit_events` | `20261110220000_admin_backend.sql` |
| `admin_rule_events` | `20261108120000_admin_rules.sql` |
| `admin_standing_rules` | `20261108120000_admin_rules.sql` |
| `agent_actions` | `20261106100000_agents.sql` |
| `agent_approvals` | `20261106100000_agents.sql` |
| `agent_checkpoints` | `20261106100000_agents.sql` |
| `agent_runs` | `20261106100000_agents.sql` |
| `agent_steps` | `20261106100000_agents.sql` |
| `agent_tasks` | `20261109100000_seeker_storage.sql` |
| `application_emails` | `20261111130000_models_emails.sql` |
| `application_requests` | `20261110200000_jobs_applications.sql` |
| `application_status_history` | `20261015220000_initial_schema.sql` |
| `applications` | `20261015220000_initial_schema.sql` |
| `bug_reports` | `20261110220000_admin_backend.sql` |
| `candidate_evidence` | `20261106100000_agents.sql` |
| `companies` | `20261015220000_initial_schema.sql` |
| `company_members` | `20261015220000_initial_schema.sql` |
| `domain_events` | `20261106100000_agents.sql` |
| `helper_drafts` | `20261112090000_helper_preparation.sql` |
| `helper_notice_items` | `20261111150000_job_scout.sql` |
| `helper_notice_batches` | `20261111150000_job_scout.sql` |
| `helper_receipts` | `20261111150000_job_scout.sql` |
| `jobs` | `20261015220000_initial_schema.sql` |
| `mission_steps` | `20261106100000_agents.sql` |
| `missions` | `20261106100000_agents.sql` |
| `notifications` | `20261106100000_agents.sql` |
| `profiles` | `20261015220000_initial_schema.sql` |
| `request_approvals` | `20261110200000_jobs_applications.sql` |
| `resume_analyses` | `20261109100000_seeker_storage.sql` |
| `resumes` | `20261015220000_initial_schema.sql` |
| `seeker_profiles` | `20261015220000_initial_schema.sql` |
| `user_agent_settings` | `20261106100000_agents.sql` |

Later migrations alter these tables and replace functions. Replay all SQL checks, including foreign-user, foreign-company, stale-version, revoked-rule and approval-replay counterexamples. No SQL execution was possible in this round. Existing backup and recovery procedures are in [backup-and-recovery.md](backup-and-recovery.md).

The job scout migration adds `scout` tasks with a job and publication version. Publication events carry a resumable seeker cursor. Helper notice items wait for grouped delivery through the shared daily notification allowance. Structural receipts allow inserts and reads only. `user_agent_settings.job_helper`, `helper_drafts` and `digest_email` default to false and change only through the backend seeker settings function. Pausing cancels unfinished scout tasks and pending helper notices.

The preparation migration adds `draft` tasks: at most three a seeker a day for the best suggested jobs, saved in `helper_drafts` only after the database checks every claimed skill against the seeker's own analysis. A profile change marks older drafts stale. Companies get `auto_reports_by`: when a member turns it on, the tick prepares a rules-only evidence report for every open application as that member, and it stops when the member leaves or is disabled. Due step reminders now ask how the step went.

### Helper summaries

Apply `20261112100000_helper_digest.sql` after helper preparation. `helper_digests` stores one deterministic summary per seeker and UTC day. `helper_digest_mail` stores queued, unknown, sent or cancelled delivery state; an unknown send is never reclaimed. Both are backend only with RLS, as are `helper_advice_seen` and `helper_preference_edits`. The latter keeps the exact previous skill-gap preference for an explicit, version-checked undo. `seeker_profiles.ignored_skill_gaps` records only choices the seeker confirms and never removes jobs from view.

The tick checks three publication events, prepares digests before grouped job notices, and shares the daily notification allowance. Notices older than three days are cancelled even when the allowance is zero. Grouped notices show five job lines, then a count and the jobs link. Digests include suggestions announced since the previous digest. Today reads current useful suggestions separately, including ones already announced. The first digest waits for 23:00 UTC; a delayed tick coalesces missed days into one digest for its current UTC day. Another tick that day cannot create a second digest. Application nudges use the latest status-history identity and only notify the seeker. Replay `supabase/checks/helper_digest_check.sql`, which includes the same matching fixtures exercised by the Python tests.

Apply `20261112120000_autonomy_polish.sql` after the digest fix. The server advances `jobs.draft_version` on edits, independently of publication. Draft task and output identities include that version. Completion locks the job, analysis and profile, checks the worker's job, analysis and profile versions and validates every claim field without accepting nulls. Failed or cancelled tasks may be queued again, within the same three-task daily allowance; saved drafts also have a serialized three-per-day guard.

Automatic report saves lock and recheck membership, company consent and its version on every step. The final report and done state are saved together. Recovery finalizes an existing complete report through the same checks. Digest history keeps at most 20 content lines and an additional remaining count; catch-up includes application updates since the previous digest. With an allowance of at least two, daytime helper notices reserve one slot for the digest. With one slot, the digest replaces that day's helper notice. Unknown digest mail records its claim time and is counted after one hour without being resent.
