-- Proves application emails queue once per approved change and stay private.
-- Run this check only on a disposable migration replay.
begin;
create temporary table email_results(test text, passed boolean) on commit drop;
grant insert on pg_temp.email_results to authenticated, service_role;
create function pg_temp.record(test text, passed boolean) returns void language plpgsql as $$
begin
  insert into email_results values (test, coalesce(passed, false));
  raise notice '%: %', case when coalesce(passed, false) then 'ok' else 'WRONG' end, test;
end;
$$;
create function pg_temp.refused(statement text) returns boolean language plpgsql as $$
begin
  set local role service_role;
  execute statement;
  reset role;
  return false;
exception when insufficient_privilege or check_violation or unique_violation then
  reset role;
  return true;
end;
$$;
do $$
declare
  seeker uuid := gen_random_uuid(); recruiter uuid := gen_random_uuid(); foreign_recruiter uuid := gen_random_uuid();
  admin uuid := gen_random_uuid(); company uuid := gen_random_uuid(); foreign_company uuid := gen_random_uuid();
  resume public.resumes; job public.jobs; application public.applications; e public.application_emails;
  first_change bigint; later_change bigint; claimed jsonb; n integer;
begin
  insert into auth.users(id, email, raw_user_meta_data) values
    (seeker, 'mail-seeker@example.test', '{}'), (recruiter, 'mail-recruiter@example.test', '{"role":"recruiter"}'),
    (foreign_recruiter, 'mail-foreign@example.test', '{"role":"recruiter"}'), (admin, 'mail-admin@example.test', '{}');
  update public.profiles set role = 'admin' where id = admin;
  insert into public.companies(id, name) values (company, 'Synthetic X'), (foreign_company, 'Synthetic Y');
  insert into public.company_members(company_id, user_id) values (company, recruiter), (foreign_company, foreign_recruiter);
  set local role service_role;
  job := public.save_company_job(recruiter, company, null,
    '{"title":"Analyst", "description":"Synthetic", "work_type":"full_time", "work_mode":"remote", "experience_level":"entry"}');
  job := public.submit_company_job(recruiter, job.id);
  job := public.review_company_job(admin, job.id, 'published', 'Reviewed for this check.');
  resume := public.reserve_resume(seeker, 'resume.pdf', 'application/pdf', 100);
  perform public.complete_resume_upload(seeker, resume.id);
  application := public.apply_to_job(seeker, job.id, resume.id, null);
  reset role;

  select count(*) into n from public.application_emails where application_id = application.id
    and kind = 'application_received' and recipient_id = seeker and approved_by is null and state = 'queued';
  perform pg_temp.record('applying queues one receipt without approval', n = 1);

  perform pg_temp.record('nothing to email before a status change', pg_temp.refused(format(
    'select public.queue_application_email(%L,%L,%s,''s'',''b'')', recruiter, application.id,
    (select id from public.application_status_history where application_id = application.id))));

  set local role service_role;
  application := public.change_application_status(recruiter, application.id, 'under_review');
  reset role;
  select id into first_change from public.application_status_history where application_id = application.id
    order by changed_at desc, id desc limit 1;
  perform pg_temp.record('foreign recruiter cannot queue an email', pg_temp.refused(format(
    'select public.queue_application_email(%L,%L,%s,''Subject'',''Body'')', foreign_recruiter, application.id, first_change)));
  perform pg_temp.record('seeker cannot queue an email', pg_temp.refused(format(
    'select public.queue_application_email(%L,%L,%s,''Subject'',''Body'')', seeker, application.id, first_change)));
  perform pg_temp.record('empty text is refused', pg_temp.refused(format(
    'select public.queue_application_email(%L,%L,%s,''Subject'','' '')', recruiter, application.id, first_change)));
  set local role service_role;
  e := public.queue_application_email(recruiter, application.id, first_change, 'Subject', 'Body');
  reset role;
  perform pg_temp.record('member queues the approved email', e.kind = 'status_changed' and e.approved_by = recruiter
    and e.subject = 'Subject' and e.state = 'queued');
  perform pg_temp.record('the same change cannot be emailed twice', pg_temp.refused(format(
    'select public.queue_application_email(%L,%L,%s,''Subject'',''Body'')', recruiter, application.id, first_change)));

  set local role service_role;
  application := public.change_application_status(recruiter, application.id, 'shortlisted');
  reset role;
  perform pg_temp.record('an older change cannot be emailed after a newer one', pg_temp.refused(format(
    'select public.queue_application_email(%L,%L,%s,''Old'',''Old'')', recruiter, application.id, first_change)));
  select id into later_change from public.application_status_history where application_id = application.id
    order by changed_at desc, id desc limit 1;
  set local role service_role;
  perform public.seeker_email_settings(seeker, false);
  e := public.queue_application_email(recruiter, application.id, later_change, 'Later', 'Later');
  application := public.change_application_status(recruiter, application.id, 'interview',
    '{"interview_at":"2026-12-01T09:00:00Z","interview_mode":"phone"}');
  select id into later_change from public.application_status_history where application_id = application.id
    order by changed_at desc, id desc limit 1;
  e := public.queue_application_email(recruiter, application.id, later_change, 'Interview', 'Details');
  claimed := public.claim_application_emails(10);
  reset role;
  perform pg_temp.record('interview email is queued with its kind', e.kind = 'interview_arranged');
  perform pg_temp.record('opted out seeker only gets the interview email',
    jsonb_array_length(claimed) = 1 and claimed->0->>'kind' = 'interview_arranged'
    and claimed->0->>'address' = 'mail-seeker@example.test');
  select count(*) into n from public.application_emails where application_id = application.id and state = 'skipped';
  perform pg_temp.record('the other emails are skipped, not sent', n = 3);
  set local role service_role;
  perform public.finish_application_email((claimed->0->>'id')::uuid, 'sent');
  perform pg_temp.record('finishing clears the text', (select subject is null and body is null and state = 'sent'
    from public.application_emails where id = (claimed->0->>'id')::uuid));
  perform pg_temp.record('a finished email is not claimed again', jsonb_array_length(public.claim_application_emails(10)) = 0);
  reset role;
  update public.profiles set account_status = 'disabled' where id = seeker;
  insert into public.application_emails(application_id, recipient_id, kind, event_key)
    values (application.id, seeker, 'interview_arranged', 'manual:' || application.id::text);
  set local role service_role;
  perform pg_temp.record('a disabled recipient is never emailed', jsonb_array_length(public.claim_application_emails(10)) = 0);
  reset role;

  perform set_config('request.jwt.claim.sub', recruiter::text, true);
  set local role authenticated;
  begin
    perform 1 from public.application_emails;
    perform pg_temp.record('signed in users cannot read the outbox', false);
  exception when insufficient_privilege then
    perform pg_temp.record('signed in users cannot read the outbox', true);
  end;
  reset role;

  perform pg_temp.record('only an admin records a model change', pg_temp.refused(format(
    'select public.record_model_change(%L,''deploy'',''v2'',''v1'')', recruiter)));
  perform pg_temp.record('an unknown action is refused', pg_temp.refused(format(
    'select public.record_model_change(%L,''train'',''v2'',''v1'')', admin)));
  set local role service_role;
  perform public.record_model_change(admin, 'deploy', 'v2', 'v1');
  perform public.record_model_change(admin, 'rollback', 'v1', 'v2');
  reset role;
  select count(*) into n from public.admin_audit_events where actor_id = admin
    and event in ('model_deployed', 'model_rolled_back') and note in ('v2 (was v1)', 'v1 (was v2)');
  perform pg_temp.record('model changes leave audit rows', n = 2);
end;
$$;
select case when bool_and(passed) then 'PASS' else 'FAIL' end as result from email_results;
rollback;
