-- actors must come from the verified backend identity
create function private.require_seeker(actor uuid)
returns void language plpgsql security definer set search_path = '' as $$
begin
  perform 1 from public.profiles where id = actor and role = 'job_seeker'
    and account_status = 'active' for update;
  if not found then raise exception 'inactive_seeker' using errcode = '42501'; end if;
end;
$$;

create function public.reserve_resume(actor uuid, filename text, mime text, size_bytes bigint)
returns public.resumes language plpgsql security definer set search_path = '' as $$
declare r public.resumes;
begin
  perform private.require_seeker(actor);
  insert into public.resumes(owner_id, file_name, storage_path, mime_type, file_size_bytes)
    values (actor, filename, '', mime, size_bytes) returning * into r;
  return r;
end;
$$;

create function public.complete_resume_upload(actor uuid, resume uuid)
returns public.resumes language plpgsql security definer set search_path = '' as $$
declare r public.resumes;
begin
  perform private.require_seeker(actor);
  select * into r from public.resumes where id = resume and owner_id = actor for update;
  if not found then raise exception 'resume_not_owned' using errcode = '42501'; end if;
  update public.resumes set upload_state = 'completed' where id = resume returning * into r;
  return r;
end;
$$;

create function public.create_resume_analysis(actor uuid, resume uuid, analysis_role text,
  analysis_level text, source integer)
returns public.resume_analyses language plpgsql security definer set search_path = '' as $$
declare a public.resume_analyses;
begin
  perform private.require_seeker(actor);
  insert into public.resume_analyses(owner_id, resume_id, target_role, level, source_version)
    values (actor, resume, analysis_role, analysis_level, source)
    on conflict (resume_id, target_role, level, source_version) do nothing returning * into a;
  if not found then
    select * into a from public.resume_analyses where resume_id = resume and owner_id = actor
      and target_role = analysis_role and level = analysis_level and source_version = source;
  end if;
  return a;
end;
$$;

create function public.complete_resume_analysis(actor uuid, analysis uuid, expected_version integer,
  analysis_result jsonb, profile_corrections jsonb, analysis_advice jsonb, analysis_feedback jsonb)
returns public.resume_analyses language plpgsql security definer set search_path = '' as $$
declare a public.resume_analyses;
begin
  perform private.require_seeker(actor);
  select * into a from public.resume_analyses where id = analysis and owner_id = actor for update;
  if not found then raise exception 'analysis_not_owned' using errcode = '42501'; end if;
  if a.version <> expected_version or a.state <> 'pending' then
    raise exception 'stale_analysis' using errcode = '40001';
  end if;
  update public.resume_analyses set state = 'completed', version = version + 1,
    result = analysis_result, corrected_profile = profile_corrections,
    advice = analysis_advice, feedback = analysis_feedback, updated_at = clock_timestamp()
    where id = analysis returning * into a;
  return a;
end;
$$;

create function public.start_coach_run(actor uuid, analysis uuid, expected_version integer, run_goal text)
returns public.agent_runs language plpgsql security definer set search_path = '' as $$
declare r public.agent_runs;
begin
  perform private.require_seeker(actor);
  perform 1 from public.resume_analyses where id = analysis and owner_id = actor
    and version = expected_version and state = 'completed' for share;
  if not found then raise exception 'analysis_not_available' using errcode = '42501'; end if;
  insert into public.agent_runs(agent, owner_id, goal, status, source_analysis_id, source_version)
    values ('career_coach', actor, run_goal, 'preparing', analysis, expected_version) returning * into r;
  return r;
end;
$$;

create function public.save_coach_run(actor uuid, run uuid, expected_version integer,
  new_status public.run_status, new_context jsonb, new_reply text, new_receipt jsonb,
  checkpoint jsonb, calls integer)
returns integer language plpgsql security definer set search_path = '' as $$
declare r public.agent_runs;
begin
  perform private.require_seeker(actor);
  select * into r from public.agent_runs where id = run and owner_id = actor
    and agent = 'career_coach' and application_id is null for update;
  if not found then raise exception 'run_not_owned' using errcode = '42501'; end if;
  if r.version <> expected_version or r.status in ('done', 'failed', 'recovered') then
    raise exception 'stale_run' using errcode = '40001';
  end if;
  if new_status not in ('preparing', 'running', 'paused_for_user', 'failed')
    or calls < r.model_calls or calls is null or checkpoint is null or jsonb_typeof(checkpoint) <> 'object' then
    raise exception 'invalid_run_state' using errcode = '23514';
  end if;
  update public.agent_runs set version = version + 1, status = new_status,
    context = new_context, reply = new_reply, receipt = new_receipt, model_calls = calls,
    finished_at = case when new_status = 'failed' then clock_timestamp() end where id = run;
  insert into public.agent_checkpoints(run_id, state, waiting_for)
    values (run, checkpoint, checkpoint->>'waiting_for')
    on conflict (run_id) do update set state = excluded.state,
      waiting_for = excluded.waiting_for, saved_at = clock_timestamp();
  return r.version + 1;
end;
$$;

