-- Add helper digest tables, digest preparation and email claiming functions.
-- Add today view, preference edits and helper oversight reads.
-- Apply after 20261112090000_helper_preparation.sql.
alter table public.seeker_profiles add column ignored_skill_gaps text[] not null default '{}';
create table public.helper_digests (
  id uuid primary key default gen_random_uuid(),
  owner_id uuid not null references public.profiles(id) on delete cascade,
  day date not null,
  prepared_at timestamptz not null default clock_timestamp(),
  content jsonb not null,
  unique(owner_id, day)
);
create table public.helper_digest_mail (
  digest_id uuid primary key references public.helper_digests(id) on delete cascade,
  owner_id uuid not null references public.profiles(id) on delete cascade,
  state text not null default 'queued' check (state in ('queued', 'unknown', 'sent', 'cancelled'))
);
create table public.helper_advice_seen (
  application_id uuid primary key references public.applications(id) on delete cascade,
  owner_id uuid not null references public.profiles(id) on delete cascade
);
create table public.helper_preference_edits (
  id uuid primary key default gen_random_uuid(),
  owner_id uuid not null references public.profiles(id) on delete cascade,
  before_value text[] not null,
  after_value text[] not null,
  saved_version integer not null,
  undone boolean not null default false
);
alter table public.helper_digests enable row level security;
alter table public.helper_digest_mail enable row level security;
alter table public.helper_advice_seen enable row level security;
alter table public.helper_preference_edits enable row level security;
revoke all on public.helper_digests, public.helper_digest_mail, public.helper_advice_seen,
  public.helper_preference_edits from public, anon, authenticated;
grant all on public.helper_digests, public.helper_digest_mail, public.helper_advice_seen,
  public.helper_preference_edits to service_role;

create or replace function private.bump_profile_version()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if (new.headline, new.summary, new.skills, new.education, new.experience, new.years_experience, new.preferred_locations, new.ignored_skill_gaps)
    is distinct from (old.headline, old.summary, old.skills, old.education, old.experience, old.years_experience, old.preferred_locations, old.ignored_skill_gaps) then
    new.version := old.version + 1;
    update public.helper_drafts set state = 'stale' where owner_id = new.user_id and state = 'ready';
  end if;
  return new;
end;
$$;

create function private.helper_content(actor uuid, at_time timestamptz)
returns jsonb language sql stable set search_path = '' as $$
  select jsonb_build_object('marker', 'Prepared automatically',
    'suggestions', coalesce((select jsonb_agg(to_jsonb(r)) from (
      select i.task_id, i.job_id, j.title, private.scout_result(actor, j.id) as reason
      from public.helper_notice_items i join public.jobs j on j.id = i.job_id
      where i.owner_id = actor and i.state = 'pending' and i.source_version = j.scout_version
        and (private.scout_result(actor, j.id)->>'suggested')::boolean
      order by i.job_id, i.task_id limit 100) r), '[]'::jsonb),
    'drafts', coalesce((select jsonb_agg(to_jsonb(r)) from (
      select h.id, h.job_id, j.title from public.helper_drafts h join public.jobs j on j.id = h.job_id
      where h.owner_id = actor and h.state = 'ready' order by h.created_at desc, h.id limit 20) r), '[]'::jsonb),
    'steps', coalesce((select jsonb_agg(to_jsonb(r)) from (
      select s.id, s.task, s.due from public.mission_steps s join public.missions m on m.id = s.mission_id
      where m.owner_id = actor and m.status = 'active' and s.status = 'todo'
        and s.due <= (at_time at time zone 'UTC')::date order by s.due, s.id limit 20) r), '[]'::jsonb),
    'updates', coalesce((select jsonb_agg(to_jsonb(r)) from (
      select a.id, h.to_status as status, h.changed_at from public.applications a join public.application_status_history h on h.application_id = a.id
      where a.seeker_id = actor and h.changed_at > at_time - interval '1 day' and h.changed_at <= at_time
      order by h.changed_at desc, h.id desc limit 20) r), '[]'::jsonb));
$$;

