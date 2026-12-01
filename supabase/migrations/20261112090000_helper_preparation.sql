-- autonomy round 2: private drafts for the best matches, company evidence reports, coach questions
alter table public.agent_tasks add column created_at timestamptz not null default clock_timestamp();
alter table public.agent_tasks drop constraint agent_tasks_action_check;
alter table public.agent_tasks add constraint agent_tasks_action_check
  check (action in ('analysis', 'coach', 'practice', 'scout', 'draft'));
alter table public.agent_tasks drop constraint scout_source_required;
alter table public.agent_tasks add constraint scout_source_required check (action not in ('scout', 'draft') or job_id is not null);
-- a draft task carries the profile version it was asked for
create unique index draft_task_identity on public.agent_tasks(job_id, owner_id, source_version) where action = 'draft';

alter table public.seeker_profiles add column version integer not null default 1 check (version > 0);

create table public.helper_drafts (
  id uuid primary key default gen_random_uuid(),
  owner_id uuid not null references public.profiles(id) on delete cascade,
  job_id uuid not null references public.jobs(id) on delete cascade,
  task_id uuid unique references public.agent_tasks(id) on delete set null,
  analysis_id uuid not null references public.resume_analyses(id) on delete cascade,
  profile_version integer not null,
  job_version integer not null,
  draft text not null check (length(trim(draft)) between 1 and 2000),
  claims jsonb not null check (jsonb_typeof(claims) = 'array' and jsonb_array_length(claims) > 0),
  missing_skills jsonb not null default '[]'::jsonb check (jsonb_typeof(missing_skills) = 'array'),
  marker text not null check (marker in ('AI-assisted preparation', 'Prepared automatically')),
  state text not null default 'ready' check (state in ('ready', 'stale', 'dismissed')),
  created_at timestamptz not null default clock_timestamp(),
  unique (owner_id, job_id, profile_version)
);
alter table public.helper_drafts enable row level security;
create policy "Seekers read own drafts" on public.helper_drafts for select to authenticated
  using (private.is_active() and owner_id = auth.uid());
revoke all on public.helper_drafts from public, anon, authenticated;
grant select on public.helper_drafts to authenticated;
grant select, insert, update on public.helper_drafts to service_role;

-- runs as the owner of the function, since seekers edit their profile from the browser
create function private.bump_profile_version()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if (new.headline, new.summary, new.skills, new.education, new.experience, new.years_experience)
    is distinct from (old.headline, old.summary, old.skills, old.education, old.experience, old.years_experience) then
    new.version := old.version + 1;
    update public.helper_drafts set state = 'stale' where owner_id = new.user_id and state = 'ready';
  end if;
  return new;
end;
$$;
create trigger bump_profile_version before update on public.seeker_profiles
  for each row execute function private.bump_profile_version();

-- a closed, edited or republished job makes its drafts stale
create function private.stale_job_drafts()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if new.status <> 'published' or new.scout_version is distinct from old.scout_version
    or (new.title, new.description, new.required_skills) is distinct from (old.title, old.description, old.required_skills) then
    update public.helper_drafts set state = 'stale' where job_id = new.id and state = 'ready';
  end if;
  return new;
end;
$$;
create trigger stale_job_drafts after update on public.jobs
  for each row execute function private.stale_job_drafts();

-- the suggestion a draft is for is still current
create function private.draft_still_wanted(owner uuid, job uuid)
returns boolean language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.jobs j join public.agent_tasks s on s.job_id = j.id
      and s.owner_id = owner and s.action = 'scout' and s.state = 'completed'
      and s.source_version = j.scout_version and s.output->'suggested' = 'true'::jsonb
    where j.id = job and j.status = 'published'
      and (j.application_deadline is null or j.application_deadline >= current_date))
    and not exists (select 1 from public.applications a where a.job_id = job and a.seeker_id = owner)
    and exists (select 1 from public.user_agent_settings c join public.profiles p on p.id = c.user_id
      where c.user_id = owner and c.job_helper and c.helper_drafts and p.role = 'job_seeker' and p.account_status = 'active');
