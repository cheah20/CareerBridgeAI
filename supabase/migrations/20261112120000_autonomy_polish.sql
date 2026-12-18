-- Add job draft versions and tie helper drafts to job and profile versions.
-- Refresh draft, digest and notice functions after the earlier changes.
-- Apply after 20261112100000_helper_digest.sql.
alter table public.jobs add column draft_version integer not null default 1;
update public.jobs set draft_version = scout_version + 1;
update public.helper_drafts set state = 'stale' where state = 'ready';
create function private.bump_job_draft_version()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if (to_jsonb(new) - 'updated_at' - 'draft_version') is distinct from
    (to_jsonb(old) - 'updated_at' - 'draft_version') then
    new.draft_version := old.draft_version + 1;
  else
    new.draft_version := old.draft_version;
  end if;
  return new;
end;
$$;
create trigger bump_job_draft_version before update on public.jobs
  for each row execute function private.bump_job_draft_version();
revoke all on function private.bump_job_draft_version() from public, anon, authenticated;

alter table public.agent_tasks add column draft_job_version integer;
update public.agent_tasks t set draft_job_version = j.draft_version from public.jobs j
  where t.action = 'draft' and j.id = t.job_id;
drop index public.draft_task_identity;
create unique index draft_task_identity on public.agent_tasks(job_id, owner_id, source_version, draft_job_version)
  where action = 'draft' and state not in ('cancelled', 'failed');
alter table public.helper_drafts drop constraint helper_drafts_owner_id_job_id_profile_version_key;
alter table public.helper_drafts add unique (owner_id, job_id, profile_version, job_version);
alter table public.helper_digest_mail add column claimed_at timestamptz;
update public.helper_digest_mail m set claimed_at = d.prepared_at from public.helper_digests d
  where d.id = m.digest_id and m.state = 'unknown';

create or replace function private.save_helper_draft(t public.agent_tasks, output jsonb)
returns void language plpgsql security definer set search_path = '' as $$
declare a public.resume_analyses; claim jsonb; owned text[]; at_work text[]; job_now integer;
begin
  perform 1 from public.seeker_profiles where user_id = t.owner_id for update;
  select draft_version into job_now from public.jobs where id = t.job_id and status = 'published' for share;
  if not found or job_now is distinct from (output->>'job_version')::integer
    or job_now is distinct from t.draft_job_version then
    raise exception 'stale_source' using errcode = '40001';
  end if;
  if not private.draft_still_wanted(t.owner_id, t.job_id)
    or (select version from public.seeker_profiles where user_id = t.owner_id) is distinct from t.source_version then
    raise exception 'stale_source' using errcode = '40001';
  end if;
  select * into a from public.resume_analyses where id = (output->>'analysis_id')::uuid
    and owner_id = t.owner_id and state = 'completed' for share;
  if a.version is distinct from (output->>'analysis_version')::integer then
    raise exception 'stale_source' using errcode = '40001';
  end if;
  if a.id is distinct from (select id from public.resume_analyses where owner_id = t.owner_id
    and state = 'completed' order by created_at desc, id desc limit 1) then
    raise exception 'stale_source' using errcode = '40001';
  end if;
  if not found then raise exception 'stale_source' using errcode = '40001'; end if;
  if jsonb_typeof(output->'draft') is distinct from 'string'
    or length(trim(output->>'draft')) not between 1 and 2000
    or jsonb_typeof(output->'claims') is distinct from 'array' or jsonb_array_length(output->'claims') = 0
    or jsonb_typeof(output->'missing_skills') is distinct from 'array'
    or (output->>'marker' is distinct from 'AI-assisted preparation'
      and output->>'marker' is distinct from 'Prepared automatically') then
    raise exception 'invalid_output' using errcode = '23514';
  end if;
  owned := array(select lower(trim(value)) from jsonb_array_elements_text(
    case when jsonb_typeof(a.result->'profile'->'skills') = 'array' then a.result->'profile'->'skills' else '[]'::jsonb end));
  at_work := array(select lower(trim(value->>'name')) from jsonb_array_elements(
    case when jsonb_typeof(a.result->'assessment'->'skills_detail') = 'array' then a.result->'assessment'->'skills_detail'
      else '[]'::jsonb end) where value->>'found' = 'work');
  for claim in select value from jsonb_array_elements(output->'claims') loop
    if jsonb_typeof(claim->'skill') is distinct from 'string' or jsonb_typeof(claim->'source') is distinct from 'string'
      or (claim->>'evidence' is distinct from 'work' and claim->>'evidence' is distinct from 'listed')
      or not (lower(trim(claim->>'skill')) = any(owned))
      or (claim->>'evidence' = 'work' and not (lower(trim(claim->>'skill')) = any(at_work))) then
      raise exception 'invalid_output' using errcode = '23514';
    end if;
  end loop;
  -- At most three drafts a day, counted when saved.
  if (select count(*) from public.helper_drafts where owner_id = t.owner_id
    and created_at >= date_trunc('day', clock_timestamp() at time zone 'UTC') at time zone 'UTC') >= 3 then
    raise exception 'stale_source' using errcode = '40001';
  end if;
  update public.helper_drafts set state = 'stale' where owner_id = t.owner_id and job_id = t.job_id and state = 'ready';
  insert into public.helper_drafts(owner_id, job_id, task_id, analysis_id, profile_version, job_version, draft, claims,
    missing_skills, marker)
    values (t.owner_id, t.job_id, t.id, a.id, t.source_version, job_now, output->>'draft', output->'claims',
      output->'missing_skills', output->>'marker')
    on conflict (owner_id, job_id, profile_version, job_version) do nothing;
  insert into public.helper_receipts(event_id, outcome) values (t.id, 'prepared') on conflict do nothing;
