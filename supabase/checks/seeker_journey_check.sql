-- Proves the seeker journey guards uploads, plans, isolation, retries and slots correctly.
-- Run as the database owner on a disposable migration replay only.
begin;
create temporary table journey_results(test text, passed boolean) on commit drop;
create function pg_temp.record(test text, passed boolean) returns void language plpgsql as $$
begin
  insert into journey_results values (test, coalesce(passed, false));
  raise notice '%: %', case when coalesce(passed, false) then 'ok' else 'WRONG' end, test;
end;
$$;
create function pg_temp.act(uid uuid) returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claims', json_build_object('sub', uid, 'role', 'authenticated')::text, true);
  perform set_config('request.jwt.claim.sub', uid::text, true);
  perform set_config('role', 'authenticated', true);
end;
$$;
create function pg_temp.denied_write(statement text) returns boolean language plpgsql as $$
declare n integer;
begin
  execute statement;
  get diagnostics n = row_count;
  return n = 0;
exception when insufficient_privilege then return true;
end;
$$;

do $$
declare
  a uuid := gen_random_uuid(); b uuid := gen_random_uuid(); c uuid := gen_random_uuid();
  company uuid := gen_random_uuid(); job uuid := gen_random_uuid(); application uuid := gen_random_uuid();
  coach uuid := gen_random_uuid(); recruitment uuid := gen_random_uuid(); analysis uuid := gen_random_uuid();
  event uuid := gen_random_uuid();
  resume public.resumes; pending public.resumes; mission public.missions; repeated public.missions;
  claimed_task public.agent_tasks; reclaimed public.agent_tasks;
  t text; col text; f record; n bigint; good boolean; blocked boolean; denied boolean;
  original_helper text; result jsonb;