$$;

-- every claim is checked against the seeker's own analysis before the draft is kept
create function private.save_helper_draft(t public.agent_tasks, output jsonb)
returns void language plpgsql security definer set search_path = '' as $$
declare a public.resume_analyses; claim jsonb; owned text[]; at_work text[]; job_now integer;
begin
  if not private.draft_still_wanted(t.owner_id, t.job_id)
    or (select version from public.seeker_profiles where user_id = t.owner_id) is distinct from t.source_version then
    raise exception 'stale_source' using errcode = '40001';
  end if;
  select * into a from public.resume_analyses where id = (output->>'analysis_id')::uuid
    and owner_id = t.owner_id and state = 'completed';
  if not found then raise exception 'stale_source' using errcode = '40001'; end if;
  if jsonb_typeof(output->'draft') is distinct from 'string'
    or length(trim(output->>'draft')) not between 1 and 2000
    or jsonb_typeof(output->'claims') is distinct from 'array' or jsonb_array_length(output->'claims') = 0
    or jsonb_typeof(output->'missing_skills') is distinct from 'array'
    or output->>'marker' not in ('AI-assisted preparation', 'Prepared automatically') then
    raise exception 'invalid_output' using errcode = '23514';
  end if;
  owned := array(select lower(trim(value)) from jsonb_array_elements_text(
    case when jsonb_typeof(a.result->'profile'->'skills') = 'array' then a.result->'profile'->'skills' else '[]'::jsonb end));
  at_work := array(select lower(trim(value->>'name')) from jsonb_array_elements(
    case when jsonb_typeof(a.result->'assessment'->'skills_detail') = 'array' then a.result->'assessment'->'skills_detail'
      else '[]'::jsonb end) where value->>'found' = 'work');
  for claim in select value from jsonb_array_elements(output->'claims') loop
    if jsonb_typeof(claim->'skill') is distinct from 'string' or claim->>'evidence' not in ('work', 'listed')
      or not (lower(trim(claim->>'skill')) = any(owned))
      or (claim->>'evidence' = 'work' and not (lower(trim(claim->>'skill')) = any(at_work))) then
      raise exception 'invalid_output' using errcode = '23514';
    end if;
  end loop;
  -- at most three drafts a day, counted when they are saved
  if (select count(*) from public.helper_drafts where owner_id = t.owner_id
    and created_at >= date_trunc('day', clock_timestamp() at time zone 'UTC') at time zone 'UTC') >= 3 then
    raise exception 'stale_source' using errcode = '40001';
  end if;
  select scout_version into job_now from public.jobs where id = t.job_id;
  update public.helper_drafts set state = 'stale' where owner_id = t.owner_id and job_id = t.job_id and state = 'ready';
  insert into public.helper_drafts(owner_id, job_id, task_id, analysis_id, profile_version, job_version, draft, claims,
    missing_skills, marker)
    values (t.owner_id, t.job_id, t.id, a.id, t.source_version, job_now, output->>'draft', output->'claims',
      output->'missing_skills', output->>'marker')
    on conflict (owner_id, job_id, profile_version) do nothing;
  insert into public.helper_receipts(event_id, outcome) values (t.id, 'prepared') on conflict do nothing;
end;
$$;

-- the best suggested jobs get a draft, three a day at most; only seekers with room and work are picked
create function public.enqueue_helper_drafts(batch_size integer default 100)
returns integer language plpgsql security definer set search_path = '' as $$
declare seeker record; job record; room integer; wrote integer := 0; n integer; event uuid;
  day_start timestamptz := date_trunc('day', clock_timestamp() at time zone 'UTC') at time zone 'UTC';