-- confirmation consumes the persisted draft rather than a replacement from the caller
create function public.confirm_coach_plan(actor uuid, run uuid, expected_version integer)
returns public.missions language plpgsql security definer set search_path = '' as $$
declare
  r public.agent_runs;
  m public.missions;
  a public.resume_analyses;
  draft jsonb;
  step jsonb;
  due_date date := current_date;
  step_n integer := 0;
  event uuid;
begin
  perform private.require_seeker(actor);
  select * into r from public.agent_runs where id = run and owner_id = actor
    and agent = 'career_coach' and application_id is null for update;
  if not found then raise exception 'run_not_owned' using errcode = '42501'; end if;
  select * into m from public.missions where run_id = run and confirmed_run_version is not null;
  if found then
    if m.confirmed_run_version <> expected_version then
      raise exception 'stale_confirmation' using errcode = '40001';
    end if;
    return m;
  end if;
  if r.version <> expected_version or r.status <> 'paused_for_user' then
    raise exception 'stale_run' using errcode = '40001';
  end if;
  select state->'draft' into draft from public.agent_checkpoints
    where run_id = run and waiting_for = 'plan' for update;
  if draft is null or jsonb_typeof(draft->'steps') is distinct from 'array'
    or jsonb_array_length(draft->'steps') not between 1 and 12
    or nullif(draft->>'role_id', '') is null or nullif(draft->>'level', '') is null then
    raise exception 'invalid_plan' using errcode = '23514';
  end if;
  select * into a from public.resume_analyses where id = r.source_analysis_id
    and owner_id = actor and state = 'completed' and version = r.source_version for share;
  if not found then raise exception 'stale_analysis' using errcode = '40001'; end if;
  insert into public.missions(owner_id, run_id, goal, target_role, level,
    source_analysis_id, source_version, confirmed_run_version)
    values (actor, run, r.goal, draft->>'role_id', draft->>'level', a.id, a.version, r.version)
    returning * into m;
  for step in select value from jsonb_array_elements(draft->'steps') loop
    if nullif(step->>'task', '') is null or (step->>'weeks') is null
      or (step->>'weeks')::integer not between 1 and 52 then
      raise exception 'invalid_plan_step' using errcode = '23514';
    end if;
    step_n := step_n + 1;
    due_date := due_date + 7 * (step->>'weeks')::integer;
    insert into public.mission_steps(mission_id, n, task, due)
      values (m.id, step_n, step->>'task', due_date);
  end loop;
  update public.missions set deadline = due_date where id = m.id returning * into m;
  insert into public.domain_events(type, entity_id, user_id)
    values ('mission_created', m.id, actor) returning id into event;
  insert into public.agent_tasks(event_id, owner_id, action, mission_id, source_version)
    values (event, actor, 'practice', m.id, m.version);
  update public.agent_runs set status = 'done', version = version + 1,
    finished_at = clock_timestamp(), context = context || jsonb_build_object('mission_id', m.id)
    where id = run;
  update public.agent_checkpoints set state = state - 'draft' - 'waiting_for',
    waiting_for = null, saved_at = clock_timestamp() where run_id = run;
  return m;
end;
$$;

-- a claim is committed before any external work starts
create function public.claim_agent_task(task uuid)
returns setof public.agent_tasks language plpgsql security definer set search_path = '' as $$
begin
  update public.agent_tasks set state = 'failed', finished_at = clock_timestamp(),
    claim_token = null, claim_expiry = null, safe_error_code = 'exhausted'
    where id = task and attempts >= 3
      and (state = 'pending' or (state = 'running' and claim_expiry <= clock_timestamp()));
  return query update public.agent_tasks t set state = 'running', attempts = attempts + 1,
    claim_token = gen_random_uuid(), claim_expiry = clock_timestamp() + interval '5 minutes',
    safe_error_code = null
    where t.id = task and t.attempts < 3 and t.next_at <= clock_timestamp()
      and (t.state = 'pending' or (t.state = 'running' and t.claim_expiry <= clock_timestamp()))
      and exists (select 1 from public.profiles p where p.id = t.owner_id
        and p.account_status = 'active' and p.role = 'job_seeker')
    returning t.*;
end;
$$;