end;
$$;

create or replace function public.enqueue_helper_drafts(batch_size integer default 100)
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
          and d.action = 'draft' and d.source_version = sp.version
          and d.draft_job_version = (select draft_version from public.jobs where id = t.job_id)
          and d.state not in ('cancelled', 'failed')))
    order by used, p.id limit batch_size for update of s loop
    room := 3 - (select count(*) from public.agent_tasks where owner_id = seeker.id
      and action = 'draft' and created_at >= day_start);
    if room <= 0 then continue; end if;
    for job in select t.job_id, j.draft_version from public.agent_tasks t join public.jobs j on j.id = t.job_id
      and j.scout_version = t.source_version
      where t.owner_id = seeker.id and t.action = 'scout' and t.state = 'completed'
        and t.output->'suggested' = 'true'::jsonb and private.draft_still_wanted(seeker.id, t.job_id)
        and not exists (select 1 from public.agent_tasks d where d.owner_id = seeker.id and d.job_id = j.id
          and d.action = 'draft' and d.source_version = seeker.version and d.draft_job_version = j.draft_version
          and d.state not in ('cancelled', 'failed'))
      order by (t.output->>'coverage')::numeric desc, j.published_at desc, j.id limit room loop
      insert into public.domain_events(type, entity_id, user_id) values ('draft_requested', job.job_id, seeker.id)
        returning id into event;
      insert into public.agent_tasks(event_id, owner_id, action, source_version, job_id, draft_job_version)
        values (event, seeker.id, 'draft', seeker.version, job.job_id, job.draft_version) on conflict do nothing;
      get diagnostics n = row_count;
      wrote := wrote + n;
    end loop;
  end loop;
  return wrote;
end;
$$;

create or replace function private.helper_content(actor uuid, at_time timestamptz)
returns jsonb language sql stable set search_path = '' as $$
  select jsonb_build_object('marker', 'Prepared automatically',
    'suggestions', coalesce((select jsonb_agg(to_jsonb(r)) from (
      select i.id as task_id, i.job_id, j.title, private.scout_result(actor, j.id) as reason
      from public.agent_tasks i join public.jobs j on j.id = i.job_id
      where i.owner_id = actor and i.action = 'scout' and i.state = 'completed' and i.source_version = j.scout_version
        and (private.scout_result(actor, j.id)->>'suggested')::boolean
      order by i.job_id, i.id) r), '[]'::jsonb),
    'drafts', coalesce((select jsonb_agg(to_jsonb(r)) from (
      select h.id, h.job_id, j.title from public.helper_drafts h join public.jobs j on j.id = h.job_id
      where h.owner_id = actor and h.state = 'ready' order by h.created_at desc, h.id) r), '[]'::jsonb),
    'steps', coalesce((select jsonb_agg(to_jsonb(r)) from (
      select s.id, s.task, s.due from public.mission_steps s join public.missions m on m.id = s.mission_id
      where m.owner_id = actor and m.status = 'active' and s.status = 'todo'
        and s.due <= (at_time at time zone 'UTC')::date order by s.due, s.id) r), '[]'::jsonb),
    'updates', coalesce((select jsonb_agg(to_jsonb(r)) from (
      select a.id, h.to_status as status, h.changed_at from public.applications a join public.application_status_history h on h.application_id = a.id
      where a.seeker_id = actor and h.changed_at > at_time - interval '1 day' and h.changed_at <= at_time
      order by h.changed_at desc, h.id desc) r), '[]'::jsonb));