begin
  if batch_size is null or batch_size not between 1 and 100 then
    raise exception 'invalid_page' using errcode = '23514';
  end if;
  for seeker in select p.id, sp.version, (select count(*) from public.agent_tasks d where d.owner_id = p.id
      and d.action = 'draft' and d.created_at >= day_start) as used
    from public.profiles p join public.user_agent_settings s on s.user_id = p.id
    join public.seeker_profiles sp on sp.user_id = p.id
    where p.role = 'job_seeker' and p.account_status = 'active' and s.job_helper and s.helper_drafts
      and (select count(*) from public.agent_tasks d where d.owner_id = p.id and d.action = 'draft'
        and d.created_at >= day_start) < 3
      and exists (select 1 from public.agent_tasks t where t.owner_id = p.id and t.action = 'scout'
        and t.state = 'completed' and t.output->'suggested' = 'true'::jsonb
        and private.draft_still_wanted(p.id, t.job_id)
        and not exists (select 1 from public.agent_tasks d where d.owner_id = p.id and d.job_id = t.job_id
          and d.action = 'draft' and d.source_version = sp.version))
    order by used, p.id limit batch_size for update of s loop
    room := 3 - seeker.used;
    for job in select t.job_id from public.agent_tasks t join public.jobs j on j.id = t.job_id
      and j.scout_version = t.source_version
      where t.owner_id = seeker.id and t.action = 'scout' and t.state = 'completed'
        and t.output->'suggested' = 'true'::jsonb and private.draft_still_wanted(seeker.id, t.job_id)
        and not exists (select 1 from public.agent_tasks d where d.owner_id = seeker.id and d.job_id = j.id
          and d.action = 'draft' and d.source_version = seeker.version)
      order by (t.output->>'coverage')::numeric desc, j.published_at desc, j.id limit room loop
      insert into public.domain_events(type, entity_id, user_id) values ('draft_requested', job.job_id, seeker.id)
        returning id into event;
      insert into public.agent_tasks(event_id, owner_id, action, source_version, job_id)
        values (event, seeker.id, 'draft', seeker.version, job.job_id) on conflict do nothing;
      get diagnostics n = row_count;
      wrote := wrote + n;
    end loop;
  end loop;
  return wrote;
end;
$$;

create function public.read_helper_drafts(actor uuid, dismiss uuid default null)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare result jsonb;
begin
  perform private.require_seeker(actor);
  if dismiss is not null then
    update public.helper_drafts set state = 'dismissed' where id = dismiss and owner_id = actor and state <> 'dismissed';
    if not found then raise exception 'draft_missing' using errcode = '42501'; end if;
  end if;
  select coalesce(jsonb_agg(to_jsonb(d) order by d.created_at desc, d.id), '[]'::jsonb) into result from
    (select distinct on (h.job_id) h.id, h.job_id, j.title as job_title, h.draft, h.claims, h.missing_skills,
        h.marker, h.state, h.created_at
      from public.helper_drafts h join public.jobs j on j.id = h.job_id
      where h.owner_id = actor and h.state in ('ready', 'stale') order by h.job_id, h.created_at desc, h.id limit 20) d;
  return result;
end;
$$;

-- a company member chooses to have evidence reports prepared on arrival; it acts as that member
alter table public.companies add column auto_reports_by uuid references public.profiles(id) on delete set null,
  add column auto_reports_version integer not null default 0 check (auto_reports_version >= 0);

create function public.set_company_auto_reports(actor uuid, company uuid, enabled boolean)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare c public.companies;
begin
  perform private.require_recruiter(actor, company);
  if enabled is null then raise exception 'invalid_settings' using errcode = '23514'; end if;
  update public.companies set auto_reports_by = case when enabled then actor end,
    auto_reports_version = auto_reports_version + 1 where id = company returning * into c;
  return jsonb_build_object('enabled', c.auto_reports_by is not null, 'by_me', c.auto_reports_by = actor,
    'version', c.auto_reports_version);
end;
$$;

create function public.read_company_auto_reports(actor uuid, company uuid)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare c public.companies;
begin
  perform private.require_recruiter(actor, company);
  select * into c from public.companies where id = company;
  return jsonb_build_object('enabled', c.auto_reports_by is not null, 'by_me', c.auto_reports_by = actor,
    'version', c.auto_reports_version);
end;
$$;

