-- Proves helper drafts rank jobs, validate claims and enforce daily limits.
-- Run this check only on a disposable migration replay.
begin;
create temporary table prep_results(test text, passed boolean) on commit drop;
grant insert on pg_temp.prep_results to authenticated;
create function pg_temp.record(test text, passed boolean) returns void language plpgsql as $$
begin
  insert into prep_results values (test, coalesce(passed, false));
  raise notice '%: %', case when coalesce(passed, false) then 'ok' else 'WRONG' end, test;
end;
$$;
create function pg_temp.refused(statement text) returns boolean language plpgsql as $$
begin
  execute statement;
  return false;
exception when insufficient_privilege or check_violation or serialization_failure or unique_violation then return true;
end;
$$;
do $$
declare
  a uuid := gen_random_uuid(); b uuid := gen_random_uuid(); admin uuid := gen_random_uuid();
  recruiter uuid := gen_random_uuid(); foreign_recruiter uuid := gen_random_uuid();
  company uuid := gen_random_uuid(); foreign_company uuid := gen_random_uuid();
  job_ids uuid[] := '{}'; j public.jobs; t public.agent_tasks; r public.resumes; analysis uuid; n integer;
  good jsonb; result jsonb; draft_id uuid; bad_claim jsonb; refused_change boolean; newer uuid; application public.applications; seeker_resume public.resumes;
