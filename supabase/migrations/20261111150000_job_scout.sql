-- Add job scout tasks, helper notice batches and scout task completion.
-- Apply after 20261110220000_admin_backend.sql.
alter table public.user_agent_settings
  add column job_helper boolean not null default false,
  add column helper_drafts boolean not null default false,
  add column digest_email boolean not null default false;
alter table public.jobs add column scout_version integer not null default 0 check (scout_version >= 0);
alter table public.domain_events add column scout_version integer,
  add column scout_cursor uuid;
create unique index job_published_identity on public.domain_events(entity_id, scout_version)
  where type = 'job_published';
alter table public.agent_tasks drop constraint agent_tasks_action_check;
alter table public.agent_tasks add constraint agent_tasks_action_check
  check (action in ('analysis', 'coach', 'practice', 'scout'));
alter table public.agent_tasks add column job_id uuid references public.jobs(id) on delete cascade,
  add constraint scout_source_required check (action <> 'scout' or job_id is not null);
create unique index scout_task_identity on public.agent_tasks(job_id, source_version, owner_id)
  where action = 'scout';

create table public.helper_notice_items (
  task_id uuid primary key references public.agent_tasks(id) on delete cascade,
  owner_id uuid not null references public.profiles(id) on delete cascade,
  job_id uuid not null references public.jobs(id) on delete cascade,
  source_version integer not null,
  state text not null default 'pending' check (state in ('pending', 'delivered', 'cancelled'))
);
create index helper_notice_pending on public.helper_notice_items(owner_id) where state = 'pending';
create table public.helper_notice_batches (
  id uuid primary key default gen_random_uuid(),
  owner_id uuid not null references public.profiles(id) on delete cascade,
  tick_id uuid not null,
  day date not null,
  job_set text not null,
  unique (owner_id, tick_id),
  unique (owner_id, day, job_set)
);
create table public.helper_receipts (
  event_id uuid primary key,
  occurred_at timestamptz not null default clock_timestamp(),
  rule_version integer not null default 1 check (rule_version = 1),
  outcome text not null check (outcome in ('prepared', 'delivered'))
);
create trigger immutable_helper_receipt before update or delete on public.helper_receipts
  for each row execute function private.immutable_admin_event();
alter table public.helper_notice_items enable row level security;
alter table public.helper_notice_batches enable row level security;
alter table public.helper_receipts enable row level security;
revoke all on public.helper_notice_items, public.helper_notice_batches, public.helper_receipts from public, anon, authenticated;
grant all on public.helper_notice_items, public.helper_notice_batches to service_role;
grant select, insert on public.helper_receipts to service_role;

create function public.set_job_helper_settings(actor uuid, helper boolean, drafts boolean, digest_email boolean)
returns public.user_agent_settings language plpgsql security definer set search_path = '' as $$
declare r public.user_agent_settings;
begin
  perform 1 from public.profiles where id = actor for update;
  perform private.require_seeker(actor);
  if helper is null or drafts is null or digest_email is null then
    raise exception 'invalid_settings' using errcode = '23514';
  end if;
  insert into public.user_agent_settings(user_id, job_helper, helper_drafts, digest_email)
    values (actor, helper, drafts, digest_email)
    on conflict (user_id) do update set job_helper = excluded.job_helper,
      helper_drafts = excluded.helper_drafts, digest_email = excluded.digest_email returning * into r;
  if not helper then
    update public.agent_tasks set state = 'failed', finished_at = clock_timestamp(),
      claim_token = null, claim_expiry = null, safe_error_code = 'inactive_owner'
      where owner_id = actor and action = 'scout' and state in ('pending', 'running');
    update public.helper_notice_items set state = 'cancelled' where owner_id = actor and state = 'pending';
  end if;
  return r;
end;
$$;