$$;

create or replace function public.read_helper_today(actor uuid)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare payload jsonb; advice jsonb;
begin
  perform private.require_seeker(actor);
  if not exists (select 1 from public.user_agent_settings where user_id = actor and job_helper) then
    return jsonb_build_object('marker', 'Prepared automatically', 'suggestions', '[]'::jsonb,
      'drafts', '[]'::jsonb, 'steps', '[]'::jsonb, 'updates', '[]'::jsonb, 'advice', '[]'::jsonb,
      'preferences', jsonb_build_object('ignored_skill_gaps', '[]'::jsonb));
  end if;
  payload := private.helper_content(actor, clock_timestamp());
  with fresh as (
    insert into public.helper_advice_seen(application_id, owner_id)
      select a.id, actor from public.applications a where a.seeker_id = actor and a.status = 'rejected'
        and exists (select 1 from public.application_status_history h where h.application_id = a.id
          and h.to_status = 'rejected' and h.changed_at >= clock_timestamp() - interval '7 days')
      on conflict do nothing returning application_id
  ) select coalesce(jsonb_agg(jsonb_build_object('id', a.id, 'reason', a.rejection_reason)), '[]'::jsonb)
      into advice from fresh join public.applications a on a.id = fresh.application_id and a.seeker_id = actor;
  return payload || jsonb_build_object('advice', advice, 'preferences',
    (select jsonb_build_object('version', version, 'ignored_skill_gaps', ignored_skill_gaps)
      from public.seeker_profiles where user_id = actor));
end;
$$;

create or replace function private.prepare_helper_digest(actor uuid, at_time timestamptz)
returns boolean language plpgsql security definer set search_path = '' as $$
declare cfg public.user_agent_settings; payload jsonb; digest uuid; since_time timestamptz; total integer; covered jsonb;
  digest_day date := (at_time at time zone 'UTC')::date;
  day_start timestamptz := date_trunc('day', at_time at time zone 'UTC') at time zone 'UTC';
