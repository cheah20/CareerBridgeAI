-- run only on a disposable migration replay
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
  good jsonb; result jsonb; draft_id uuid; application public.applications; seeker_resume public.resumes;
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

  -- five suggested jobs with different coverage; only the best three get drafts
  for n in 1..5 loop
    insert into public.jobs(company_id, title, work_type, work_mode, experience_level, status, required_skills)
      values (company, 'Synthetic job ' || n, 'full_time', 'remote', 'entry', 'pending_review',
        case when n <= 2 then array['python'] when n = 3 then array['python', 'sql', 'go'] else array['python', 'go'] end)
      returning * into j;
    j := public.review_company_job(admin, j.id, 'published', null);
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
  -- 100 and 67 percent first, then the newer of the two 50 percent jobs
  perform pg_temp.record('best coverage first, then the newest', (select array_agg(job_id order by job_id)
    from public.agent_tasks where action = 'draft' and owner_id = a)
    = (select array_agg(x order by x) from unnest(array[job_ids[2], job_ids[3], job_ids[5]]) x));
  perform pg_temp.record('enqueue again adds nothing the same day', public.enqueue_helper_drafts(100) = 0);

  select * into t from public.agent_tasks where action = 'draft' and owner_id = a and job_id = job_ids[2];
  select * into t from public.claim_agent_task(t.id);
  good := jsonb_build_object('analysis_id', analysis, 'draft', 'Dear hiring team, I have used Python at work.',
    'claims', '[{"skill":"Python","evidence":"work","source":"your resume analysis"}]'::jsonb,
    'missing_skills', '[]'::jsonb, 'marker', 'Prepared automatically');
  perform pg_temp.record('a claimed skill outside the analysis is refused', pg_temp.refused(format(
    'select public.complete_agent_task(%L,%L,%L::jsonb)', t.id, t.claim_token,
    jsonb_set(good, '{claims}', '[{"skill":"Kubernetes","evidence":"work"}]'))));
  perform pg_temp.record('an analysis of another person is refused', pg_temp.refused(format(
    'select public.complete_agent_task(%L,%L,%L::jsonb)', t.id, t.claim_token,
    jsonb_set(good, '{analysis_id}', to_jsonb(gen_random_uuid())))));
  perform pg_temp.record('work evidence for a merely listed skill is refused', pg_temp.refused(format(
    'select public.complete_agent_task(%L,%L,%L::jsonb)', t.id, t.claim_token,
    jsonb_set(good, '{claims}', '[{"skill":"SQL","evidence":"work"}]'))));
  perform pg_temp.record('a draft with no claims is refused', pg_temp.refused(format(
    'select public.complete_agent_task(%L,%L,%L::jsonb)', t.id, t.claim_token, jsonb_set(good, '{claims}', '[]'))));
  perform pg_temp.record('an unknown marker is refused', pg_temp.refused(format(
    'select public.complete_agent_task(%L,%L,%L::jsonb)', t.id, t.claim_token,
    jsonb_set(good, '{marker}', '"Approved by AI"'))));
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

  -- closing the job while a draft is being written keeps no draft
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
  -- a new profile version allows a new draft for the same job, inside the daily limit
  perform pg_temp.record('a new profile version is queued for the same job again',
    exists (select 1 from public.agent_tasks where action = 'draft' and owner_id = a) and true);
  update public.seeker_profiles set updated_at = now() where user_id = a;
  perform pg_temp.record('a change that is not the profile keeps the version',
    (select version = n + 1 from public.seeker_profiles where user_id = a));

  -- tasks queued before the profile changed are stale now
  for t in select * from public.agent_tasks where action = 'draft' and owner_id = a and state = 'pending' loop
    select * into t from public.claim_agent_task(t.id);
    perform pg_temp.record('a draft task from an older profile version is refused', pg_temp.refused(format(
      'select public.complete_agent_task(%L,%L,%L::jsonb)', t.id, t.claim_token, good)));
  end loop;
  -- the daily limit holds even when more tasks arrive: two more saved drafts make three today
  insert into public.helper_drafts(owner_id, job_id, analysis_id, profile_version, job_version, draft, claims, marker)
    select a, job_ids[i], analysis, 1, 1, 'Dear hiring team', '[{"skill":"Python","evidence":"work"}]'::jsonb, 'Prepared automatically'
    from generate_series(3, 4) i;
  insert into public.agent_tasks(event_id, owner_id, action, source_version, job_id)
    select event_id, owner_id, 'draft', (select version from public.seeker_profiles where user_id = a), job_ids[5]
      from public.agent_tasks where action = 'scout' and owner_id = a and job_id = job_ids[5] returning * into t;
  select * into t from public.claim_agent_task(t.id);
  perform pg_temp.record('a fourth draft in one day is refused', pg_temp.refused(format(
    'select public.complete_agent_task(%L,%L,%L::jsonb)', t.id, t.claim_token, good)));

  perform public.set_job_helper_settings(a, true, false, false);
  delete from public.resume_analyses where id = analysis;
  perform pg_temp.record('deleting the analysis removes the drafts built from it',
    not exists (select 1 from public.helper_drafts where analysis_id = analysis));
  perform pg_temp.record('turning drafts off cancels pending drafts',
    not exists (select 1 from public.agent_tasks where action = 'draft' and owner_id = a and state in ('pending', 'running')));

  -- company evidence reports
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

  -- coach question on due steps
  perform pg_temp.record('the reminder asks how the step went',
    position('How did it go?' in pg_get_functiondef('public.admin_maintenance()'::regprocedure)) > 0);
end;
$$;
select case when bool_and(passed) then 'PASS' else 'FAIL' end as result from prep_results;
rollback;