begin
  insert into auth.users(id, email, raw_user_meta_data) values
    (a, 'journey-a@example.test', '{}'), (b, 'journey-b@example.test', '{}'),
    (c, 'journey-c@example.test', '{"role":"recruiter"}');
  insert into public.companies(id, name) values (company, 'Synthetic company');
  insert into public.company_members(company_id, user_id) values (company, c);
  insert into public.jobs(id, company_id, title, work_type, work_mode, experience_level, status)
    values (job, company, 'Synthetic role', 'full_time', 'remote', 'entry', 'published');

  set local role service_role;
  select * into resume from public.reserve_resume(a, 'synthetic.pdf', 'application/pdf', 1000);
  select * into pending from public.reserve_resume(a, 'pending.pdf', 'application/pdf', 1000);
  reset role;
  perform pg_temp.record('server makes the object path and pending state',
    resume.storage_path = a::text || '/' || resume.id::text and resume.upload_state = 'pending');
  begin
    insert into public.resume_analyses(owner_id, resume_id, target_role, level)
      values (a, resume.id, 'synthetic', 'entry');
    blocked := false;
  exception when check_violation then blocked := true; end;
  perform pg_temp.record('pending resume cannot be analysed', blocked);
  begin
    insert into public.applications(job_id, seeker_id, resume_id) values (job, a, resume.id);
    blocked := false;
  exception when check_violation then blocked := true; end;
  perform pg_temp.record('pending resume cannot be submitted', blocked);
  set local role service_role;
  select * into resume from public.complete_resume_upload(a, resume.id);
  reset role;
  insert into storage.objects(bucket_id, name) values ('resumes', resume.storage_path), ('resumes', pending.storage_path);
  perform pg_temp.act(a);
  select count(*) into n from storage.objects where bucket_id = 'resumes';
  reset role;
  perform pg_temp.record('owner downloads completed files only', n = 1);
  perform pg_temp.act(b);
  select count(*) into n from storage.objects where bucket_id = 'resumes';
  reset role;
  perform pg_temp.record('seeker B cannot download A files', n = 0);
  begin
    set local role service_role;
    perform public.complete_resume_upload(b, resume.id);
    blocked := false;
  exception when insufficient_privilege then blocked := true; end;
  reset role;
  perform pg_temp.record('service mutation rejects a foreign actor', blocked);
  begin
    insert into public.resume_analyses(owner_id, resume_id, target_role, level)
      values (b, resume.id, 'synthetic', 'entry');
    blocked := false;
  exception when foreign_key_violation or check_violation then blocked := true; end;
  perform pg_temp.record('foreign resume cannot be attached to an analysis', blocked);
  insert into public.resume_analyses(id, owner_id, resume_id, target_role, level, state)
    values (analysis, a, resume.id, 'synthetic', 'entry', 'completed');
  insert into public.applications(id, job_id, seeker_id, resume_id)
    values (application, job, a, resume.id);
  insert into public.agent_runs(id, agent, owner_id, application_id, status, source_analysis_id, source_version)
    values (coach, 'career_coach', a, null, 'paused_for_user', analysis, 1),
      (recruitment, 'recruitment', a, application, 'paused_for_approval', null, null);
  insert into public.agent_steps(run_id, n, tool, status)
    values (coach, 1, 'read_resume', 'ok'), (recruitment, 1, 'prepare', 'ok');
  insert into public.agent_approvals(run_id, action, affects, reason)
    values (recruitment, 'prepare', 'synthetic', 'synthetic');
  insert into public.candidate_evidence(application_id, run_id, skill, question)
    values (application, recruitment, 'SQL', 'Synthetic question');
  insert into public.agent_checkpoints(run_id, state, waiting_for)
    values (coach, '{"waiting_for":"plan","draft":{"role_id":"synthetic","level":"entry","steps":[{"task":"Practise SQL","weeks":1}]}}', 'plan');
  perform pg_temp.record('no mission exists before confirmation', not exists (select 1 from public.missions where run_id = coach));
  begin
    set local role service_role;
    perform public.confirm_coach_plan(b, coach, 1);
    blocked := false;
  exception when insufficient_privilege then blocked := true; end;
  reset role;
  perform pg_temp.record('foreign actor cannot confirm a plan', blocked);
  set local role service_role;
  select * into mission from public.confirm_coach_plan(a, coach, 1);
  select * into repeated from public.confirm_coach_plan(a, coach, 1);
  reset role;
  perform pg_temp.record('confirmation replay returns one mission and task', mission.id = repeated.id
    and (select count(*) = 1 from public.missions where run_id = coach)
    and (select count(*) = 1 from public.agent_tasks where mission_id = mission.id));
  begin
    set local role service_role;
    perform public.confirm_coach_plan(a, coach, 2);
    blocked := false;
  exception when serialization_failure then blocked := true; end;
  reset role;
  perform pg_temp.record('changed confirmation version fails', blocked);

  foreach t in array array['resumes', 'resume_analyses', 'agent_runs', 'missions', 'mission_steps'] loop
    perform pg_temp.act(a);
    execute format('select count(*) from public.%I', t) into n;
    reset role;
    perform pg_temp.record('owner reads ' || t, n > 0);
    perform pg_temp.act(b);
    execute format('select count(*) from public.%I', t) into n;
    reset role;
    perform pg_temp.record('seeker B cannot select A ' || t, n = 0);
    col := case t when 'resumes' then 'file_name' when 'resume_analyses' then 'target_role'
      when 'agent_runs' then 'goal' when 'missions' then 'goal' else 'task' end;
    perform pg_temp.act(b);
    denied := pg_temp.denied_write(format('update public.%I set %I = ''changed''', t, col));
    reset role;
    perform pg_temp.record('seeker B cannot update A ' || t, denied);
    perform pg_temp.act(b);
    denied := pg_temp.denied_write(format('delete from public.%I', t));
    reset role;
    perform pg_temp.record('seeker B cannot delete A ' || t, denied);
  end loop;
  perform pg_temp.record('denied writes preserve owner data',
    exists (select 1 from public.resumes where id = resume.id and file_name = 'synthetic.pdf')
    and exists (select 1 from public.resume_analyses where id = analysis and target_role = 'synthetic')
    and exists (select 1 from public.agent_runs where id = coach and goal = '')
    and exists (select 1 from public.missions where id = mission.id and target_role = 'synthetic')
    and exists (select 1 from public.mission_steps where mission_id = mission.id and task = 'Practise SQL'));

  foreach t in array array['agent_runs', 'agent_steps', 'agent_approvals', 'candidate_evidence'] loop
    perform pg_temp.act(a);
    execute case t when 'agent_runs' then 'select count(*) from public.agent_runs where agent <> ''career_coach'''
      when 'agent_steps' then format('select count(*) from public.agent_steps where run_id = %L', recruitment)
      else format('select count(*) from public.%I', t) end into n;
    reset role;
    perform pg_temp.record('applicant cannot read preparation ' || t, n = 0);
    perform pg_temp.act(c);
    execute format('select count(*) from public.%I', t) into n;
    reset role;
    perform pg_temp.record('assigned recruiter reads preparation ' || t, n > 0);
  end loop;
  perform pg_temp.act(c);
  select count(*) into n from public.resumes;
  reset role;
  perform pg_temp.record('recruiter reads submitted resume metadata', n = 1);

  -- Weaken the audience rule locally to prove the isolation assertion catches it.
  select pg_get_functiondef('private.can_read_run(uuid)'::regprocedure) into original_helper;
  execute 'create or replace function private.can_read_run(run uuid) returns boolean language sql stable security definer set search_path = '''' as ''select true''';
  perform pg_temp.act(b);
  select count(*) into n from public.agent_runs;
  reset role;
  perform pg_temp.record('counterexample detects a broadened run helper', n > 0);
  execute original_helper;
  create policy journey_bad_evidence on public.candidate_evidence for select to authenticated using (true);
  perform pg_temp.act(a);
  select count(*) into n from public.candidate_evidence;
  reset role;
  perform pg_temp.record('counterexample detects applicant evidence exposure', n > 0);
  drop policy journey_bad_evidence on public.candidate_evidence;

  update public.profiles set account_status = 'disabled' where id = a;
  foreach t in array array['resumes', 'resume_analyses', 'agent_runs', 'agent_steps', 'missions', 'mission_steps', 'candidate_evidence', 'agent_approvals'] loop
    perform pg_temp.act(a);
    execute format('select count(*) from public.%I', t) into n;
    reset role;
    perform pg_temp.record('disabled owner reads no ' || t, n = 0);
  end loop;
  begin
    set local role service_role;
    perform public.complete_resume_upload(a, resume.id);
    blocked := false;
  exception when insufficient_privilege then blocked := true; end;
  reset role;
  perform pg_temp.record('disabled actor fails service mutation', blocked);
  perform pg_temp.act(a);
  select count(*) into n from storage.objects where bucket_id = 'resumes';
  reset role;
  perform pg_temp.record('disabled owner cannot download files', n = 0);
  update public.profiles set account_status = 'active' where id = a;

  for f in select p.oid, p.proname from pg_proc p join pg_namespace ns on ns.oid = p.pronamespace
    where ns.nspname = 'public' and p.proname in ('reserve_resume', 'complete_resume_upload',
      'save_coach_run', 'confirm_coach_plan', 'claim_agent_task', 'complete_agent_task',
      'retry_agent_task', 'complete_practice_skill', 'create_resume_analysis',
      'complete_resume_analysis', 'start_coach_run') loop
    perform pg_temp.record(f.proname || ' backend-only grant',
      not has_function_privilege('anon', f.oid, 'EXECUTE')
      and not has_function_privilege('authenticated', f.oid, 'EXECUTE')
      and has_function_privilege('service_role', f.oid, 'EXECUTE'));
  end loop;

  select id into event from public.agent_tasks where mission_id = mission.id;
  set local role service_role;
  select * into claimed_task from public.claim_agent_task(event);
  select count(*) into n from public.claim_agent_task(event);
  reset role;
  perform pg_temp.record('task claimed exactly once before expiry', claimed_task.claim_token is not null and n = 0);
  update public.agent_tasks set claim_expiry = clock_timestamp() - interval '1 second' where id = event;
  set local role service_role;
  good := public.complete_agent_task(event, claimed_task.claim_token, '{}');
  select * into reclaimed from public.claim_agent_task(event);
  blocked := not public.complete_agent_task(event, claimed_task.claim_token, '{}');
  reset role;
  perform pg_temp.record('expired and replaced tokens cannot complete', not good and blocked
    and reclaimed.claim_token <> claimed_task.claim_token and reclaimed.attempts = 2);
  result := '{"state":"ready","skills":[{"skill":"SQL","questions":["a","b","c"],"practised_at":null}],"receipt":{"model_used":false}}';
  set local role service_role;
  good := public.complete_agent_task(event, reclaimed.claim_token, result);
  blocked := not public.complete_agent_task(event, reclaimed.claim_token, result);
  reset role;
  perform pg_temp.act(b);
  select count(*) into n from public.missions where practice->>'state' = 'ready';
  reset role;
  perform pg_temp.record('seeker B cannot read prepared practice', n = 0);
  perform pg_temp.record('output and completion persist once together', good and blocked
    and exists (select 1 from public.agent_tasks where id = event and output = result and state = 'completed')
    and exists (select 1 from public.missions where id = mission.id and practice = result and version = 2));
  begin
    set local role service_role;
    perform public.complete_practice_skill(b, mission.id, 2, 'SQL');
    blocked := false;
  exception when insufficient_privilege then blocked := true; end;
  reset role;
  perform pg_temp.record('foreign actor cannot complete practice', blocked);
  set local role service_role;
  select * into repeated from public.complete_practice_skill(a, mission.id, 2, 'SQL');
  reset role;
  perform pg_temp.record('owner completes an existing practice skill',
    repeated.practice #>> '{skills,0,practised_at}' is not null);

  insert into public.domain_events(type, user_id) values ('synthetic_retry', a) returning id into event;
  insert into public.agent_tasks(event_id, owner_id, action, source_version)
    values (event, a, 'coach', 1) returning id into event;
  set local role service_role;
  select * into claimed_task from public.claim_agent_task(event);
  good := public.retry_agent_task(event, claimed_task.claim_token, 'unavailable');
  reset role;
  perform pg_temp.record('retry preserves work without an output', good and exists (
    select 1 from public.agent_tasks where id = event and state = 'pending'
      and next_at > clock_timestamp() and output is null));
  update public.agent_tasks set next_at = clock_timestamp() - interval '1 second', attempts = 2 where id = event;
  set local role service_role;
  select * into claimed_task from public.claim_agent_task(event);
  good := public.retry_agent_task(event, claimed_task.claim_token, 'invalid_output');
  select count(*) into n from public.claim_agent_task(event);
  reset role;
  perform pg_temp.record('third failed attempt is terminal', good and n = 0 and exists (
    select 1 from public.agent_tasks where id = event and state = 'failed'
      and attempts = 3 and finished_at is not null and output is null));

  -- Two inserts compete for the last slot in one statement.
  set local role service_role;
  perform public.reserve_resume(a, 'third.pdf', 'application/pdf', 1000);
  perform public.reserve_resume(a, 'fourth.pdf', 'application/pdf', 1000);
  reset role;
  begin
    insert into public.resumes(owner_id, file_name, storage_path, mime_type, file_size_bytes)
      select a, 'extra.pdf', '', 'application/pdf', 1000 from generate_series(1, 2);
    blocked := false;
  exception when check_violation or unique_violation then blocked := true; end;
  perform pg_temp.record('two inserts cannot consume the last slot twice', blocked
    and (select count(*) = 4 from public.resumes where owner_id = a));
  set local role service_role;
  perform public.reserve_resume(a, 'fifth.pdf', 'application/pdf', 1000);
  reset role;
  begin
    set local role service_role;
    perform public.reserve_resume(a, 'sixth.pdf', 'application/pdf', 1000);
    blocked := false;
  exception when check_violation or unique_violation then blocked := true; end;
  reset role;
  perform pg_temp.record('sixth upload is refused including pending files', blocked);
end;
$$;

do $$
declare failed integer; total integer;
begin
  select count(*) filter (where not passed), count(*) into failed, total from journey_results;
  if failed > 0 then raise exception 'FAIL: % of % checks WRONG', failed, total; end if;
  raise notice 'PASS: % checks ok; rolling back fixtures', total;
end;
$$;
rollback;
