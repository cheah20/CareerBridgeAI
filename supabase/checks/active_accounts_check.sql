-- Proves disabled and pending-deletion accounts lose data access while active ones keep it.
-- Run this check only on a disposable migration replay.
\set ON_ERROR_STOP on
begin;
insert into auth.users (id, email, raw_user_meta_data) values
  ('00000000-0000-0000-0000-00000000000a', 'seeker@example.com', '{"full_name":"Sample Seeker"}'),
  ('00000000-0000-0000-0000-00000000000b', 'active@example.com', '{"role":"recruiter"}'),
  ('00000000-0000-0000-0000-00000000000c', 'disabled@example.com', '{"role":"recruiter"}'),
  ('00000000-0000-0000-0000-00000000000d', 'leaving@example.com', '{"full_name":"Leaving Seeker"}');
insert into public.companies (id, name, verification_status) values ('00000000-0000-0000-0000-0000000000f1', 'Sample Co', 'verified');
insert into public.company_members (company_id, user_id) values
  ('00000000-0000-0000-0000-0000000000f1', '00000000-0000-0000-0000-00000000000b'),
  ('00000000-0000-0000-0000-0000000000f1', '00000000-0000-0000-0000-00000000000c');
insert into public.jobs (id, company_id, title, work_type, work_mode, experience_level, status)
  values ('00000000-0000-0000-0000-0000000000e1', '00000000-0000-0000-0000-0000000000f1', 'Data Analyst', 'full_time', 'on_site', 'junior', 'published');
insert into public.resumes (id, owner_id, file_name, storage_path, mime_type, file_size_bytes) values
  ('00000000-0000-0000-0000-0000000000d1', '00000000-0000-0000-0000-00000000000a', 'cv.pdf', '00000000-0000-0000-0000-00000000000a/cv.pdf', 'application/pdf', 1000),
  ('00000000-0000-0000-0000-0000000000d2', '00000000-0000-0000-0000-00000000000d', 'cv.pdf', '00000000-0000-0000-0000-00000000000d/cv.pdf', 'application/pdf', 1000);
select public.complete_resume_upload(owner_id, id) from public.resumes
  where id in ('00000000-0000-0000-0000-0000000000d1', '00000000-0000-0000-0000-0000000000d2');
insert into public.applications (job_id, seeker_id, resume_id)
  values ('00000000-0000-0000-0000-0000000000e1', '00000000-0000-0000-0000-00000000000a', '00000000-0000-0000-0000-0000000000d1');
update public.profiles set account_status = 'disabled' where id = '00000000-0000-0000-0000-00000000000c';
update public.profiles set account_status = 'pending_deletion' where id = '00000000-0000-0000-0000-00000000000d';

create temp table result (name text, got int, want int);
grant insert on result to authenticated, anon;

set role authenticated;
select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-00000000000b', false);
insert into result values
  ('active recruiter reads applicant profile', (select count(*) from public.profiles where id = '00000000-0000-0000-0000-00000000000a'), 1),
  ('active recruiter reads applications', (select count(*) from public.applications), 1),
  ('active recruiter reads submitted resume metadata', (select count(*) from public.resumes), 1);
with u as (update public.profiles set full_name = 'Active' where id = '00000000-0000-0000-0000-00000000000b' returning 1)
insert into result select 'active recruiter updates own name', count(*), 1 from u;

select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-00000000000c', false);
insert into result values
  ('disabled recruiter reads applicant profile', (select count(*) from public.profiles where id = '00000000-0000-0000-0000-00000000000a'), 0),
  ('disabled recruiter reads applications', (select count(*) from public.applications), 0),
  ('disabled recruiter reads shared resume', (select count(*) from public.resumes), 0),
  ('disabled recruiter reads own status row', (select count(*) from public.profiles where id = '00000000-0000-0000-0000-00000000000c' and account_status = 'disabled'), 1);
with u as (update public.profiles set full_name = 'Back' where id = '00000000-0000-0000-0000-00000000000c' returning 1)
insert into result select 'disabled recruiter updates own name', count(*), 0 from u;

select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-00000000000d', false);
insert into result values ('pending deletion seeker reads own resume', (select count(*) from public.resumes), 0);

select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-00000000000a', false);
insert into result values ('active seeker reads own resume', (select count(*) from public.resumes), 1);

set role anon;
select set_config('request.jwt.claim.sub', '', false);
insert into result values ('guest reads published job', (select count(*) from public.jobs), 1);
reset role;

-- Removing submitted resume access must fail the active recruiter check.
drop policy "Recruiters read submitted resumes" on public.resumes;
set role authenticated;
select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-00000000000b', true);
insert into result values ('counterexample detects missing submitted resume access', (select count(*) from public.resumes), 0);
reset role;
create policy "Recruiters read submitted resumes" on public.resumes for select to authenticated
  using (private.is_resume_shared_with_me(id));

insert into auth.users (id, email) values ('00000000-0000-0000-0000-00000000000e', 'new@example.com');
insert into result values ('signup still creates a profile', (select count(*) from public.profiles where id = '00000000-0000-0000-0000-00000000000e'), 1);

-- Weaken the restriction locally to prove the disabled-owner check catches exposure.
drop policy "Active accounts only" on public.resumes;
set role authenticated;
select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-00000000000d', true);
insert into result values ('counterexample detects missing active resume restriction', (select count(*) from public.resumes), 1);
reset role;
create policy "Active accounts only" on public.resumes as restrictive for all to authenticated
  using ((select private.is_active())) with check ((select private.is_active()));

select name, got, want, case when got = want then 'ok' else 'WRONG' end as check from result;
select case when bool_and(got = want) then 'PASS' else 'FAIL' end as r03 from result;
rollback;