create function private.scout_result(actor uuid, job uuid)
returns jsonb language sql stable set search_path = '' as $$
  with source as (
    select j.*, p.skills, p.preferred_locations from public.jobs j
      join public.seeker_profiles p on p.user_id = actor where j.id = job
  ), required as (
    select distinct lower(trim(skill)) skill from source, unnest(required_skills) skill where trim(skill) <> ''
  ), shared as (
    select skill from required where exists (select 1 from source, unnest(skills) owned where lower(trim(owned)) = skill)
  ), parts as (
    select coalesce((select jsonb_agg(skill order by skill collate "C") from shared), '[]'::jsonb) shared,
      coalesce((select jsonb_agg(skill order by skill collate "C") from required where skill not in (select skill from shared)), '[]'::jsonb) missing,
      coalesce(round(100.0 * (select count(*) from shared) / nullif((select count(*) from required), 0), 2), 0) coverage
  )
  select jsonb_build_object('suggested', exists (select 1 from source where status = 'published'
    and (application_deadline is null or application_deadline >= current_date)
    and not exists (select 1 from public.applications a where a.job_id = job and a.seeker_id = actor)
    and (cardinality(preferred_locations) = 0 or work_mode = 'remote' or exists
      (select 1 from unnest(preferred_locations) loc where lower(trim(loc)) = lower(trim(location))))
    and jsonb_array_length(shared) > 0 and 100 * (select count(*) from shared) >= 40 * (select count(*) from required)),
    'shared_skills', shared, 'missing_skills', missing, 'coverage', coverage,
    'receipt', jsonb_build_object('marker', 'Prepared automatically', 'rule_version', 1)) from parts;
$$;

create function public.scout_task_source(task uuid, token uuid, actor uuid)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare t public.agent_tasks; j public.jobs; p public.seeker_profiles;
begin
  perform private.require_seeker(actor);
  select * into t from public.agent_tasks where id = task and owner_id = actor and action = 'scout'
    and state = 'running' and claim_token = token and claim_expiry > clock_timestamp();
  if not found then raise exception 'stale_source' using errcode = '40001'; end if;
  if not exists (select 1 from public.user_agent_settings where user_id = actor and job_helper) then
    raise exception 'inactive_seeker' using errcode = '42501';
  end if;
  select * into j from public.jobs where id = t.job_id and scout_version = t.source_version;
  if not found then raise exception 'stale_source' using errcode = '40001'; end if;
  select * into p from public.seeker_profiles where user_id = actor;
  return jsonb_build_object('job', jsonb_build_object('status', j.status,
    'required_skills', array(select lower(trim(skill)) from unnest(j.required_skills) skill),
    'location', lower(trim(j.location)), 'work_mode', j.work_mode, 'application_deadline', j.application_deadline),
    'profile', jsonb_build_object('skills', array(select lower(trim(skill)) from unnest(p.skills) skill),
      'preferred_locations', array(select lower(trim(loc)) from unnest(p.preferred_locations) loc)),
    'applied', exists (select 1 from public.applications where job_id = j.id and seeker_id = actor), 'today', current_date);
end;
$$;
create or replace function public.claim_agent_task(task uuid)
returns setof public.agent_tasks language plpgsql security definer set search_path = '' as $$
begin
  perform 1 from public.profiles p where p.id = (select owner_id from public.agent_tasks where id = task) for update;
  perform 1 from public.user_agent_settings s where s.user_id = (select owner_id from public.agent_tasks where id = task) for update;
  update public.agent_tasks t set state = 'failed', finished_at = clock_timestamp(),
    claim_token = null, claim_expiry = null, safe_error_code = 'stale_source'
    where t.id = task and t.action = 'scout'
      and (t.state = 'pending' or (t.state = 'running' and t.claim_expiry <= clock_timestamp()))
      and (not exists (select 1 from public.profiles p join public.user_agent_settings s on s.user_id = p.id
        where p.id = t.owner_id and p.role = 'job_seeker' and p.account_status = 'active' and s.job_helper)
        or not exists (select 1 from public.jobs j where j.id = t.job_id and j.scout_version = t.source_version
          and j.status = 'published' and (j.application_deadline is null or j.application_deadline >= current_date)));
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
    and (t.action <> 'scout' or exists (select 1 from public.user_agent_settings s
        join public.jobs j on j.id = t.job_id where s.user_id = t.owner_id and s.job_helper
          and j.status = 'published' and j.scout_version = t.source_version
          and (j.application_deadline is null or j.application_deadline >= current_date)))
    returning t.*;
end;
$$;