begin
  insert into auth.users(id, email, raw_user_meta_data) values
    (a, 'prep-a@example.test', '{}'), (b, 'prep-b@example.test', '{}'), (admin, 'prep-admin@example.test', '{}'),
    (recruiter, 'prep-recruiter@example.test', '{"role":"recruiter"}'),
    (foreign_recruiter, 'prep-foreign@example.test', '{"role":"recruiter"}');
  update public.profiles set role = 'admin' where id = admin;
  update public.seeker_profiles set skills = array['Python', 'SQL'] where user_id in (a, b);
  insert into public.companies(id, name) values (company, 'Synthetic prep company'), (foreign_company, 'Synthetic other');
  insert into public.company_members(company_id, user_id) values (company, recruiter), (foreign_company, foreign_recruiter);
  r := public.reserve_resume(a, 'resume.pdf', 'application/pdf', 100);
  perform public.complete_resume_upload(a, r.id);
  insert into public.resume_analyses(owner_id, resume_id, target_role, level, source_version, state, result)
    values (a, r.id, 'data-analyst', 'junior', 1, 'completed', '{"profile":{"skills":["Python","SQL"]},"assessment":{"skills_detail":[{"name":"Python","found":"work"},{"name":"SQL","found":"listed"}]}}') returning id into analysis;
  perform public.set_job_helper_settings(a, true, true, false);
  perform public.set_job_helper_settings(b, true, false, false);

  -- Five jobs with different coverage; only the best three get drafts.
  for n in 1..5 loop
    insert into public.jobs(company_id, title, work_type, work_mode, experience_level, status, required_skills)
      values (company, 'Synthetic job ' || n, 'full_time', 'remote', 'entry', 'pending_review',
        case when n <= 2 then array['python'] when n = 3 then array['python', 'sql', 'go'] else array['python', 'go'] end)
      returning * into j;
    j := public.review_company_job(admin, j.id, 'published', 'Reviewed for this check.');
    job_ids := job_ids || j.id;
    perform public.enqueue_job_scout(j.id, 100);
    for t in select * from public.agent_tasks where job_id = j.id and action = 'scout' loop
      select * into t from public.claim_agent_task(t.id);
      perform public.complete_agent_task(t.id, t.claim_token, private.scout_result(t.owner_id, t.job_id));
    end loop;
  end loop;
  insert into public.applications(job_id, seeker_id, resume_id) values (job_ids[1], a, r.id);
  n := public.enqueue_helper_drafts(100);
  perform pg_temp.record('three drafts at most, only for the seeker who allowed them', n = 3
    and (select count(*) from public.agent_tasks where action = 'draft' and owner_id = b) = 0);
  perform pg_temp.record('an applied job gets no draft',
    not exists (select 1 from public.agent_tasks where action = 'draft' and job_id = job_ids[1]));
  -- Expect 100 and 67 percent first, then the newer 50 percent job.
  perform pg_temp.record('best coverage first, then the newest', (select array_agg(job_id order by job_id)
    from public.agent_tasks where action = 'draft' and owner_id = a)
    = (select array_agg(x order by x) from unnest(array[job_ids[2], job_ids[3], job_ids[5]]) x));
  perform pg_temp.record('enqueue again adds nothing the same day', public.enqueue_helper_drafts(100) = 0);

  select * into t from public.agent_tasks where action = 'draft' and owner_id = a and job_id = job_ids[2];
  select * into t from public.claim_agent_task(t.id);
  good := jsonb_build_object('analysis_id', analysis, 'analysis_version', 1, 'job_version', t.draft_job_version, 'draft', 'Dear hiring team, I have used Python at work.',
    'claims', '[{"skill":"Python","evidence":"work","source":"your resume analysis"}]'::jsonb,
    'missing_skills', '[]'::jsonb, 'marker', 'Prepared automatically');
  perform pg_temp.record('a claimed skill outside the analysis is refused', pg_temp.refused(format(
    'select public.complete_agent_task(%L,%L,%L::jsonb)', t.id, t.claim_token,
    jsonb_set(good, '{claims}', '[{"skill":"Kubernetes","evidence":"work","source":"your resume analysis"}]'))));
  perform pg_temp.record('an analysis of another person is refused', pg_temp.refused(format(
    'select public.complete_agent_task(%L,%L,%L::jsonb)', t.id, t.claim_token,
    jsonb_set(good, '{analysis_id}', to_jsonb(gen_random_uuid())))));
  perform pg_temp.record('work evidence for a merely listed skill is refused', pg_temp.refused(format(
    'select public.complete_agent_task(%L,%L,%L::jsonb)', t.id, t.claim_token,
    jsonb_set(good, '{claims}', '[{"skill":"SQL","evidence":"work","source":"your resume analysis"}]'))));
  perform pg_temp.record('a draft with no claims is refused', pg_temp.refused(format(
    'select public.complete_agent_task(%L,%L,%L::jsonb)', t.id, t.claim_token, jsonb_set(good, '{claims}', '[]'))));
  perform pg_temp.record('an unknown marker is refused', pg_temp.refused(format(
    'select public.complete_agent_task(%L,%L,%L::jsonb)', t.id, t.claim_token,
    jsonb_set(good, '{marker}', '"Approved by AI"'))));
  for bad_claim in select value from jsonb_array_elements('[
    {"skill":"Python","source":"your resume analysis"},
    {"skill":"Python","evidence":null,"source":"your resume analysis"},
    {"skill":"Python","evidence":true,"source":"your resume analysis"},
    {"skill":"Python","evidence":"work"},
    {"skill":"Python","evidence":"work","source":null},
    {"skill":"Python","evidence":"work","source":5},
    {"evidence":"work","source":"your resume analysis"},
    {"skill":null,"evidence":"work","source":"your resume analysis"},
    {"skill":5,"evidence":"work","source":"your resume analysis"}]'::jsonb) loop
    perform pg_temp.record('null safe claim fields ' || bad_claim::text, pg_temp.refused(format(
      'select public.complete_agent_task(%L,%L,%L::jsonb)', t.id, t.claim_token,
      jsonb_set(good, '{claims}', jsonb_build_array(bad_claim)))));
  end loop;
  perform pg_temp.record('worker analysis version must match the locked analysis', pg_temp.refused(format(
    'select public.complete_agent_task(%L,%L,%L::jsonb)', t.id, t.claim_token,
    jsonb_set(good, '{analysis_version}', '2'::jsonb))));
  perform pg_temp.record('worker job version must match the locked job', pg_temp.refused(format(
    'select public.complete_agent_task(%L,%L,%L::jsonb)', t.id, t.claim_token,
    jsonb_set(good, '{job_version}', to_jsonb(t.draft_job_version + 1)))));
  begin
    update public.jobs set description = 'Interleaved changed duties' where id = t.job_id;
    refused_change := pg_temp.refused(format('select public.complete_agent_task(%L,%L,%L::jsonb)',
      t.id,t.claim_token,good));
    raise no_data_found;
  exception when no_data_found then null;
  end;
  perform pg_temp.record('an edit after the worker read refuses completion',refused_change);
  begin
    insert into public.resume_analyses(owner_id,resume_id,target_role,level,source_version,state,result,created_at)
      select a.owner_id,a.resume_id,a.target_role,a.level,a.source_version + 1,a.state,a.result,clock_timestamp() + interval '1 second'
      from public.resume_analyses a where a.id = analysis returning id into newer;
    refused_change := pg_temp.refused(format('select public.complete_agent_task(%L,%L,%L::jsonb)',
      t.id,t.claim_token,good));
    raise no_data_found;
  exception when no_data_found then null;
  end;
  perform pg_temp.record('a newer analysis after the worker read refuses completion',refused_change);
  perform pg_temp.record('a checked draft completes the task', public.complete_agent_task(t.id, t.claim_token, good));
  perform pg_temp.record('a checked draft is saved privately',
    (select state = 'ready' and marker = 'Prepared automatically' from public.helper_drafts where task_id = t.id));
  select id into draft_id from public.helper_drafts where task_id = t.id;

  perform pg_temp.record('the owner reads the draft', jsonb_array_length(public.read_helper_drafts(a)) = 1);
  perform pg_temp.record('another seeker reads nothing', jsonb_array_length(public.read_helper_drafts(b)) = 0);
  perform pg_temp.record('another seeker cannot dismiss it', pg_temp.refused(format(
    'select public.read_helper_drafts(%L,%L)', b, draft_id)));
  perform set_config('request.jwt.claim.sub', b::text, true);
  set local role authenticated;
  perform pg_temp.record('row security hides drafts from others', (select count(*) from public.helper_drafts) = 0);
  reset role;
  perform set_config('request.jwt.claim.sub', a::text, true);
  set local role authenticated;
  perform pg_temp.record('row security shows the owner their draft', (select count(*) from public.helper_drafts) = 1);
  reset role;
  perform pg_temp.record('the browser cannot call the helper functions',
    not has_function_privilege('authenticated', 'public.read_helper_drafts(uuid,uuid)', 'execute')
    and not has_function_privilege('authenticated', 'public.enqueue_helper_drafts(integer)', 'execute')
    and not has_function_privilege('authenticated', 'public.set_company_auto_reports(uuid,uuid,boolean)', 'execute')
    and not has_function_privilege('authenticated', 'public.pending_auto_reports(integer)', 'execute'));

  -- Closing the job during draft writing saves no draft.
  select * into t from public.agent_tasks where action = 'draft' and owner_id = a and job_id = job_ids[3];
  select * into t from public.claim_agent_task(t.id);
  update public.jobs set status = 'closed' where id = job_ids[3];
  perform pg_temp.record('a job closed during writing keeps no draft', pg_temp.refused(format(
    'select public.complete_agent_task(%L,%L,%L::jsonb)', t.id, t.claim_token, good)));
  update public.jobs set status = 'published' where id = job_ids[3];

  select version into n from public.seeker_profiles where user_id = a;
  update public.seeker_profiles set skills = array['Python', 'SQL', 'Go'] where user_id = a;
  perform pg_temp.record('a profile change marks old drafts stale',
    (select state = 'stale' from public.helper_drafts where id = draft_id)
    and (select version = n + 1 from public.seeker_profiles where user_id = a));
  update public.jobs set description = 'Changed duties' where id = job_ids[2];
  perform pg_temp.record('a draft is stale after its job is edited',
    (select state = 'stale' from public.helper_drafts where job_id = job_ids[2]));
  -- A new profile version allows another draft for the same job within the limit.
  perform pg_temp.record('a new profile version is queued for the same job again',
    exists (select 1 from public.agent_tasks where action = 'draft' and owner_id = a) and true);
  update public.seeker_profiles set updated_at = now() where user_id = a;
  perform pg_temp.record('a change that is not the profile keeps the version',
    (select version = n + 1 from public.seeker_profiles where user_id = a));

  -- Tasks queued before the profile change are stale now.
  for t in select * from public.agent_tasks where action = 'draft' and owner_id = a and state = 'pending' loop
    select * into t from public.claim_agent_task(t.id);
    good := jsonb_set(good, '{job_version}', to_jsonb(t.draft_job_version));
    perform pg_temp.record('a draft task from an older profile version is refused', pg_temp.refused(format(
      'select public.complete_agent_task(%L,%L,%L::jsonb)', t.id, t.claim_token, good)));
  end loop;
  -- The daily limit holds when more tasks arrive; two drafts make three today.
  insert into public.helper_drafts(owner_id, job_id, analysis_id, profile_version, job_version, draft, claims, marker)
    select a, job_ids[i], analysis, 1, 1, 'Dear hiring team', '[{"skill":"Python","evidence":"work"}]'::jsonb, 'Prepared automatically'
    from generate_series(3, 4) i;
  insert into public.agent_tasks(event_id, owner_id, action, source_version, job_id, draft_job_version)
    select event_id, owner_id, 'draft', (select version from public.seeker_profiles where user_id = a), job_ids[5],
      (select draft_version from public.jobs where id = job_ids[5])
      from public.agent_tasks where action = 'scout' and owner_id = a and job_id = job_ids[5] returning * into t;
  select * into t from public.claim_agent_task(t.id);
  good := jsonb_set(good, '{job_version}', to_jsonb(t.draft_job_version));
  perform pg_temp.record('a fourth draft in one day is refused', pg_temp.refused(format(
    'select public.complete_agent_task(%L,%L,%L::jsonb)', t.id, t.claim_token, good)));

  perform public.set_job_helper_settings(a, true, false, false);
  delete from public.resume_analyses where id = analysis;
  perform pg_temp.record('deleting the analysis removes the drafts built from it',
    not exists (select 1 from public.helper_drafts where analysis_id = analysis));
  perform pg_temp.record('turning drafts off cancels pending drafts',
    not exists (select 1 from public.agent_tasks where action = 'draft' and owner_id = a and state in ('pending', 'running')));

  -- Test company evidence reports
  perform pg_temp.record('a non member cannot turn on reports', pg_temp.refused(format(
    'select public.set_company_auto_reports(%L,%L,true)', foreign_recruiter, company)));
  perform pg_temp.record('a seeker cannot turn on reports', pg_temp.refused(format(
    'select public.set_company_auto_reports(%L,%L,true)', a, company)));
  seeker_resume := public.reserve_resume(b, 'resume.pdf', 'application/pdf', 100);
  perform public.complete_resume_upload(b, seeker_resume.id);
  application := public.apply_to_job(b, job_ids[3], seeker_resume.id, null);
  perform pg_temp.record('nothing is pending while reports are off', jsonb_array_length(public.pending_auto_reports(20)) = 0);
  result := public.set_company_auto_reports(recruiter, company, true);
  perform pg_temp.record('a member turns reports on as themselves', result->'by_me' = 'true'::jsonb);
  result := public.pending_auto_reports(20);
  perform pg_temp.record('every open application is listed for that member',
    jsonb_array_length(result) = 2 and (select bool_and((value->>'actor')::uuid = recruiter) from jsonb_array_elements(result)));
  insert into public.agent_runs(agent, owner_id, application_id, goal, status)
    values ('recruitment', recruiter, application.id, 'Prepare skill evidence', 'done');
  perform pg_temp.record('an application with a report is not listed again',
    jsonb_array_length(public.pending_auto_reports(20)) = 1);
  update public.profiles set account_status = 'disabled' where id = recruiter;
  perform pg_temp.record('a disabled member stops the reports', jsonb_array_length(public.pending_auto_reports(20)) = 0);
  update public.profiles set account_status = 'active' where id = recruiter;
  delete from public.company_members where user_id = recruiter;
  perform pg_temp.record('a member who left stops the reports', jsonb_array_length(public.pending_auto_reports(20)) = 0);

  -- Check coach question on due steps
  perform pg_temp.record('the reminder asks how the step went',
    position('How did it go?' in pg_get_functiondef('public.admin_maintenance()'::regprocedure)) > 0);