begin
  perform 1 from public.profiles where id = actor and role = 'job_seeker' and account_status = 'active' for update;
  if not found then return false; end if;
  select * into cfg from public.user_agent_settings where user_id = actor for update;
  if not found or not cfg.job_helper then return false; end if;
  if exists (select 1 from public.helper_digests where owner_id = actor and day >= digest_day) then return false; end if;
  if at_time < day_start + interval '23 hours' and not (
    exists (select 1 from public.helper_digests where owner_id = actor and day < digest_day - 1)
    and not exists (select 1 from public.helper_digests where owner_id = actor and day >= digest_day - 1)
    or not exists (select 1 from public.helper_digests where owner_id = actor)
      and cfg.updated_at < day_start - interval '1 hour') then return false; end if;
  if cfg.daily_alert_limit = 1 then
    delete from public.notifications where user_id = actor and kind = 'job_helper'
      and created_at >= day_start and created_at < day_start + interval '1 day';
  end if;
  if (select count(*) from public.notifications where user_id = actor and created_at >= day_start
    and created_at < day_start + interval '1 day') >= cfg.daily_alert_limit then return false; end if;
  select coalesce(max(prepared_at), cfg.updated_at) into since_time from public.helper_digests where owner_id = actor;
  payload := private.helper_content(actor, at_time);
  payload := jsonb_set(payload, '{suggestions}', coalesce((select jsonb_agg(item) from
    jsonb_array_elements(payload->'suggestions') item where not exists (
      select 1 from public.helper_digests d where d.owner_id = actor and (
        coalesce(d.content->'covered_tasks', '[]'::jsonb) ? (item->>'task_id') or exists (
          select 1 from jsonb_array_elements(d.content->'suggestions') old
          where old->>'task_id' = item->>'task_id')))), '[]'::jsonb));
  payload := jsonb_set(payload, '{updates}', coalesce((select jsonb_agg(to_jsonb(r)) from (
    select a.id, h.to_status as status, h.changed_at from public.applications a
      join public.application_status_history h on h.application_id = a.id
      where a.seeker_id = actor and h.changed_at > since_time and h.changed_at <= at_time
      order by h.changed_at, h.id) r), '[]'::jsonb));
  select coalesce(jsonb_agg(item->>'task_id'), '[]'::jsonb) into covered
    from jsonb_array_elements(payload->'suggestions') item;
  with items as (
    select e.key, a.value, row_number() over (order by key, ordinal) as n
    from jsonb_each(payload) e cross join lateral jsonb_array_elements(
      case when jsonb_typeof(e.value) = 'array' then e.value else '[]'::jsonb end) with ordinality a(value, ordinal)
  ) select count(*) into total from items;
  with items as (
    select e.key, a.value, row_number() over (order by e.key, a.ordinal) as n
    from jsonb_each(payload) e cross join lateral jsonb_array_elements(
      case when jsonb_typeof(e.value) = 'array' then e.value else '[]'::jsonb end) with ordinality a(value, ordinal)
  ), grouped as (select key, jsonb_agg(value order by n) as value from items where n <= 20 group by key)
  select jsonb_build_object('marker', 'Prepared automatically', 'suggestions', '[]'::jsonb,
    'drafts', '[]'::jsonb, 'steps', '[]'::jsonb, 'updates', '[]'::jsonb)
    || coalesce(jsonb_object_agg(key, value), '{}'::jsonb)
    || jsonb_build_object('more', greatest(total - 20, 0), 'covered_tasks', covered) into payload from grouped;
  insert into public.helper_digests(owner_id, day, prepared_at, content) values (actor, digest_day, at_time, payload)
    on conflict do nothing returning id into digest;
  if not found then return false; end if;
  insert into public.notifications(user_id, kind, title, body, link, duplicate_key, created_at)
    values (actor, 'helper_digest', 'Your summary is ready', 'Prepared automatically. Open Today to see your summary.' || case when total > 20 then ' and ' || (total - 20)::text || ' more' else '' end,
      '/seeker', 'digest:' || digest_day::text, at_time);
  update public.helper_notice_items set state = 'delivered' where owner_id = actor and state = 'pending'
    and task_id in (select (value->>'task_id')::uuid from jsonb_array_elements(payload->'suggestions'));
  insert into public.helper_receipts(event_id, outcome) values (digest, 'prepared');
  if cfg.digest_email and exists (select 1 from auth.users where id = actor and nullif(trim(email), '') is not null) then
    insert into public.helper_digest_mail(digest_id, owner_id) values (digest, actor);
  end if;
  return true;
end;
$$;

create or replace function public.prepare_helper_digests(batch_size integer default 100)
returns integer language plpgsql security definer set search_path = '' as $$
declare recipient record; wrote integer := 0; at_time timestamptz := clock_timestamp();
begin
  if batch_size is null or batch_size not between 1 and 100 then raise exception 'invalid_page' using errcode = '23514'; end if;
  update public.helper_notice_items i set state = 'cancelled' where i.state = 'pending'
    and exists(select 1 from public.agent_tasks t where t.id = i.task_id and t.created_at < at_time - interval '3 days');
  for recipient in select s.user_id from public.user_agent_settings s join public.profiles p on p.id = s.user_id
    where s.job_helper and p.account_status = 'active' and p.role = 'job_seeker'
      and s.daily_alert_limit > (select count(*) from public.notifications n where n.user_id = s.user_id
        and not (s.daily_alert_limit = 1 and n.kind = 'job_helper')
        and n.created_at >= (date_trunc('day', at_time at time zone 'UTC') at time zone 'UTC')
        and n.created_at < (date_trunc('day', at_time at time zone 'UTC') at time zone 'UTC') + interval '1 day')
      and not exists (select 1 from public.helper_digests d where d.owner_id = s.user_id
        and d.day >= (at_time at time zone 'UTC')::date)
      and ((at_time at time zone 'UTC')::time >= time '23:00'
        or exists (select 1 from public.helper_digests d where d.owner_id = s.user_id)
          and not exists (select 1 from public.helper_digests d where d.owner_id = s.user_id
            and d.day >= (at_time at time zone 'UTC')::date - 1)
        or not exists (select 1 from public.helper_digests d where d.owner_id = s.user_id)
          and s.updated_at < (date_trunc('day', at_time at time zone 'UTC') at time zone 'UTC') - interval '1 hour')
    order by s.user_id limit batch_size loop
    if private.prepare_helper_digest(recipient.user_id, at_time) then wrote := wrote + 1; end if;
  end loop;
  return wrote;