-- the consent the backend acted on is still the current one
create function public.auto_report_allowed(actor uuid, company uuid, version integer)
returns boolean language plpgsql security definer set search_path = '' as $$
begin
  perform private.require_recruiter(actor, company);
  return exists (select 1 from public.companies where id = company and auto_reports_by = actor
    and auto_reports_version = version);
exception when insufficient_privilege then
  return false;
end;
$$;

-- applications that still need a report, checked again by the backend before it acts
create function public.pending_auto_reports(batch_size integer default 20)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare result jsonb;
begin
  if batch_size is null or batch_size not between 1 and 50 then
    raise exception 'invalid_page' using errcode = '23514';
  end if;
  select coalesce(jsonb_agg(to_jsonb(r)), '[]'::jsonb) into result from (
    select a.id as application_id, c.id as company_id, c.auto_reports_by as actor, c.auto_reports_version as version
      from public.applications a join public.jobs j on j.id = a.job_id join public.companies c on c.id = j.company_id
      join public.profiles p on p.id = c.auto_reports_by
      join public.company_members m on m.company_id = c.id and m.user_id = c.auto_reports_by
      where p.role = 'recruiter' and p.account_status = 'active'
        and a.status not in ('withdrawn', 'hired', 'rejected')
        and not exists (select 1 from public.agent_runs r where r.application_id = a.id
          and r.owner_id = c.auto_reports_by and r.agent = 'recruitment'
          and (r.status not in ('preparing', 'running') or r.updated_at > clock_timestamp() - interval '10 minutes'))
      order by a.applied_at, a.id limit batch_size) r;
  return result;
end;
$$;