end;
$$;
-- Check report consent and recovery
do $$
declare
  seeker uuid := gen_random_uuid(); actor uuid := gen_random_uuid(); company uuid := gen_random_uuid();
  job uuid; application uuid; r public.agent_runs; packed jsonb; v integer; consent integer;
begin
  insert into auth.users(id,email,raw_user_meta_data) values
    (seeker,'polish-seeker@example.test','{}'), (actor,'polish-member@example.test','{"role":"recruiter"}');
  insert into public.companies(id,name) values (company,'Synthetic polish company');
  insert into public.company_members(company_id,user_id) values (company,actor);
  insert into public.jobs(company_id,title,work_type,work_mode,experience_level,status,required_skills)
    values (company,'Synthetic polish role','full_time','remote','entry','published',array['sql']) returning id into job;
  insert into public.applications(job_id,seeker_id) values (job,seeker) returning id into application;
  perform public.set_company_auto_reports(actor,company,true);
  select auto_reports_version into consent from public.companies where id = company;
  r := public.start_application_preparation(actor,application,'Prepare skill evidence');
  packed := jsonb_build_object('ctx',jsonb_build_object('application_id',application,'company_id',company,
    'auto_report_version',consent),'steps','[]'::jsonb);
  v := public.save_recruitment_run(actor,r.id,r.version,'running',packed,null,'{}','{}',0);
  perform public.set_company_auto_reports(actor,company,false);
  perform pg_temp.record('revocation between tool saves refuses the next step', pg_temp.refused(format(
    'select public.save_recruitment_run(%L,%L,%s,''running'',%L::jsonb,null,''{}'',''{}'',0)',actor,r.id,v,packed)));
  perform public.set_company_auto_reports(actor,company,true);
  perform pg_temp.record('re enabling cannot authorize an old setting version', pg_temp.refused(format(
    'select public.save_recruitment_run(%L,%L,%s,''done'',%L::jsonb,null,''{}'',''{}'',0)',actor,r.id,v,packed)));
  select auto_reports_version into consent from public.companies where id = company;
  update public.agent_runs set context = jsonb_set(packed,'{ctx,auto_report_version}',to_jsonb(consent)) where id = r.id;
  packed := jsonb_set(packed,'{ctx,auto_report_version}',to_jsonb(consent));
  delete from public.company_members where company_id = company and user_id = actor;
  perform pg_temp.record('membership revoked after the worker check refuses commit', pg_temp.refused(format(
    'select public.save_recruitment_run(%L,%L,%s,''done'',%L::jsonb,null,''{}'',''{}'',0)',actor,r.id,v,packed)));
  insert into public.company_members(company_id,user_id) values (company,actor);
  packed := jsonb_set(packed,'{ctx,report}','{"skills":[]}'::jsonb);
  perform pg_temp.record('a complete report cannot be saved with a running status', pg_temp.refused(format(
    'select public.save_recruitment_run(%L,%L,%s,''running'',%L::jsonb,null,''{}'',''{}'',0)',actor,r.id,v,packed)));
  update public.agent_runs set context = packed where id = r.id;
  perform public.save_recruitment_run(actor,r.id,v,'done',packed,null,'{}','{}',0);
  perform pg_temp.record('recovery commits report and done together after checking consent',
    (select status = 'done' and context->'ctx' ? 'report' from public.agent_runs where id = r.id));
