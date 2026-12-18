-- Add recruiter workspace actions, preparation requests and recommended jobs.
-- Extend standing rule actions to allow preparation contact drafts.
-- Apply after 20261110200000_jobs_applications.sql.
create function public.manage_company_job(actor uuid, company uuid, job uuid, action text)
returns public.jobs language plpgsql security definer set search_path = '' as $$
declare j public.jobs;
begin
  perform private.require_recruiter(actor, company);
  select * into j from public.jobs where id = job and company_id = company for update;
  if not found then raise exception 'job_missing' using errcode = '42501'; end if;
  if action = 'delete' and j.status in ('draft', 'rejected') then
    delete from public.jobs where id = job;
  elsif action = 'close' and j.status = 'published' then
    update public.jobs set status = 'closed', closed_at = clock_timestamp() where id = job returning * into j;
  elsif action = 'reopen' and j.status = 'closed' then
    update public.jobs set status = 'pending_review', closed_at = null, reviewed_by = null,
      reviewed_at = null, published_at = null where id = job returning * into j;
  else
    raise exception 'invalid_job_state' using errcode = '23514';
  end if;
  return j;
end;
$$;

create or replace function public.start_application_preparation(actor uuid, application uuid, purpose text)
returns public.agent_runs language plpgsql security definer set search_path = '' as $$
declare r public.agent_runs; company uuid;
begin
  select j.company_id into company from public.applications a join public.jobs j on j.id = a.job_id
    where a.id = application and a.status not in ('withdrawn', 'hired', 'rejected') for update of a;
  perform private.require_recruiter(actor, company);
  select * into r from public.agent_runs where application_id = application and owner_id = actor
    and agent = 'recruitment' order by started_at desc, id limit 1;
  if found then return r; end if;
  insert into public.agent_runs(agent, owner_id, application_id, goal, status)
    values ('recruitment', actor, application, purpose, 'preparing') returning * into r;
  return r;
end;
$$;

create function public.save_recruitment_run(actor uuid, run uuid, expected_version integer,
  new_status public.run_status, new_context jsonb, new_reply text, new_receipt jsonb,
  checkpoint jsonb, calls integer)
returns integer language plpgsql security definer set search_path = '' as $$
declare r public.agent_runs; company uuid;
begin
  select * into r from public.agent_runs where id = run and owner_id = actor
    and agent = 'recruitment' for update;
  if not found then raise exception 'run_not_owned' using errcode = '42501'; end if;
  select j.company_id into company from public.applications a join public.jobs j on j.id = a.job_id
    where a.id = r.application_id and a.status not in ('withdrawn', 'hired', 'rejected') for share of a;
  perform private.require_recruiter(actor, company);
  if r.version is distinct from expected_version or r.status in ('done', 'failed', 'recovered') then
    raise exception 'stale_run' using errcode = '40001';
  end if;
  if new_status is null or new_status not in ('preparing', 'running', 'paused_for_user', 'paused_for_approval', 'done', 'recovered', 'failed')
    or calls is null or calls < r.model_calls or calls > 16
    or new_context is null or jsonb_typeof(new_context) <> 'object'
    or new_context->'ctx'->>'application_id' is distinct from r.application_id::text
    or new_context->'ctx'->>'company_id' is distinct from company::text
    or checkpoint is null or jsonb_typeof(checkpoint) <> 'object' then
    raise exception 'invalid_run_state' using errcode = '23514';
  end if;
  update public.agent_runs set version = version + 1, status = new_status, context = new_context,
    reply = new_reply, receipt = new_receipt, model_calls = calls,
    finished_at = case when new_status in ('done', 'recovered', 'failed') then clock_timestamp() end where id = run;
  insert into public.agent_checkpoints(run_id, state, waiting_for) values (run, checkpoint, checkpoint->>'waiting_for')
    on conflict (run_id) do update set state = excluded.state, waiting_for = excluded.waiting_for, saved_at = clock_timestamp();
  return r.version + 1;
end;
$$;

create function public.recommended_jobs(actor uuid, page_size integer, page_offset integer)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare result jsonb;
begin
  perform private.require_seeker(actor);
  if page_size is null or page_size not between 1 and 100 or page_offset is null or page_offset not between 0 and 10000 then
    raise exception 'invalid_page' using errcode = '23514';
  end if;
  select coalesce(jsonb_agg(to_jsonb(r)), '[]'::jsonb) into result from (
    select j.id, j.company_id, j.title, j.description, j.location, j.work_type, j.work_mode,
      j.experience_level, j.required_skills, j.education_requirement, j.industry, j.vacancy_count,
      j.application_deadline, j.status, j.published_at,
      (select count(*)::float / greatest(cardinality(j.required_skills), 1) from unnest(j.required_skills) skill
        where exists (select 1 from public.seeker_profiles p, unnest(p.skills) owned
          where p.user_id = actor and lower(trim(owned)) = lower(trim(skill)))) as coverage
    from public.jobs j where j.status = 'published'
    order by coverage desc, j.published_at desc, j.id
    limit page_size offset page_offset
  ) r;
  return result;
end;
$$;

