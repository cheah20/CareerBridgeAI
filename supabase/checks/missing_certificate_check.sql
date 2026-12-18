-- Proves missing certificate is a fixed rejection reason with private trends and guarded calls.
-- Run this check only on a disposable migration replay.
begin;
create temporary table certificate_results(test text, passed boolean) on commit drop;
create function pg_temp.record(test text, passed boolean) returns void language plpgsql as $$
begin
  insert into certificate_results values(test, coalesce(passed, false));
  raise notice '%: %', case when coalesce(passed, false) then 'ok' else 'WRONG' end, test;
end;
$$;
create function pg_temp.refused(statement text) returns boolean language plpgsql as $$
begin
  set local role service_role;
  execute statement;
  reset role;
  return false;
exception when insufficient_privilege or check_violation then
  reset role;
  return true;
end;
$$;
do $$
declare
  seeker uuid := gen_random_uuid(); recruiter uuid := gen_random_uuid(); outsider uuid := gen_random_uuid();
  admin uuid := gen_random_uuid(); company uuid := gen_random_uuid(); job uuid := gen_random_uuid();
  resume uuid := gen_random_uuid(); application uuid := gen_random_uuid();
  a public.applications; displayed text;
begin
  insert into auth.users(id, email, raw_user_meta_data) values
    (seeker, 'certificate-seeker@example.test', '{}'), (admin, 'certificate-admin@example.test', '{}'),
    (recruiter, 'certificate-recruiter@example.test', '{"role":"recruiter"}'),
    (outsider, 'certificate-outsider@example.test', '{"role":"recruiter"}');
  update public.profiles set role = 'admin' where id = admin;
  insert into public.companies(id, name) values (company, 'Synthetic certificates');
  insert into public.company_members(company_id, user_id) values(company, recruiter);
  insert into public.jobs(id, company_id, created_by, title, work_type, work_mode, experience_level, status)
    values(job, company, recruiter, 'Synthetic role', 'full_time', 'remote', 'entry', 'published');
  insert into public.resumes(id, owner_id, file_name, storage_path, mime_type, file_size_bytes, upload_state, upload_slot)
    values(resume, seeker, 'sample.pdf', seeker::text || '/' || resume::text, 'application/pdf', 100, 'completed', 1);
  set local role service_role;
  perform public.complete_resume_upload(seeker, resume);
  reset role;
  insert into public.applications(id, job_id, seeker_id, resume_id) values (application, job, seeker, resume);

  perform pg_temp.record('the reason is one of the fixed values',
    'missing_certificate' = any(enum_range(null::public.application_rejection_reason)::text[]));
  perform pg_temp.record('the five earlier reasons are kept', (
    select count(*) = 5 from unnest(enum_range(null::public.application_rejection_reason)::text[]) as r
    where r in ('skills', 'experience', 'availability', 'role_closed', 'other_candidate')));
  perform pg_temp.record('foreign recruiter refused', pg_temp.refused(format(
    'select public.reject_application(%L,%L,''missing_certificate'')', outsider, application)));
  perform pg_temp.record('seeker cannot reject', pg_temp.refused(format(
    'select public.reject_application(%L,%L,''missing_certificate'')', seeker, application)));
  set local role service_role;
  a := public.reject_application(recruiter, application, 'missing_certificate');
  select count into displayed from public.rejection_trends(admin)
    where reason = 'missing_certificate' and month = to_char(now() at time zone 'UTC', 'YYYY-MM');
  reset role;
  perform pg_temp.record('reason saved with the rejection', a.status = 'rejected' and a.rejection_reason = 'missing_certificate');
  perform pg_temp.record('trends hide a count of one', displayed = 'Fewer than 5');
  perform pg_temp.record('rejection history kept once', (
    select count(*) = 1 from public.application_status_history where application_id = application and to_status = 'rejected'));
  perform pg_temp.record('replay refused', pg_temp.refused(format(
    'select public.reject_application(%L,%L,''missing_certificate'')', recruiter, application)));
  perform pg_temp.record('browser cannot call rejection function', not has_function_privilege(
    'authenticated', 'public.reject_application(uuid,uuid,public.application_rejection_reason)', 'execute'));
end;
$$;
select test, case when passed then 'ok' else 'WRONG' end as result from certificate_results order by test;
select case when bool_and(passed) then 'PASS' else 'FAIL' end as result from certificate_results;
rollback;