end;
$$;

create or replace function public.publish_helper_notice(actor uuid, tick uuid)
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
  update public.helper_notice_items i set state = 'cancelled'
    where i.owner_id = actor and i.state = 'pending' and exists
      (select 1 from public.agent_tasks t where t.id = i.task_id and t.created_at < clock_timestamp() - interval '3 days');
  if exists (select 1 from public.helper_notice_batches where owner_id = actor and tick_id = tick) then return false; end if;
  if (select count(*) from public.notifications where user_id = actor and created_at >= day_start
    and created_at < day_start + interval '1 day') >= greatest(cfg.daily_alert_limit - case when exists (select 1 from public.helper_digests
      where owner_id = actor and day = today) then 0 when cfg.daily_alert_limit >= 2 then 1 else 0 end, 0) then return false; end if;
  for item in select i.*, j.title, j.scout_version, j.status from public.helper_notice_items i
    join public.jobs j on j.id = i.job_id where i.owner_id = actor and i.state = 'pending'
    order by i.job_id, i.task_id limit 100 for update of i for share of j loop
    reason := private.scout_result(actor, item.job_id);
    if item.source_version <> item.scout_version or reason->'suggested' <> 'true'::jsonb then
      update public.helper_notice_items set state = 'cancelled' where task_id = item.task_id;
      continue;
    end if;
    ids := array_append(ids, item.task_id);
    if cardinality(lines) < 5 then
    lines := array_append(lines, item.title || ': shared required skills: ' ||
      (select string_agg(value, ', ' order by value) from jsonb_array_elements_text(reason->'shared_skills')) ||
      '; missing required skills: ' || coalesce((select string_agg(value, ', ' order by value)
        from jsonb_array_elements_text(reason->'missing_skills')), 'none') || '; coverage ' || (reason->>'coverage') || '%.');
    end if;
  end loop;
  if cardinality(ids) = 0 then return false; end if;
  if cardinality(ids) > 5 then
    lines := array_append(lines, 'and ' || (cardinality(ids) - 5)::text || ' more: /seeker/jobs');
  end if;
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

create or replace function private.claim_helper_digest_mail(digest uuid, at_time timestamptz)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare recipient uuid; address text;
begin
  select owner_id into recipient from public.helper_digest_mail where digest_id = digest;
  perform 1 from public.profiles where id = recipient for update;
  perform 1 from public.user_agent_settings where user_id = recipient for update;
  select u.email into address from public.profiles p join public.user_agent_settings s on s.user_id = p.id
    join auth.users u on u.id = p.id where p.id = recipient and p.account_status = 'active'
      and p.role = 'job_seeker' and s.job_helper and s.digest_email and nullif(trim(u.email), '') is not null;
  if not found then
    update public.helper_digest_mail set state = 'cancelled' where digest_id = digest and state = 'queued';
    return null;
  end if;
  if (at_time at time zone 'UTC')::time >= time '15:00' and (at_time at time zone 'UTC')::time < time '23:00' then return null; end if;
  update public.helper_digest_mail set state = 'unknown', claimed_at = at_time where digest_id = digest and state = 'queued';
  if not found then return null; end if;
  return jsonb_build_object('digest_id', digest, 'address', address);
end;
$$;

create or replace function public.helper_oversight(actor uuid)
returns jsonb language plpgsql security definer set search_path = '' as $$
begin
  perform private.require_actor(actor, 'admin');
  return jsonb_build_object('queued', (select coalesce(jsonb_object_agg(action, n), '{}'::jsonb) from
    (select action, count(*) n from public.agent_tasks where state in ('pending', 'running') group by action) q),
    'failed', (select count(*) from public.agent_tasks where state = 'failed' and finished_at >= clock_timestamp() - interval '1 day'),
    'drafts', (select count(*) from public.helper_drafts where created_at >= clock_timestamp() - interval '1 day'),
    'unknown_digest_mail', (select count(*) from public.helper_digest_mail where state = 'unknown'
      and claimed_at < clock_timestamp() - interval '1 hour'),
    'digests', (select count(*) from public.helper_digests where prepared_at >= clock_timestamp() - interval '1 day'));
