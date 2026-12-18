-- Proves recruiter job lifecycle, run checkpoints, sharing rules and backend-only writes.
-- Run this check only on a disposable migration replay.
begin;
create temporary table recruiter_results(test text, passed boolean) on commit drop;
create function pg_temp.record(test text, passed boolean) returns void language plpgsql as $$
begin
  insert into recruiter_results values (test, coalesce(passed, false));
  raise notice '%: %', case when coalesce(passed, false) then 'ok' else 'WRONG' end, test;
end;
$$;
create function pg_temp.refused(statement text) returns boolean language plpgsql as $$
begin
  set local role service_role;
  execute statement;
  reset role;
  return false;
exception when insufficient_privilege or check_violation or unique_violation or serialization_failure
  or not_null_violation then
  reset role;
  return true;
end;
$$;
do $$
declare
  seeker uuid := gen_random_uuid(); recruiter uuid := gen_random_uuid(); other uuid := gen_random_uuid();
  admin uuid := gen_random_uuid(); rule uuid := gen_random_uuid();
  request public.application_requests; approval public.request_approvals;
  company uuid := gen_random_uuid(); job public.jobs; draft public.jobs; resume public.resumes;
  application public.applications; run public.agent_runs; duplicate public.agent_runs;
  packed jsonb; version integer; rows jsonb; permitted boolean;