create or replace function public.complete_agent_task(task uuid, token uuid, result jsonb)
returns boolean language plpgsql security definer set search_path = '' as $$
declare t public.agent_tasks; skill_row jsonb; question jsonb;
begin
  perform 1 from public.profiles p where p.id = (select owner_id from public.agent_tasks where id = task) for update;
  perform 1 from public.user_agent_settings s where s.user_id = (select owner_id from public.agent_tasks where id = task) for update;
  select * into t from public.agent_tasks where id = task for update;
  if not found or t.state <> 'running' or t.claim_token is distinct from token
    or t.claim_expiry <= clock_timestamp() then return false; end if;
  perform private.require_seeker(t.owner_id);
  if result is null or jsonb_typeof(result) <> 'object' then
    raise exception 'invalid_output' using errcode = '23514';
  end if;
  if t.action = 'scout' then
    if not exists (select 1 from public.user_agent_settings where user_id = t.owner_id and job_helper) then
      return false;
    end if;
    perform 1 from public.jobs where id = t.job_id and status = 'published' and scout_version = t.source_version
      and (application_deadline is null or application_deadline >= current_date) for share;
    if not found then raise exception 'stale_source' using errcode = '40001'; end if;
    if result is distinct from private.scout_result(t.owner_id, t.job_id) then
      raise exception 'invalid_output' using errcode = '23514';
    end if;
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
  if t.action = 'scout' then
    insert into public.helper_receipts(event_id, outcome) values (t.id, 'prepared') on conflict do nothing;
    if result->'suggested' = 'true'::jsonb then
      insert into public.helper_notice_items(task_id, owner_id, job_id, source_version)
        values (t.id, t.owner_id, t.job_id, t.source_version) on conflict do nothing;
    end if;
  end if;
  update public.agent_tasks set state = 'completed', output = result,
    finished_at = clock_timestamp(), claim_token = null, claim_expiry = null
    where id = task;
  return true;
end;
$$;

create or replace function public.retry_agent_task(task uuid, token uuid, error_code text)
returns boolean language plpgsql security definer set search_path = '' as $$
begin
  perform 1 from public.profiles p where p.id = (select owner_id from public.agent_tasks where id = task) for update;
  perform 1 from public.user_agent_settings s where s.user_id = (select owner_id from public.agent_tasks where id = task) for update;
  if error_code is null or error_code not in ('unavailable', 'invalid_output', 'stale_source', 'inactive_owner') then
    raise exception 'invalid_error_code' using errcode = '23514';
  end if;
  update public.agent_tasks set state = case when attempts >= 3 then 'failed' else 'pending' end,
    next_at = clock_timestamp() + interval '1 minute' * attempts,
    finished_at = case when attempts >= 3 then clock_timestamp() end,
    safe_error_code = error_code, claim_token = null, claim_expiry = null
    where id = task and state = 'running' and claim_token = token and claim_expiry > clock_timestamp()
      and (action <> 'scout' or exists (select 1 from public.profiles p
        join public.user_agent_settings s on s.user_id = p.id where p.id = owner_id
          and p.role = 'job_seeker' and p.account_status = 'active' and s.job_helper));
  return found;
end;
$$;


create function public.enqueue_job_scout(job uuid, batch_size integer default 100, after_user uuid default null)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare e public.domain_events; recipient record; last_user uuid; scanned integer := 0; wrote integer := 0; n integer;
begin
  if batch_size is null or batch_size not between 1 and 100 then
    raise exception 'invalid_page' using errcode = '23514';
  end if;
  select * into e from public.domain_events where entity_id = job and type = 'job_published' and processed_at is null
    order by scout_version, id limit 1 for update;
  if not found then return jsonb_build_object('enqueued', 0, 'cursor', null, 'done', true); end if;
  if after_user is not null and after_user is distinct from e.scout_cursor then
    raise exception 'stale_cursor' using errcode = '40001';
  end if;
  perform 1 from public.jobs where id = job and scout_version = e.scout_version and status = 'published'
    and (application_deadline is null or application_deadline >= current_date) for share;
  if not found then
    update public.domain_events set processed_at = clock_timestamp() where id = e.id;
    return jsonb_build_object('enqueued', 0, 'cursor', null, 'done', true);
  end if;
  last_user := e.scout_cursor;
  for recipient in select p.id from public.profiles p join public.user_agent_settings s on s.user_id = p.id
    where p.role = 'job_seeker' and p.account_status = 'active' and s.job_helper
      and (e.scout_cursor is null or p.id > e.scout_cursor)
    order by p.id limit batch_size for update of p, s loop
    insert into public.agent_tasks(event_id, owner_id, action, source_version, job_id)
      values (e.id, recipient.id, 'scout', e.scout_version, job) on conflict do nothing;
    get diagnostics n = row_count;
    wrote := wrote + n;
    scanned := scanned + 1;
    last_user := recipient.id;
  end loop;
  update public.domain_events set scout_cursor = last_user,
    processed_at = case when scanned < batch_size then clock_timestamp() end where id = e.id;
  return jsonb_build_object('enqueued', wrote, 'cursor', last_user, 'done', scanned < batch_size);
end;
$$;