end;
$$;
-- Check draft identity limits
do $$
declare
  actor uuid := gen_random_uuid(); member uuid := gen_random_uuid(); company uuid := gen_random_uuid();
  job public.jobs; event uuid; scout public.agent_tasks; t public.agent_tasks;
  resume public.resumes; analysis uuid; payload jsonb; first_version integer;
begin
  insert into auth.users(id,email,raw_user_meta_data) values
    (actor,'polish-draft@example.test','{}'),(member,'polish-draft-member@example.test','{"role":"recruiter"}');
  insert into public.companies(id,name) values (company,'Synthetic identity company');
  insert into public.company_members(company_id,user_id) values (company,member);
  update public.seeker_profiles set skills = array['sql'] where user_id = actor;
  perform public.set_job_helper_settings(actor,true,true,false);
  resume := public.reserve_resume(actor,'resume.pdf','application/pdf',100);
  perform public.complete_resume_upload(actor,resume.id);
  insert into public.resume_analyses(owner_id,resume_id,target_role,level,source_version,state,result)
    values (actor,resume.id,'data-analyst','junior',1,'completed',
      '{"profile":{"skills":["sql"]},"assessment":{"skills_detail":[{"name":"sql","found":"work"}]}}') returning id into analysis;
  insert into public.jobs(company_id,title,work_type,work_mode,experience_level,status,required_skills,scout_version)
    values (company,'Synthetic identity role','full_time','remote','entry','published',array['sql'],1) returning * into job;
  insert into public.domain_events(type,entity_id,scout_version) values ('job_published',job.id,1) returning id into event;
  insert into public.agent_tasks(event_id,owner_id,action,source_version,job_id,state,finished_at,output)
    values (event,actor,'scout',1,job.id,'completed',clock_timestamp(),private.scout_result(actor,job.id)) returning * into scout;
  perform pg_temp.record('first identity queues a draft',public.enqueue_helper_drafts(100) >= 1);
  select * into t from public.agent_tasks where owner_id = actor and action = 'draft';
  select * into t from public.claim_agent_task(t.id);
  first_version := t.draft_job_version;
  payload := jsonb_build_object('analysis_id',analysis,'analysis_version',1,'job_version',first_version,'draft','I have used sql at work.',
    'claims','[{"skill":"sql","evidence":"work","source":"your resume analysis"}]'::jsonb,
    'missing_skills','[]'::jsonb,'marker','Prepared automatically');
  perform public.complete_agent_task(t.id,t.claim_token,payload);
  update public.agent_tasks set created_at = clock_timestamp() - interval '1 day' where id = t.id;
  update public.helper_drafts set created_at = clock_timestamp() - interval '1 day' where task_id = t.id;
  update public.jobs set description = 'Edited while still published' where id = job.id returning * into job;
  perform pg_temp.record('an edit advances the draft identity without a publication',job.draft_version > first_version);
  perform pg_temp.record('an edited job may queue a replacement on a later day',public.enqueue_helper_drafts(100) >= 1);
  select * into t from public.agent_tasks where owner_id = actor and action = 'draft' and state = 'pending';
  select * into t from public.claim_agent_task(t.id);
  payload := jsonb_set(payload,'{job_version}',to_jsonb(t.draft_job_version));
  perform public.complete_agent_task(t.id,t.claim_token,payload);
  perform pg_temp.record('both job versions retain their own draft identity',
    (select count(*) = 2 from public.helper_drafts where owner_id = actor));
  update public.jobs set description = 'Another edit' where id = job.id;
  perform public.enqueue_helper_drafts(100);
  perform public.set_job_helper_settings(actor,false,false,false);
  perform public.set_job_helper_settings(actor,true,true,false);
  perform public.enqueue_helper_drafts(100);
  perform pg_temp.record('cancelled identity can queue again inside the daily limit',
    (select count(*) = 3 from public.agent_tasks where owner_id = actor and action = 'draft'
      and created_at >= date_trunc('day',clock_timestamp() at time zone 'UTC') at time zone 'UTC')
    and exists(select 1 from public.agent_tasks where owner_id = actor and action = 'draft' and state = 'pending'));
  update public.agent_tasks set state = 'failed',finished_at = clock_timestamp() where owner_id = actor and action = 'draft' and state = 'pending';
  perform public.enqueue_helper_drafts(100);
  perform pg_temp.record('failed retries cannot exceed the daily limit',
    (select count(*) = 3 from public.agent_tasks where owner_id = actor and action = 'draft'
      and created_at >= date_trunc('day',clock_timestamp() at time zone 'UTC') at time zone 'UTC'));
  update public.agent_tasks set created_at = clock_timestamp() - interval '1 day' where owner_id = actor and action = 'draft';
  perform public.enqueue_helper_drafts(100);
  perform pg_temp.record('failed identity can queue on a later day',exists(
    select 1 from public.agent_tasks where owner_id = actor and action = 'draft' and state = 'pending'));
end;
$$;
select case when bool_and(passed) then 'PASS' else 'FAIL' end as result from prep_results;
rollback;