begin
  insert into auth.users(id, email, raw_user_meta_data) values
    (seeker, 'backend-seeker@example.test', '{}'),
    (recruiter, 'backend-recruiter@example.test', '{"role":"recruiter"}'),
    (other, 'backend-other@example.test', '{"role":"recruiter"}'),
    (admin, 'backend-admin@example.test', '{}');
  update public.profiles set role = 'admin' where id = admin;
  insert into public.companies(id, name) values (company, 'Synthetic Company');
  insert into public.company_members(company_id, user_id) values (company, recruiter);
  insert into public.jobs(company_id, title, work_type, work_mode, experience_level, status, required_skills)
    values (company, 'Synthetic analyst', 'full_time', 'remote', 'entry', 'published', array['SQL']) returning * into job;
  set local role service_role;
  resume := public.reserve_resume(seeker, 'synthetic.pdf', 'application/pdf', 100);
  resume := public.complete_resume_upload(seeker, resume.id);
  application := public.apply_to_job(seeker, job.id, resume.id, null);
  run := public.start_application_preparation(recruiter, application.id, 'Prepare skill evidence');
  duplicate := public.start_application_preparation(recruiter, application.id, 'Prepare skill evidence');
  reset role;
  perform pg_temp.record('repeat preparation returns the same run', run.id = duplicate.id);
  perform pg_temp.record('foreign recruiter cannot prepare', pg_temp.refused(format(
    'select public.start_application_preparation(%L,%L,%L)', other, application.id, 'Prepare skill evidence')));
  packed := jsonb_build_object('ctx', jsonb_build_object('company_id', company, 'application_id', application.id));
  set local role service_role;
  version := public.save_recruitment_run(recruiter, run.id, run.version, 'running', packed, null, '{}', '{}', 1);
  reset role;
  perform pg_temp.record('run checkpoint and version saved', version = run.version + 1 and exists (
    select 1 from public.agent_checkpoints where run_id = run.id));
  perform pg_temp.record('stale run cannot overwrite', pg_temp.refused(format(
    'select public.save_recruitment_run(%L,%L,%s,''running'',%L,null,''{}'',''{}'',1)', recruiter, run.id, run.version, packed)));
  perform pg_temp.record('source application cannot change', pg_temp.refused(format(
    'select public.save_recruitment_run(%L,%L,%s,''running'',%L,null,''{}'',''{}'',1)', recruiter, run.id, version,
    jsonb_build_object('ctx', jsonb_build_object('company_id', company, 'application_id', gen_random_uuid())))));
  perform pg_temp.record('foreign recruiter cannot save run', pg_temp.refused(format(
    'select public.save_recruitment_run(%L,%L,%s,''running'',%L,null,''{}'',''{}'',1)', other, run.id, version, packed)));
  perform pg_temp.record('foreign recruiter cannot close job', pg_temp.refused(format(
    'select public.manage_company_job(%L,%L,%L,''close'')', other, company, job.id)));
  perform pg_temp.record('seeker cannot close job', pg_temp.refused(format(
    'select public.manage_company_job(%L,%L,%L,''close'')', seeker, company, job.id)));
  set local role service_role;
  job := public.manage_company_job(recruiter, company, job.id, 'close');
  reset role;
  perform pg_temp.record('close changes published job', job.status = 'closed');
  perform pg_temp.record('duplicate close refused', pg_temp.refused(format(
    'select public.manage_company_job(%L,%L,%L,''close'')', recruiter, company, job.id)));
  set local role service_role;
  job := public.manage_company_job(recruiter, company, job.id, 'reopen');
  reset role;
  perform pg_temp.record('reopen needs another review', job.status = 'pending_review' and job.published_at is null);
  perform pg_temp.record('delete submitted job refused', pg_temp.refused(format(
    'select public.manage_company_job(%L,%L,%L,''delete'')', recruiter, company, job.id)));
  set local role service_role;
  draft := public.save_company_job(recruiter, company, null,
    '{"title":"Synthetic draft","work_type":"full_time","work_mode":"remote","experience_level":"entry"}');
  draft := public.manage_company_job(recruiter, company, draft.id, 'delete');
  reset role;
  perform pg_temp.record('draft deletion works', not exists (select 1 from public.jobs where id = draft.id));
  perform pg_temp.record('recommendations reject recruiter', pg_temp.refused(format(
    'select public.recommended_jobs(%L,20,0)', recruiter)));
  perform pg_temp.record('recommendations reject unbounded page', pg_temp.refused(format(
    'select public.recommended_jobs(%L,101,0)', seeker)));
  set local role service_role;
  perform public.save_seeker_profile(seeker, '{"skills":["SQL"]}');
  rows := public.recommended_jobs(seeker, 20, 0);
  reset role;
  perform pg_temp.record('recommendations omit unpublished jobs', not exists (
    select 1 from jsonb_array_elements(rows) r where r->>'id' = job.id::text));
  insert into public.jobs(company_id, title, work_type, work_mode, experience_level, status, required_skills)
    values (company, 'Synthetic SQL role', 'full_time', 'remote', 'entry', 'published', array['SQL']);
  set local role service_role;
  rows := public.recommended_jobs(seeker, 1, 0);
  reset role;
  perform pg_temp.record('own skills determine coverage', (rows->0->>'coverage')::numeric = 1);
  set local role service_role;
  perform public.contact_preparation_allowed(recruiter, application.id);
  perform public.contact_preparation_allowed(recruiter, application.id);
  reset role;
  perform pg_temp.record('missing rule creates one minimal notice', (select count(*) from public.domain_events
    where type = 'contact_preparation_blocked' and entity_id = application.id and payload = '{}') = 1);
  insert into public.admin_standing_rules(id, enabled, scope, allowed_action_ids, expires_at, approved_by, approved_at)
    values (rule, true, 'approval', array['prepare_evidence_request'], clock_timestamp() + interval '1 hour', admin, clock_timestamp());
  set local role service_role;
  permitted := public.contact_preparation_allowed(recruiter, application.id);
  version := public.save_recruitment_run(recruiter, run.id, version, 'paused_for_approval', packed, null, '{}',
    '{"waiting_for":"approval","draft":{"skill":"SQL","question":"Please describe SQL evidence."}}', 1);
  request := public.draft_preparation_request(recruiter, application.id, run.id, version);
  approval := public.approve_application_request(recruiter, request.id, request.version, request.draft, clock_timestamp() + interval '1 hour');
  reset role;
  perform pg_temp.record('active versioned rule permits preparation', permitted);
  perform pg_temp.record('question uses persisted draft and run', request.run_id = run.id and request.skill = 'SQL'
    and request.draft = 'Please describe SQL evidence.');
  perform pg_temp.record('duplicate preparation question refused', pg_temp.refused(format(
    'select public.draft_preparation_request(%L,%L,%L,%s)', recruiter, application.id, run.id, version)));
  update public.admin_standing_rules set enabled = false, version = public.admin_standing_rules.version + 1 where id = rule;
  perform pg_temp.record('revoked rule blocks linked share', pg_temp.refused(format(
    'select public.share_application_request(%L,%L,%L)', recruiter, request.id, approval.id)));
  perform pg_temp.record('blocked share preserves approval', (select consumed_at is null from public.request_approvals where id = approval.id));
  update public.admin_standing_rules set enabled = true, version = public.admin_standing_rules.version + 1 where id = rule;
  perform pg_temp.record('changed rule blocks old draft', pg_temp.refused(format(
    'select public.share_application_request(%L,%L,%L)', recruiter, request.id, approval.id)));
  set local role service_role;
  request := public.save_application_request(recruiter, application.id, request.id, request.version, request.draft);
  approval := public.approve_application_request(recruiter, request.id, request.version, request.draft, clock_timestamp() + interval '1 hour');
  reset role;
  update public.admin_standing_rules set expires_at = clock_timestamp() - interval '1 second' where id = rule;
  perform pg_temp.record('expired bound rule blocks linked share', pg_temp.refused(format(
    'select public.share_application_request(%L,%L,%L)', recruiter, request.id, approval.id)));
  perform pg_temp.record('expired rule preserves exact approval', (select consumed_at is null from public.request_approvals where id = approval.id));
  update public.admin_standing_rules set expires_at = clock_timestamp() + interval '1 hour' where id = rule;
  set local role service_role;
  request := public.share_application_request(recruiter, request.id, approval.id);
  request := public.reply_application_request(seeker, request.id, 'I used SQL in a project.');
  reset role;
  perform pg_temp.record('share moves report to candidate wait', exists (select 1 from public.agent_checkpoints
    where run_id = run.id and waiting_for = 'candidate' and state->>'waiting_for' = 'candidate'));
  perform pg_temp.record('candidate reply belongs to shared question', request.reply = 'I used SQL in a project.');
  delete from public.company_members where user_id = recruiter;
  perform pg_temp.record('revoked member cannot save', pg_temp.refused(format(
    'select public.save_recruitment_run(%L,%L,%s,''running'',%L,null,''{}'',''{}'',1)', recruiter, run.id, version, packed)));
  perform pg_temp.record('revoked member cannot reopen', pg_temp.refused(format(
    'select public.manage_company_job(%L,%L,%L,''reopen'')', recruiter, company, job.id)));
  perform pg_temp.record('authenticated cannot call actor rpc', not has_function_privilege('authenticated',
    'public.save_recruitment_run(uuid,uuid,integer,public.run_status,jsonb,text,jsonb,jsonb,integer)', 'execute'));
  perform pg_temp.record('anonymous cannot call job mutation', not has_function_privilege('anon',
    'public.manage_company_job(uuid,uuid,uuid,text)', 'execute'));
end;
$$;
select case when bool_and(passed) then 'PASS' else 'FAIL' end as result from recruiter_results;
do $$ begin
  if exists (select 1 from recruiter_results where not passed) then raise exception 'FAIL: recruiter backend'; end if;
end; $$;
rollback;
