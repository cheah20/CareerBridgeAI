-- Proves rejection reasons are fixed, recruiter-only, private in trends and recorded once.
-- Run this check only on a disposable migration replay.
begin;
create temporary table rejection_results(test text, passed boolean) on commit drop;
create function pg_temp.record(test text, passed boolean) returns void language plpgsql as $$
begin
  insert into rejection_results values(test, coalesce(passed, false));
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
  seeker uuid := gen_random_uuid(); other uuid := gen_random_uuid(); third uuid := gen_random_uuid();
  recruiter uuid := gen_random_uuid(); outsider uuid := gen_random_uuid(); admin uuid := gen_random_uuid();
  company uuid := gen_random_uuid(); job uuid := gen_random_uuid(); resume uuid := gen_random_uuid();
  other_resume uuid := gen_random_uuid(); third_resume uuid := gen_random_uuid();
  application uuid := gen_random_uuid(); second uuid := gen_random_uuid(); third_application uuid := gen_random_uuid();
  a public.applications; n integer; displayed text;
  extra_job uuid; extra_application uuid;
begin
  insert into auth.users(id, email, raw_user_meta_data) values
    (seeker, 'reason-one@example.test', '{}'), (other, 'reason-two@example.test', '{}'),
    (third, 'reason-three@example.test', '{}'), (admin, 'reason-admin@example.test', '{}'),
    (recruiter, 'reason-recruiter@example.test', '{"role":"recruiter"}'),
    (outsider, 'reason-outsider@example.test', '{"role":"recruiter"}');
  update public.profiles set role = 'admin' where id = admin;
  insert into public.companies(id, name) values (company, 'Synthetic reasons');
  insert into public.company_members(company_id, user_id) values(company, recruiter);
  insert into public.jobs(id, company_id, created_by, title, work_type, work_mode, experience_level, status)
    values(job, company, recruiter, 'Synthetic role', 'full_time', 'remote', 'entry', 'published');
  insert into public.resumes(id, owner_id, file_name, storage_path, mime_type, file_size_bytes, upload_state, upload_slot)
    values(resume, seeker, 'sample.pdf', seeker::text || '/' || resume::text, 'application/pdf', 100, 'completed', 1),
      (other_resume, other, 'sample.pdf', other::text || '/' || other_resume::text, 'application/pdf', 100, 'completed', 1),
      (third_resume, third, 'sample.pdf', third::text || '/' || third_resume::text, 'application/pdf', 100, 'completed', 1);
  perform pg_temp.record('new resumes start pending', (
    select count(*) = 3 from public.resumes
    where id in (resume, other_resume, third_resume) and upload_state = 'pending'));
  perform pg_temp.record('pending resume cannot be submitted', pg_temp.refused(format(
    'insert into public.applications(id, job_id, seeker_id, resume_id) values(%L,%L,%L,%L)',
    application, job, seeker, resume)));
  set local role service_role;
  perform public.complete_resume_upload(seeker, resume);
  perform public.complete_resume_upload(other, other_resume);
  perform public.complete_resume_upload(third, third_resume);
  reset role;
  insert into public.applications(id, job_id, seeker_id, resume_id) values
    (application, job, seeker, resume), (second, job, other, other_resume), (third_application, job, third, third_resume);
  perform pg_temp.record('foreign recruiter refused', pg_temp.refused(format(
    'select public.reject_application(%L,%L,''skills'')', outsider, application)));
  perform pg_temp.record('seeker cannot reject', pg_temp.refused(format(
    'select public.reject_application(%L,%L,''skills'')', seeker, application)));
  perform pg_temp.record('old status function cannot omit reason', pg_temp.refused(format(
    'select public.change_application_status(%L,%L,''rejected'')', recruiter, application)));
  perform pg_temp.record('null reason refused', pg_temp.refused(format(
    'select public.reject_application(%L,%L,null)', recruiter, application)));
  perform pg_temp.record('recruiter cannot read trends', pg_temp.refused(format(
    'select * from public.rejection_trends(%L)', recruiter)));
  set local role service_role;
  a := public.reject_application(recruiter, application, 'skills');
  select count into displayed from public.rejection_trends(admin) where reason = 'skills' and month = to_char(now() at time zone 'UTC', 'YYYY-MM');
  reset role;
  perform pg_temp.record('fixed reason saved', a.status = 'rejected' and a.rejection_reason = 'skills');
  perform pg_temp.record('one is suppressed', displayed = 'Fewer than 5');
  select count(*) into n from public.application_status_history where application_id = application and to_status = 'rejected';
  perform pg_temp.record('rejection history kept once', n = 1);
  perform pg_temp.record('rejection records recruiter actor', exists (
    select 1 from public.application_status_history where application_id = application
      and to_status = 'rejected' and changed_by = recruiter));
  perform pg_temp.record('replay refused', pg_temp.refused(format(
    'select public.reject_application(%L,%L,''experience'')', recruiter, application)));
  set local role service_role;
  perform public.reject_application(recruiter, second, 'skills');
  select count into displayed from public.rejection_trends(admin) where reason = 'skills' and month = to_char(now() at time zone 'UTC', 'YYYY-MM');
  reset role;
  perform pg_temp.record('two is suppressed', displayed = 'Fewer than 5');
  set local role service_role;
  perform public.reject_application(recruiter, third_application, 'skills');
  select count into displayed from public.rejection_trends(admin) where reason = 'skills' and month = to_char(now() at time zone 'UTC', 'YYYY-MM');
  reset role;
  perform pg_temp.record('three is suppressed', displayed = 'Fewer than 5');
  for expected in 4..5 loop
    extra_job := gen_random_uuid();
    extra_application := gen_random_uuid();
    insert into public.jobs(id, company_id, created_by, title, work_type, work_mode, experience_level, status)
      values(extra_job, company, recruiter, 'Another synthetic role', 'full_time', 'remote', 'entry', 'published');
    insert into public.applications(id, job_id, seeker_id, resume_id)
      values(extra_application, extra_job, seeker, resume);
    set local role service_role;
    perform public.reject_application(recruiter, extra_application, 'skills');
    select count into displayed from public.rejection_trends(admin)
      where reason = 'skills' and month = to_char(now() at time zone 'UTC', 'YYYY-MM');
    reset role;
    perform pg_temp.record('privacy threshold at ' || expected,
      displayed = case when expected = 4 then 'Fewer than 5' else '5' end);
  end loop;
  perform pg_temp.record('browser cannot call rejection function', not has_function_privilege(
    'authenticated', 'public.reject_application(uuid,uuid,public.application_rejection_reason)', 'execute'));
  perform pg_temp.record('browser cannot call trends function', not has_function_privilege(
    'authenticated', 'public.rejection_trends(uuid)', 'execute'));
  perform set_config('request.jwt.claim.sub', other::text, true);
  set local role authenticated;
  select count(*) into n from public.applications where id = application;
  reset role;
  perform pg_temp.record('other seeker cannot read reason', n = 0);
end;
$$;
select test, case when passed then 'ok' else 'WRONG' end as result from rejection_results order by test;
select case when bool_and(passed) then 'PASS' else 'FAIL' end as result from rejection_results;
rollback;