-- output and completion share one transaction and one unique task identity
create function public.complete_agent_task(task uuid, token uuid, result jsonb)
returns boolean language plpgsql security definer set search_path = '' as $$
declare t public.agent_tasks; skill_row jsonb; question jsonb;
begin
  select * into t from public.agent_tasks where id = task for update;
  if not found or t.state <> 'running' or t.claim_token is distinct from token
    or t.claim_expiry <= clock_timestamp() then return false; end if;
  perform private.require_seeker(t.owner_id);
  if result is null or jsonb_typeof(result) <> 'object' then
    raise exception 'invalid_output' using errcode = '23514';
  end if;
  if t.action = 'practice' then
    if jsonb_typeof(result->'skills') is distinct from 'array'
      or jsonb_array_length(result->'skills') > 5 or result->>'state' is distinct from 'ready'
      or jsonb_typeof(result->'receipt') is distinct from 'object' then
      raise exception 'invalid_practice' using errcode = '23514';
    end if;
    if (select count(*) <> count(distinct value->>'skill') from jsonb_array_elements(result->'skills')) then
      raise exception 'invalid_practice' using errcode = '23514';
    end if;
    for skill_row in select value from jsonb_array_elements(result->'skills') loop
      if jsonb_typeof(skill_row->'skill') is distinct from 'string'
        or length(trim(skill_row->>'skill')) not between 1 and 120
        or jsonb_typeof(skill_row->'questions') is distinct from 'array'
        or jsonb_array_length(skill_row->'questions') <> 3
        or skill_row->>'practised_at' is not null then
        raise exception 'invalid_practice' using errcode = '23514';
      end if;
      for question in select value from jsonb_array_elements(skill_row->'questions') loop
        if jsonb_typeof(question) <> 'string' or length(trim(question #>> '{}')) not between 1 and 240 then
          raise exception 'invalid_practice' using errcode = '23514';
        end if;
      end loop;
    end loop;
    update public.missions set practice = result, version = version + 1
      where id = t.mission_id and owner_id = t.owner_id and status = 'active'
        and version = t.source_version;
    if not found then raise exception 'stale_mission' using errcode = '40001'; end if;
  end if;
  update public.agent_tasks set state = 'completed', output = result,
    finished_at = clock_timestamp(), claim_token = null, claim_expiry = null
    where id = task;
  return true;
end;
$$;

create function public.retry_agent_task(task uuid, token uuid, error_code text)
returns boolean language plpgsql security definer set search_path = '' as $$
begin
  if error_code is null or error_code not in ('unavailable', 'invalid_output', 'stale_source', 'inactive_owner') then
    raise exception 'invalid_error_code' using errcode = '23514';
  end if;
  update public.agent_tasks set state = case when attempts >= 3 then 'failed' else 'pending' end,
    next_at = clock_timestamp() + interval '1 minute' * attempts,
    finished_at = case when attempts >= 3 then clock_timestamp() end,
    safe_error_code = error_code, claim_token = null, claim_expiry = null
    where id = task and state = 'running' and claim_token = token and claim_expiry > clock_timestamp();
  return found;
end;
$$;

create function public.complete_practice_skill(actor uuid, mission uuid, expected_version integer, skill text)
returns public.missions language plpgsql security definer set search_path = '' as $$
declare m public.missions; skills jsonb;
begin
  perform private.require_seeker(actor);
  select * into m from public.missions where id = mission and owner_id = actor for update;
  if not found then raise exception 'mission_not_owned' using errcode = '42501'; end if;
  if m.version <> expected_version or m.status <> 'active' or m.practice->>'state' <> 'ready' then
    raise exception 'stale_mission' using errcode = '40001';
  end if;
  if not exists (select 1 from jsonb_array_elements(m.practice->'skills') s where s->>'skill' = skill) then
    raise exception 'unknown_skill' using errcode = '23514';
  end if;
  select jsonb_agg(case when s->>'skill' = skill and (s->>'practised_at') is null
    then s || jsonb_build_object('practised_at', clock_timestamp()) else s end order by n)
    into skills from jsonb_array_elements(m.practice->'skills') with ordinality as rows(s, n);
  update public.missions set practice = jsonb_set(practice, '{skills}', skills), version = version + 1
    where id = mission returning * into m;
  return m;
end;
$$;

revoke execute on function private.require_seeker(uuid) from public, anon, authenticated;
grant execute on function private.require_seeker(uuid) to service_role;
revoke execute on function public.reserve_resume(uuid, text, text, bigint),
  public.complete_resume_upload(uuid, uuid),
  public.save_coach_run(uuid, uuid, integer, public.run_status, jsonb, text, jsonb, jsonb, integer),
  public.confirm_coach_plan(uuid, uuid, integer), public.claim_agent_task(uuid),
  public.complete_agent_task(uuid, uuid, jsonb), public.retry_agent_task(uuid, uuid, text),
  public.complete_practice_skill(uuid, uuid, integer, text) from public, anon, authenticated;
grant execute on function public.reserve_resume(uuid, text, text, bigint),
  public.complete_resume_upload(uuid, uuid),
  public.save_coach_run(uuid, uuid, integer, public.run_status, jsonb, text, jsonb, jsonb, integer),
  public.confirm_coach_plan(uuid, uuid, integer), public.claim_agent_task(uuid),
  public.complete_agent_task(uuid, uuid, jsonb), public.retry_agent_task(uuid, uuid, text),
  public.complete_practice_skill(uuid, uuid, integer, text) to service_role;

revoke execute on function public.create_resume_analysis(uuid, uuid, text, text, integer),
  public.complete_resume_analysis(uuid, uuid, integer, jsonb, jsonb, jsonb, jsonb),
  public.start_coach_run(uuid, uuid, integer, text) from public, anon, authenticated;
grant execute on function public.create_resume_analysis(uuid, uuid, text, text, integer),
  public.complete_resume_analysis(uuid, uuid, integer, jsonb, jsonb, jsonb, jsonb),
  public.start_coach_run(uuid, uuid, integer, text) to service_role;