create function private.prepare_helper_digest(actor uuid, at_time timestamptz)
returns boolean language plpgsql security definer set search_path = '' as $$
declare cfg public.user_agent_settings; payload jsonb; digest uuid;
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
  if (select count(*) from public.notifications where user_id = actor and created_at >= day_start
    and created_at < day_start + interval '1 day') >= cfg.daily_alert_limit then return false; end if;
  update public.helper_notice_items i set state = 'cancelled' where i.owner_id = actor and i.state = 'pending'
    and exists (select 1 from public.agent_tasks t where t.id = i.task_id and t.created_at < at_time - interval '3 days');
  payload := private.helper_content(actor, at_time);
  insert into public.helper_digests(owner_id, day, prepared_at, content) values (actor, digest_day, at_time, payload)
    on conflict do nothing returning id into digest;
  if not found then return false; end if;
  insert into public.notifications(user_id, kind, title, body, link, duplicate_key, created_at)
    values (actor, 'helper_digest', 'Your summary is ready', 'Prepared automatically. Open Today to see your summary.',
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

create function public.prepare_helper_digests(batch_size integer default 100)
returns integer language plpgsql security definer set search_path = '' as $$
declare recipient record; wrote integer := 0; at_time timestamptz := clock_timestamp();
begin
  if batch_size is null or batch_size not between 1 and 100 then raise exception 'invalid_page' using errcode = '23514'; end if;
  update public.helper_notice_items i set state = 'cancelled' where i.state = 'pending'
    and exists (select 1 from public.agent_tasks t where t.id = i.task_id and t.created_at < at_time - interval '3 days');
  for recipient in select s.user_id from public.user_agent_settings s join public.profiles p on p.id = s.user_id
    where s.job_helper and p.account_status = 'active' and p.role = 'job_seeker'
      and s.daily_alert_limit > (select count(*) from public.notifications n where n.user_id = s.user_id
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

create function private.claim_helper_digest_mail(digest uuid, at_time timestamptz)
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
  update public.helper_digest_mail set state = 'unknown' where digest_id = digest and state = 'queued';
  if not found then return null; end if;
  return jsonb_build_object('digest_id', digest, 'address', address);
end;
$$;

create function public.claim_helper_digest_mail(digest uuid)
returns jsonb language sql security definer set search_path = '' as $$
  select private.claim_helper_digest_mail(digest, clock_timestamp());
$$;

create function public.finish_helper_digest_mail(digest uuid)
returns boolean language plpgsql security definer set search_path = '' as $$
begin
  update public.helper_digest_mail set state = 'sent' where digest_id = digest and state = 'unknown';
  return found;
end;
$$;

create function public.read_helper_today(actor uuid)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare payload jsonb; advice jsonb;
begin
  perform private.require_seeker(actor);
  select content into payload from public.helper_digests where owner_id = actor order by day desc limit 1;
  payload := coalesce(payload, private.helper_content(actor, clock_timestamp()));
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

create function public.edit_helper_preference(actor uuid, skill text, expected_version integer, confirmed boolean)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare p public.seeker_profiles; edit uuid; updated public.seeker_profiles;
begin
  perform private.require_seeker(actor);
  if confirmed is distinct from true or skill is null or length(trim(skill)) not between 1 and 100 then
    raise exception 'confirmation_required' using errcode = '23514';
  end if;
  select * into p from public.seeker_profiles where user_id = actor for update;
  if p.version is distinct from expected_version then raise exception 'stale_profile' using errcode = '40001'; end if;
  update public.seeker_profiles set ignored_skill_gaps = array(select distinct value from
    unnest(p.ignored_skill_gaps || array[lower(trim(skill))]) value order by value), version = version + 1
    where user_id = actor returning * into updated;
  insert into public.helper_preference_edits(owner_id, before_value, after_value, saved_version)
    values (actor, p.ignored_skill_gaps, updated.ignored_skill_gaps, updated.version) returning id into edit;
  return jsonb_build_object('id', edit, 'version', updated.version, 'ignored_skill_gaps', updated.ignored_skill_gaps);
end;
$$;

create function public.undo_helper_preference(actor uuid, edit uuid)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare p public.seeker_profiles; e public.helper_preference_edits;
begin
  perform private.require_seeker(actor);
  select * into p from public.seeker_profiles where user_id = actor for update;
  select * into e from public.helper_preference_edits where id = edit and owner_id = actor and not undone for update;
  if not found then raise exception 'edit_missing' using errcode = '42501'; end if;
  if p.version is distinct from e.saved_version then raise exception 'stale_profile' using errcode = '40001'; end if;
  update public.seeker_profiles set ignored_skill_gaps = e.before_value, version = version + 1
    where user_id = actor returning * into p;
  update public.helper_preference_edits set undone = true where id = edit and owner_id = actor;
  return jsonb_build_object('version', p.version, 'ignored_skill_gaps', p.ignored_skill_gaps);
end;
$$;

create function public.prepare_helper_nudges()
returns integer language plpgsql security definer set search_path = '' as $$
declare a record; wrote integer := 0; n integer; at_time timestamptz := clock_timestamp();
  day_start timestamptz := date_trunc('day', clock_timestamp() at time zone 'UTC') at time zone 'UTC';
begin
  for a in select ap.id, ap.seeker_id, coalesce((select max(h.changed_at) from public.application_status_history h
      where h.application_id = ap.id), ap.applied_at) as changed_at,
      coalesce((select max(h.id) from public.application_status_history h where h.application_id = ap.id), 0) as source_version
    from public.applications ap join public.profiles p on p.id = ap.seeker_id
    join public.user_agent_settings s on s.user_id = p.id
    where p.role = 'job_seeker' and p.account_status = 'active' and s.job_helper
      and s.daily_alert_limit > (select count(*) from public.notifications n where n.user_id = s.user_id
        and n.created_at >= day_start and n.created_at < day_start + interval '1 day')
      and ap.status not in ('withdrawn', 'hired', 'rejected')
      and coalesce((select max(h.changed_at) from public.application_status_history h where h.application_id = ap.id),
        ap.applied_at) <= at_time - interval '14 days'
      and not exists (select 1 from public.notifications n where n.user_id = ap.seeker_id
        and n.duplicate_key = 'nudge:' || ap.id::text || ':' || coalesce((select max(h.id) from public.application_status_history h
          where h.application_id = ap.id), 0)::text)
    order by ap.id limit 100 for update of p, s for share of ap loop
    if (select count(*) from public.notifications where user_id = a.seeker_id and created_at >= day_start
      and created_at < day_start + interval '1 day') >=
      (select daily_alert_limit from public.user_agent_settings where user_id = a.seeker_id) then continue; end if;
    insert into public.notifications(user_id, kind, title, body, link, duplicate_key)
      values (a.seeker_id, 'helper_nudge', 'A gentle check-in',
        'There has been no update on this application for a while. You can review it whenever you feel ready.',
        '/seeker/applications', 'nudge:' || a.id::text || ':' || a.source_version::text) on conflict do nothing;
    get diagnostics n = row_count;
    wrote := wrote + n;
  end loop;
  return wrote;
end;
$$;

create function public.helper_oversight(actor uuid)
returns jsonb language plpgsql security definer set search_path = '' as $$
begin
  perform private.require_actor(actor, 'admin');
  return jsonb_build_object('queued', (select coalesce(jsonb_object_agg(action, n), '{}'::jsonb) from
    (select action, count(*) n from public.agent_tasks where state in ('pending', 'running') group by action) q),
    'failed', (select count(*) from public.agent_tasks where state = 'failed' and finished_at >= clock_timestamp() - interval '1 day'),
    'drafts', (select count(*) from public.helper_drafts where created_at >= clock_timestamp() - interval '1 day'),
    'digests', (select count(*) from public.helper_digests where prepared_at >= clock_timestamp() - interval '1 day'));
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
  if not helper or not digest_email then
    update public.helper_digest_mail set state = 'cancelled' where owner_id = actor and state = 'queued';
  end if;
  return r;
end;
$$;

create or replace function public.apply_admin_rule(rule uuid, expected_version integer, source uuid, source_version integer, duty text)
returns boolean language plpgsql security definer set search_path = '' as $$
declare r public.admin_standing_rules; wrote integer;
begin
  select * into r from public.admin_standing_rules where id = rule for update;
  if not found or r.version is distinct from expected_version or not r.enabled
    or r.expires_at is null or r.expires_at <= clock_timestamp() or r.scope is distinct from duty
    or not ('create_incident' = any(r.allowed_action_ids)) then return false; end if;
  perform 1 from public.profiles where id = r.approved_by and role = 'admin' and account_status = 'active' for share;
  if not found then return false; end if;
  if duty in ('failed', 'stuck', 'approval') then
    perform 1 from public.agent_runs where id = source and version = apply_admin_rule.source_version
      and ((duty = 'failed' and status = 'failed') or
        (duty = 'stuck' and status = 'running' and updated_at < clock_timestamp() - interval '10 minutes') or
        (duty = 'approval' and status = 'paused_for_approval' and updated_at < clock_timestamp() - interval '1 day')) for share;
  elsif duty = 'prep_late' then
    perform 1 from public.agent_tasks where id = source and attempts = apply_admin_rule.source_version
      and state in ('pending', 'running') and next_at < clock_timestamp() - interval '45 minutes' for share;
  else return false;
  end if;
  if not found or r.expires_at <= clock_timestamp() then return false; end if;
  insert into public.admin_audit_events(rule_id, rule_version, target_id, source_version, event)
    values (rule, r.version, source, apply_admin_rule.source_version, 'rule_used') on conflict do nothing;
  get diagnostics wrote = row_count;
  return wrote = 1;
end;
$$;

revoke all on function private.helper_content(uuid, timestamptz), private.prepare_helper_digest(uuid, timestamptz),
  private.claim_helper_digest_mail(uuid, timestamptz) from public, anon, authenticated;
revoke all on function public.prepare_helper_digests(integer), public.claim_helper_digest_mail(uuid),
  public.finish_helper_digest_mail(uuid), public.read_helper_today(uuid), public.edit_helper_preference(uuid, text, integer, boolean),
  public.undo_helper_preference(uuid, uuid), public.prepare_helper_nudges(), public.helper_oversight(uuid) from public, anon, authenticated;
grant execute on function public.prepare_helper_digests(integer), public.claim_helper_digest_mail(uuid),
  public.finish_helper_digest_mail(uuid), public.read_helper_today(uuid), public.edit_helper_preference(uuid, text, integer, boolean),
  public.undo_helper_preference(uuid, uuid), public.prepare_helper_nudges(), public.helper_oversight(uuid) to service_role;