end;
$$;

create or replace function public.save_recruitment_run(actor uuid, run uuid, expected_version integer,
  new_status public.run_status, new_context jsonb, new_reply text, new_receipt jsonb,
  checkpoint jsonb, calls integer)
returns integer language plpgsql security definer set search_path = '' as $$
declare r public.agent_runs; company uuid; consent integer;
begin
  select * into r from public.agent_runs where id = run and owner_id = actor
    and agent = 'recruitment' for update;
  if not found then raise exception 'run_not_owned' using errcode = '42501'; end if;
  select j.company_id into company from public.applications a join public.jobs j on j.id = a.job_id
    where a.id = r.application_id and a.status not in ('withdrawn', 'hired', 'rejected') for share of a, j;
  perform private.require_recruiter(actor, company);
  if r.context->'ctx' ? 'auto_report_version' or new_context->'ctx' ? 'auto_report_version' then
    consent := (coalesce(r.context->'ctx'->>'auto_report_version', new_context->'ctx'->>'auto_report_version'))::integer;
    perform 1 from public.profiles where id = actor and role = 'recruiter' and account_status = 'active' for share;
    if not found then raise exception 'stale_source' using errcode = '40001'; end if;
    perform 1 from public.company_members where company_id = company and user_id = actor for share;
    if not found then raise exception 'stale_source' using errcode = '40001'; end if;
    perform 1 from public.companies where id = company and auto_reports_by = actor
      and auto_reports_version = consent for share;
    if not found or new_context->'ctx'->>'auto_report_version' is distinct from consent::text then
      raise exception 'stale_source' using errcode = '40001';
    end if;
    if new_context->'ctx' ? 'report' and new_status <> 'done' then
      raise exception 'invalid_run_state' using errcode = '23514';
    end if;
  end if;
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

create or replace function private.stale_job_drafts()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if new.status <> 'published' or new.draft_version is distinct from old.draft_version
    or (new.title, new.description, new.required_skills) is distinct from (old.title, old.description, old.required_skills) then
    update public.helper_drafts set state = 'stale' where job_id = new.id and state = 'ready';
  end if;
  return new;
end;
$$;

create or replace function private.draft_still_wanted(owner uuid, job uuid)
returns boolean language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.jobs j join public.agent_tasks s on s.job_id = j.id
      and s.owner_id = owner and s.action = 'scout' and s.state = 'completed'
      and s.source_version = j.scout_version and s.output->'suggested' = 'true'::jsonb
    where j.id = job and j.status = 'published'
      and private.scout_result(owner, job)->'suggested' = 'true'::jsonb
      and (j.application_deadline is null or j.application_deadline >= current_date))
    and not exists (select 1 from public.applications a where a.job_id = job and a.seeker_id = owner)
    and exists (select 1 from public.user_agent_settings c join public.profiles p on p.id = c.user_id
      where c.user_id = owner and c.job_helper and c.helper_drafts and p.role = 'job_seeker' and p.account_status = 'active');
$$;

create function public.pending_helper_notice_owners(batch_size integer default 100)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare result jsonb;
  day_start timestamptz := date_trunc('day',clock_timestamp() at time zone 'UTC') at time zone 'UTC';
begin
  if batch_size is null or batch_size not between 1 and 100 then
    raise exception 'invalid_page' using errcode = '23514';
  end if;
  select coalesce(jsonb_agg(to_jsonb(r)), '[]'::jsonb) into result from (
    select s.user_id as owner_id from public.user_agent_settings s join public.profiles p on p.id = s.user_id
    where s.job_helper and p.role = 'job_seeker' and p.account_status = 'active'
      and exists(select 1 from public.helper_notice_items i where i.owner_id = s.user_id and i.state = 'pending')
      and (select count(*) from public.notifications n where n.user_id = s.user_id
        and n.created_at >= day_start and n.created_at < day_start + interval '1 day') <
        greatest(s.daily_alert_limit - case when s.daily_alert_limit >= 2 and not exists (
          select 1 from public.helper_digests d where d.owner_id = s.user_id and d.day = (day_start at time zone 'UTC')::date)
          then 1 else 0 end,0)
    order by s.user_id limit batch_size
  ) r;
  return result;
end;
$$;
revoke all on function public.pending_helper_notice_owners(integer) from public, anon, authenticated;
grant execute on function public.pending_helper_notice_owners(integer) to service_role;