create or replace function public.review_company_job(actor uuid, job uuid, decision public.job_status, note text)
returns public.jobs language plpgsql security definer set search_path = '' as $$
declare j public.jobs;
begin
  perform private.require_actor(actor, 'admin');
  if decision is null or decision not in ('published', 'rejected')
    or (decision = 'rejected' and nullif(trim(note), '') is null) then
    raise exception 'invalid_review' using errcode = '23514';
  end if;
  update public.jobs set status = decision, reviewed_by = actor, reviewed_at = clock_timestamp(),
    review_note = note, published_at = case when decision = 'published' then clock_timestamp() end,
    scout_version = scout_version + case when decision = 'published' then 1 else 0 end
    where id = job and status = 'pending_review' returning * into j;
  if not found then raise exception 'invalid_job_state' using errcode = '23514'; end if;
  if decision = 'published' then
    insert into public.domain_events(type, entity_id, scout_version)
      values ('job_published', j.id, j.scout_version) on conflict do nothing;
  end if;
  insert into public.admin_audit_events(actor_id, target_id, event) values (actor, job, 'job_reviewed');
  return j;
end;
$$;

create function public.publish_helper_notice(actor uuid, tick uuid)
returns boolean language plpgsql security definer set search_path = '' as $$
declare cfg public.user_agent_settings; item record; ids uuid[] := '{}'; lines text[] := '{}';
  reason jsonb; notice uuid; identity text;
  today date := (clock_timestamp() at time zone 'UTC')::date;
  day_start timestamptz := date_trunc('day', clock_timestamp() at time zone 'UTC') at time zone 'UTC';
begin
  if tick is null then raise exception 'invalid_tick' using errcode = '23514'; end if;
  perform 1 from public.profiles where id = actor for update;
  select * into cfg from public.user_agent_settings where user_id = actor for update;
  if not found or not cfg.job_helper or not exists (select 1 from public.profiles where id = actor
    and role = 'job_seeker' and account_status = 'active') then
    update public.helper_notice_items set state = 'cancelled' where owner_id = actor and state = 'pending';
    return false;
  end if;
  if exists (select 1 from public.helper_notice_batches where owner_id = actor and tick_id = tick) then return false; end if;
  if (select count(*) from public.notifications where user_id = actor and created_at >= day_start
    and created_at < day_start + interval '1 day') >= cfg.daily_alert_limit then return false; end if;
  for item in select i.*, j.title, j.scout_version, j.status from public.helper_notice_items i
    join public.jobs j on j.id = i.job_id where i.owner_id = actor and i.state = 'pending'
    order by i.job_id, i.task_id limit 100 for update of i for share of j loop
    reason := private.scout_result(actor, item.job_id);
    if item.source_version <> item.scout_version or reason->'suggested' <> 'true'::jsonb then
      update public.helper_notice_items set state = 'cancelled' where task_id = item.task_id;
      continue;
    end if;
    ids := array_append(ids, item.task_id);
    lines := array_append(lines, item.title || ': shared required skills: ' ||
      (select string_agg(value, ', ' order by value) from jsonb_array_elements_text(reason->'shared_skills')) ||
      '; missing required skills: ' || coalesce((select string_agg(value, ', ' order by value)
        from jsonb_array_elements_text(reason->'missing_skills')), 'none') || '; coverage ' || (reason->>'coverage') || '%.');
  end loop;
  if cardinality(ids) = 0 then return false; end if;
  identity := md5(array_to_string(ids, ','));
  insert into public.helper_notice_batches(owner_id, tick_id, day, job_set) values (actor, tick, today, identity)
    on conflict do nothing returning id into notice;
  if not found then return false; end if;
  insert into public.notifications(id, user_id, kind, title, body, link, duplicate_key)
    values (notice, actor, 'job_helper', 'Job suggestions for you',
      'Prepared automatically. ' || array_to_string(lines, E'\n'), '/seeker/jobs', 'helper:' || today::text || ':' || identity);
  update public.helper_notice_items set state = 'delivered' where task_id = any(ids);
  insert into public.helper_receipts(event_id, outcome) values (notice, 'delivered');
  return true;
end;
$$;

revoke all on function public.set_job_helper_settings(uuid, boolean, boolean, boolean),
  public.scout_task_source(uuid, uuid, uuid), public.enqueue_job_scout(uuid, integer, uuid),
  public.publish_helper_notice(uuid, uuid) from public, anon, authenticated;
grant execute on function public.set_job_helper_settings(uuid, boolean, boolean, boolean),
  public.scout_task_source(uuid, uuid, uuid), public.enqueue_job_scout(uuid, integer, uuid),
  public.publish_helper_notice(uuid, uuid) to service_role;
revoke all on function private.scout_result(uuid, uuid) from public, anon, authenticated;