revoke execute on function public.manage_company_job(uuid, uuid, uuid, text),
  public.save_recruitment_run(uuid, uuid, integer, public.run_status, jsonb, text, jsonb, jsonb, integer),
  public.recommended_jobs(uuid, integer, integer) from public, anon, authenticated;
grant execute on function public.manage_company_job(uuid, uuid, uuid, text),
  public.save_recruitment_run(uuid, uuid, integer, public.run_status, jsonb, text, jsonb, jsonb, integer),
  public.recommended_jobs(uuid, integer, integer) to service_role;

alter table public.application_requests
  add column run_id uuid references public.agent_runs(id),
  add column skill text;
create unique index one_request_per_preparation on public.application_requests(run_id) where run_id is not null;

alter table public.admin_standing_rules drop constraint admin_standing_rules_allowed_action_ids_check;
alter table public.admin_standing_rules add constraint admin_standing_rules_allowed_action_ids_check
  check (allowed_action_ids <@ array['create_incident', 'prepare_evidence_request']::text[]);

create function public.contact_preparation_allowed(actor uuid, application uuid)
returns boolean language plpgsql security definer set search_path = '' as $$
declare event uuid := md5(application::text || ':contact-rule')::uuid; added uuid;
begin
  perform private.require_request_actor(actor, application);
  perform 1 from public.admin_standing_rules r join public.profiles p on p.id = r.approved_by
    where r.enabled and r.scope = 'approval' and 'prepare_evidence_request' = any(r.allowed_action_ids)
      and r.expires_at > clock_timestamp() and p.role = 'admin' and p.account_status = 'active';
  if found then return true; end if;
  insert into public.domain_events(id, type, entity_id, payload, processed_at)
    values (event, 'contact_preparation_blocked', application, '{}', clock_timestamp())
    on conflict (id) do nothing returning id into added;
  if added is not null then
    insert into public.notifications(user_id, kind, title, body, link)
      select id, 'rule_required', 'Preparation needs a rule', 'Review the rules for candidate questions.', '/admin/rules'
      from public.profiles where role = 'admin' and account_status = 'active';
  end if;
  return false;
end;
$$;
revoke execute on function public.contact_preparation_allowed(uuid, uuid) from public, anon, authenticated;
grant execute on function public.contact_preparation_allowed(uuid, uuid) to service_role;

create function public.draft_preparation_request(actor uuid, application uuid, run uuid, expected_version integer)
returns public.application_requests language plpgsql security definer set search_path = '' as $$
declare r public.agent_runs; q public.application_requests; draft jsonb;
begin
  perform private.require_request_actor(actor, application);
  select * into r from public.agent_runs where id = run and application_id = application
    and owner_id = actor and agent = 'recruitment' for update;
  if not found then raise exception 'run_not_owned' using errcode = '42501'; end if;
  if r.version is distinct from expected_version or r.status <> 'paused_for_approval' then
    raise exception 'stale_run' using errcode = '40001';
  end if;
  if not public.contact_preparation_allowed(actor, application) then
    raise exception 'rule_required' using errcode = '42501';
  end if;
  select state->'draft' into draft from public.agent_checkpoints where run_id = run and waiting_for = 'approval';
  if draft is null or nullif(trim(draft->>'question'), '') is null or nullif(trim(draft->>'skill'), '') is null then
    raise exception 'invalid_draft' using errcode = '23514';
  end if;
  insert into public.application_requests(application_id, run_id, skill, draft)
    values (application, run, draft->>'skill', draft->>'question') returning * into q;
  return q;
end;
$$;

create or replace function public.share_application_request(actor uuid, request uuid, approval uuid)
returns public.application_requests language plpgsql security definer set search_path = '' as $$
declare r public.application_requests;
begin
  select * into r from public.application_requests where id = request for update;
  perform private.require_request_actor(actor, r.application_id);
  if r.id is null or r.shared_at is not null then raise exception 'request_unavailable' using errcode = '42501'; end if;
  update public.request_approvals set consumed_at = clock_timestamp()
    where id = approval and request_id = request and recruiter_id = actor
      and draft = r.draft and version = r.version and expires_at > clock_timestamp() and consumed_at is null;
  if not found then raise exception 'approval_refused' using errcode = '42501'; end if;
  if r.run_id is not null then
    if not public.contact_preparation_allowed(actor, r.application_id) then
      raise exception 'rule_required' using errcode = '42501';
    end if;
    update public.agent_runs set status = 'paused_for_user', version = version + 1
      where id = r.run_id and owner_id = actor and status = 'paused_for_approval';
    if not found then raise exception 'stale_run' using errcode = '40001'; end if;
    update public.agent_checkpoints set waiting_for = 'candidate',
      state = jsonb_set(state, '{waiting_for}', '"candidate"'::jsonb), saved_at = clock_timestamp()
      where run_id = r.run_id and waiting_for = 'approval';
    if not found then raise exception 'stale_run' using errcode = '40001'; end if;
  end if;
  update public.application_requests set shared_at = clock_timestamp() where id = request returning * into r;
  return r;
end;
$$;

revoke execute on function public.draft_preparation_request(uuid, uuid, uuid, integer) from public, anon, authenticated;
grant execute on function public.draft_preparation_request(uuid, uuid, uuid, integer) to service_role;

