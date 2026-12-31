-- Proves job reports, take down and restore keep their rules and leave audit rows and brain events.
-- Run this check only on a disposable migration replay.
begin;
create temporary table job_report_results(test text, passed boolean) on commit drop;
create function pg_temp.record(test text, passed boolean) returns void language plpgsql as $$
begin
  insert into job_report_results values (test, coalesce(passed, false));
  raise notice '%: %', case when coalesce(passed, false) then 'ok' else 'WRONG' end, test;
end;
$$;

do $$
declare
  seeker uuid := gen_random_uuid(); admin uuid := gen_random_uuid();
  company uuid := gen_random_uuid(); job uuid := gen_random_uuid();
  r public.job_reports; j public.jobs; twice text; wrong_role text; short_note text;
begin
  insert into auth.users(id, email, raw_user_meta_data) values
    (seeker, 'report-seeker@example.test', '{}'), (admin, 'report-admin@example.test', '{}');
  update public.profiles set role = 'admin' where id = admin;
  insert into public.companies(id, name, verification_status) values (company, 'Synthetic Report Co', 'verified');
  insert into public.jobs(id, company_id, title, work_type, work_mode, experience_level, status)
    values (job, company, 'Easy Online Job', 'full_time', 'remote', 'junior', 'published');

  set local role service_role;
  r := public.report_job(seeker, job, 'asks_for_money', ' Wants RM50 first ');
  begin perform public.report_job(seeker, job, 'other'); twice := 'no';
  exception when check_violation then twice := sqlerrm; end;
  begin perform public.report_job(admin, job, 'other'); wrong_role := 'no';
  exception when insufficient_privilege then wrong_role := sqlerrm; end;
  begin perform public.take_down_job(admin, job, 'short'); short_note := 'no';
  exception when check_violation then short_note := sqlerrm; end;
  j := public.take_down_job(admin, job, 'Asks applicants to pay a fee.');
  reset role;

  perform pg_temp.record('a second open report from the same seeker is refused', twice = 'already_reported');
  perform pg_temp.record('only job seekers can report', wrong_role = 'actor_refused');
  perform pg_temp.record('take down needs a note of 10 characters', short_note = 'review_note_required');
  perform pg_temp.record('report is stored with a trimmed note', r.status = 'open' and r.note = 'Wants RM50 first');
  perform pg_temp.record('take down hides the job and marks it', j.status = 'rejected' and j.taken_down_at is not null);
  perform pg_temp.record('open reports become actioned',
    (select bool_and(status = 'actioned') from public.job_reports where job_id = job));

  set local role service_role;
  j := public.restore_job(admin, job, 'Company proved the job is real.');
  reset role;
  perform pg_temp.record('restore publishes again and clears the mark', j.status = 'published' and j.taken_down_at is null);
  perform pg_temp.record('every admin step has an audit row',
    (select count(*) from public.admin_audit_events where target_id = job
       and event in ('job_taken_down', 'job_restored')) = 2);
  perform pg_temp.record('every step leaves a handled brain event',
    (select count(*) from public.domain_events where entity_id = job and processed_at is not null
       and type in ('job_reported', 'job_taken_down', 'job_restored')) = 3);
  perform pg_temp.record('signed in users cannot read reports directly',
    not has_table_privilege('authenticated', 'public.job_reports', 'select'));
end;
$$;

select case when bool_and(passed) then 'PASS' else 'FAIL' end from job_report_results;
rollback;