create or replace function public.claim_agent_task(task uuid)
returns setof public.agent_tasks language plpgsql security definer set search_path = '' as $$
begin
  perform 1 from public.profiles p where p.id = (select owner_id from public.agent_tasks where id = task) for update;
  perform 1 from public.user_agent_settings s where s.user_id = (select owner_id from public.agent_tasks where id = task) for update;
  update public.agent_tasks t set state = 'failed', finished_at = clock_timestamp(),
    claim_token = null, claim_expiry = null, safe_error_code = 'stale_source'
    where t.id = task and t.action in ('scout', 'draft')
      and (t.state = 'pending' or (t.state = 'running' and t.claim_expiry <= clock_timestamp()))
      and (not exists (select 1 from public.profiles p join public.user_agent_settings s on s.user_id = p.id
        where p.id = t.owner_id and p.role = 'job_seeker' and p.account_status = 'active' and s.job_helper
          and (t.action <> 'draft' or s.helper_drafts))
        or not exists (select 1 from public.jobs j where j.id = t.job_id and (t.action = 'draft' or j.scout_version = t.source_version)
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
    and (t.action not in ('scout', 'draft') or exists (select 1 from public.user_agent_settings s
        join public.jobs j on j.id = t.job_id where s.user_id = t.owner_id and s.job_helper
          and (t.action <> 'draft' or s.helper_drafts)
          and j.status = 'published' and (t.action = 'draft' or j.scout_version = t.source_version)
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
  if t.action = 'draft' then
    perform private.save_helper_draft(t, result);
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
      and (action not in ('scout', 'draft') or exists (select 1 from public.profiles p
        join public.user_agent_settings s on s.user_id = p.id where p.id = owner_id
          and p.role = 'job_seeker' and p.account_status = 'active' and s.job_helper
          and (action <> 'draft' or s.helper_drafts)));
  return found;
end;
$$;

create or replace function public.set_job_helper_settings(actor uuid, helper boolean, drafts boolean, digest_email boolean)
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
  if not helper or not drafts then
    update public.agent_tasks set state = 'failed', finished_at = clock_timestamp(),
      claim_token = null, claim_expiry = null, safe_error_code = 'inactive_owner'
      where owner_id = actor and action = 'draft' and state in ('pending', 'running');
  end if;
  if not helper then
    update public.agent_tasks set state = 'failed', finished_at = clock_timestamp(),
      claim_token = null, claim_expiry = null, safe_error_code = 'inactive_owner'
      where owner_id = actor and action = 'scout' and state in ('pending', 'running');
    update public.helper_notice_items set state = 'cancelled' where owner_id = actor and state = 'pending';
  end if;
  return r;
end;
$$;

create or replace function public.admin_maintenance()
returns jsonb language plpgsql security definer set search_path = '' as $$
declare account_row record; step_row record; disabled integer := 0; reminders integer := 0; wrote integer;
  today_date date := (clock_timestamp() at time zone 'UTC')::date;
  today timestamptz := date_trunc('day', clock_timestamp() at time zone 'UTC') at time zone 'UTC';
begin
  for account_row in select id from public.profiles where account_status = 'active'
    and deletion_requested_at <= clock_timestamp() - interval '30 days'
    order by deletion_requested_at, id limit 100 for update skip locked loop
    update public.profiles set account_status = 'disabled' where id = account_row.id;
    insert into public.admin_audit_events(target_id, event) values (account_row.id, 'grace_elapsed');
    disabled := disabled + 1;
  end loop;
  for account_row in select cfg.user_id from public.user_agent_settings cfg join public.profiles pr on pr.id = cfg.user_id
    where cfg.reminders_on and cfg.daily_alert_limit > 0 and pr.role = 'job_seeker' and pr.account_status = 'active'
      and (select count(*) from public.notifications n where n.user_id = pr.id and n.created_at >= today
        and n.created_at < today + interval '1 day') < cfg.daily_alert_limit
      and exists (select 1 from public.missions m join public.mission_steps st on st.mission_id = m.id
        where m.owner_id = pr.id and m.status = 'active' and st.status = 'todo' and st.due <= today_date
          and not exists (select 1 from public.notifications n where n.user_id = pr.id
            and n.duplicate_key = 'step:' || st.id::text || ':' || st.due::text))
    order by cfg.user_id limit 100 for update of pr, cfg skip locked loop
    for step_row in select st.id, st.due, st.task from public.mission_steps st join public.missions m on m.id = st.mission_id
      where m.owner_id = account_row.user_id and m.status = 'active' and st.status = 'todo' and st.due <= today_date
        and not exists (select 1 from public.notifications n where n.user_id = account_row.user_id
          and n.duplicate_key = 'step:' || st.id::text || ':' || st.due::text)
      order by st.due, st.id limit 20 for share of m, st loop
      if (select count(*) from public.notifications where user_id = account_row.user_id and created_at >= today
        and created_at < today + interval '1 day') >=
        (select daily_alert_limit from public.user_agent_settings where user_id = account_row.user_id) then exit; end if;
      insert into public.notifications(user_id, kind, title, body, link, duplicate_key)
        values (account_row.user_id, 'due_step', 'A plan step is due',
          'Your step "' || left(step_row.task, 120) || '" is due. How did it go? Mark it done on your plan when you finish, or keep going at your own pace.',
          '/seeker/roadmap',
          'step:' || step_row.id::text || ':' || step_row.due::text) on conflict do nothing;
      get diagnostics wrote = row_count;
      reminders := reminders + wrote;
    end loop;
  end loop;
  return jsonb_build_object('disabled', disabled, 'reminders', reminders);
end;
$$;

revoke all on function private.bump_profile_version(), private.save_helper_draft(public.agent_tasks, jsonb),
  private.stale_job_drafts(), private.draft_still_wanted(uuid, uuid) from public, anon, authenticated;
revoke all on function public.enqueue_helper_drafts(integer), public.read_helper_drafts(uuid, uuid),
  public.set_company_auto_reports(uuid, uuid, boolean), public.read_company_auto_reports(uuid, uuid),
  public.pending_auto_reports(integer), public.auto_report_allowed(uuid, uuid, integer) from public, anon, authenticated;
grant execute on function public.enqueue_helper_drafts(integer), public.read_helper_drafts(uuid, uuid),
  public.set_company_auto_reports(uuid, uuid, boolean), public.read_company_auto_reports(uuid, uuid),
  public.pending_auto_reports(integer), public.auto_report_allowed(uuid, uuid, integer) to service_role;
