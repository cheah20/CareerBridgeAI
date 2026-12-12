-- Admin accounts and the super-admin boundary. The backend verifies the caller
-- before these functions run; the checks here also stop a plain admin when a
-- function is reached with the service key by mistake.

create function public.list_admin_accounts(actor uuid, page_size integer default 50, page_offset integer default 0)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare result jsonb;
begin
  perform private.require_super_actor(actor);
  if page_size is null or page_size not between 1 and 100 or page_offset is null
     or page_offset not between 0 and 10000 then
    raise exception 'invalid_page' using errcode = '23514';
  end if;
  select coalesce(jsonb_agg(to_jsonb(p)), '[]') into result from
    (select id, full_name, email, notification_email, is_super_admin, admin_state,
       account_status, temp_password_expires_at, created_at
     from public.profiles where role = 'admin'
     order by created_at, id limit page_size offset page_offset) p;
  return result;
end;
$$;

create function public.provision_admin(actor uuid, target uuid, full_name text,
  notification_email text, expires_at timestamptz)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare p public.profiles;
begin
  perform private.require_super_actor(actor);
  if target = actor then raise exception 'self_change_refused' using errcode = '23514'; end if;
  if full_name is null or length(btrim(full_name)) not between 1 and 160 then
    raise exception 'invalid_admin' using errcode = '23514';
  end if;
  if notification_email is null or length(btrim(notification_email)) > 254
    or btrim(notification_email) !~ '^[^@[:space:]]+@[^@[:space:]]+\.[^@[:space:]]+$' then
    raise exception 'invalid_admin' using errcode = '23514';
  end if;
  if expires_at is null or expires_at <= clock_timestamp()
    or expires_at > clock_timestamp() + interval '30 days' then
    raise exception 'invalid_admin' using errcode = '23514';
  end if;
  select * into p from public.profiles where id = target for update;
  if not found then raise exception 'user_missing' using errcode = '42501'; end if;
  if p.role = 'admin' then raise exception 'already_admin' using errcode = '23514'; end if;
  if p.account_status <> 'active' then raise exception 'user_missing' using errcode = '42501'; end if;
  update public.profiles set role = 'admin', is_super_admin = false, admin_state = 'pending',
    temp_password_expires_at = expires_at,
    notification_email = btrim(provision_admin.notification_email),
    full_name = btrim(provision_admin.full_name), admin_created_by = actor
    where id = target returning * into p;
  insert into public.admin_audit_events(actor_id, target_id, event, note)
    values (actor, target, 'admin_created', 'temporary password issued');
  return jsonb_build_object('id', target, 'admin_state', 'pending', 'expires_at', expires_at);
end;
$$;

create function public.reset_admin_account(actor uuid, target uuid, action text, expires_at timestamptz)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare p public.profiles;
begin
  perform private.require_super_actor(actor);
  if action not in ('reset', 'unlock') then raise exception 'invalid_admin' using errcode = '23514'; end if;
  if expires_at is null or expires_at <= clock_timestamp()
    or expires_at > clock_timestamp() + interval '30 days' then
    raise exception 'invalid_admin' using errcode = '23514';
  end if;
  if target = actor then raise exception 'self_reset_refused' using errcode = '23514'; end if;
  select * into p from public.profiles where id = target for update;
  if not found or p.role <> 'admin' then raise exception 'user_missing' using errcode = '42501'; end if;
  if action = 'unlock' and p.admin_state <> 'locked' then
    raise exception 'not_locked' using errcode = '23514';
  end if;
  update public.profiles set account_status = 'active', admin_state = 'pending',
    temp_password_expires_at = expires_at where id = target returning * into p;
  insert into public.admin_audit_events(actor_id, target_id, event, note)
    values (actor, target, case action when 'unlock' then 'admin_unlocked' else 'admin_reset' end,
      'temporary password issued');
  return jsonb_build_object('id', target, 'admin_state', 'pending', 'expires_at', expires_at);
end;
$$;

create function public.complete_admin_onboarding(actor uuid, full_name text, notification_email text)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare p public.profiles;
begin
  select * into p from public.profiles where id = actor for update;
  if not found or p.role <> 'admin' or p.account_status <> 'active' then
    raise exception 'actor_refused' using errcode = '42501';
  end if;
  if p.admin_state <> 'pending' then raise exception 'already_onboarded' using errcode = '23514'; end if;
  if p.temp_password_expires_at is null or p.temp_password_expires_at <= clock_timestamp() then
    update public.profiles set account_status = 'locked', admin_state = 'locked' where id = actor;
    insert into public.admin_audit_events(target_id, event) values (actor, 'admin_locked');
    return jsonb_build_object('locked', true, 'error', 'onboarding_expired');
  end if;
  if full_name is null or length(btrim(full_name)) not between 1 and 160 then
    raise exception 'invalid_admin' using errcode = '23514';
  end if;
  if notification_email is null or length(btrim(notification_email)) > 254
    or btrim(notification_email) !~ '^[^@[:space:]]+@[^@[:space:]]+\.[^@[:space:]]+$' then
    raise exception 'invalid_admin' using errcode = '23514';
  end if;
  update public.profiles set full_name = btrim(complete_admin_onboarding.full_name),
    notification_email = btrim(complete_admin_onboarding.notification_email),
    admin_state = 'active', temp_password_expires_at = null
    where id = actor returning * into p;
  insert into public.admin_audit_events(actor_id, target_id, event) values (actor, actor, 'admin_onboarded');
  return jsonb_build_object('id', actor, 'admin_state', 'active');
end;
$$;

-- Return after locking; raising here would roll the lock back.
create function public.expire_admin_account(actor uuid)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare p public.profiles;
begin
  select * into p from public.profiles where id = actor for update;
  if not found or p.role <> 'admin' or p.account_status <> 'active'
    or p.admin_state <> 'pending' then return jsonb_build_object('locked', false); end if;
  if p.temp_password_expires_at is null or p.temp_password_expires_at > clock_timestamp() then
    return jsonb_build_object('locked', false);
  end if;
  update public.profiles set account_status = 'locked', admin_state = 'locked' where id = actor;
  insert into public.admin_audit_events(target_id, event) values (actor, 'admin_locked');
  return jsonb_build_object('locked', true);
end;
$$;

create or replace function public.admin_change_user(actor uuid, target uuid, action text, new_role public.user_role default null)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare p public.profiles; a public.profiles; others integer;
begin
  perform private.require_actor(actor, 'admin');
  perform pg_advisory_xact_lock(hashtextextended('super_admin', 0));
  select * into a from public.profiles where id = actor for update;
  select * into p from public.profiles where id = target for update;
  if not found then raise exception 'user_missing' using errcode = '42501'; end if;
  if target = actor then raise exception 'self_change_refused' using errcode = '23514'; end if;
  if p.role = 'admin' and not a.is_super_admin then
    raise exception 'admin_required' using errcode = '42501';
  end if;
  if action = 'disable' then
    if p.role = 'admin' and p.is_super_admin then
      select count(*) into others from public.profiles
        where role = 'admin' and account_status = 'active' and is_super_admin
          and deletion_requested_at is null and id <> target;
      if others = 0 then raise exception 'last_super_admin' using errcode = '23514'; end if;
    end if;
    update public.profiles set account_status = 'disabled' where id = target;
  elsif action = 'enable' and p.deletion_requested_at is null then
    if p.role = 'admin' and p.admin_state <> 'active' then
      raise exception 'admin_reset_required' using errcode = '23514';
    end if;
    update public.profiles set account_status = 'active' where id = target;
  elsif action = 'role' and new_role is not null then
    if not a.is_super_admin then raise exception 'admin_required' using errcode = '42501'; end if;
    if new_role = 'admin' then raise exception 'invalid_user_change' using errcode = '23514'; end if;
    if p.role = 'admin' and p.is_super_admin then
      select count(*) into others from public.profiles
        where role = 'admin' and account_status = 'active' and is_super_admin
          and deletion_requested_at is null and id <> target;
      if others = 0 then raise exception 'last_super_admin' using errcode = '23514'; end if;
    end if;
    update public.profiles set role = new_role, is_super_admin = false, admin_state = 'active',
      temp_password_expires_at = null where id = target;
    if new_role = 'job_seeker' then
      insert into public.seeker_profiles(user_id) values (target) on conflict do nothing;
    end if;
  else raise exception 'invalid_user_change' using errcode = '23514';
  end if;
  insert into public.admin_audit_events(actor_id, target_id, event)
    values (actor, target, case action when 'disable' then 'user_disabled' when 'enable' then 'user_enabled' else 'role_changed' end);
  return jsonb_build_object('id', target, 'saved', true);
end;
$$;

create or replace function public.request_account_deletion(actor uuid, cancel boolean)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare p public.profiles; others integer;
begin
  perform private.require_active_account(actor);
  perform pg_advisory_xact_lock(hashtextextended('super_admin', 0));
  select * into p from public.profiles where id = actor for update;
  if not cancel and p.is_super_admin then
    select count(*) into others from public.profiles
      where role = 'admin' and account_status = 'active' and is_super_admin
        and deletion_requested_at is null and id <> actor;
    if others = 0 then raise exception 'last_super_admin' using errcode = '23514'; end if;
  end if;
  if cancel and p.deletion_requested_at is not null and p.deletion_requested_at + interval '30 days' <= clock_timestamp() then
    raise exception 'grace_elapsed' using errcode = '23514';
  end if;
  update public.profiles set deletion_requested_at = case when cancel then null else coalesce(p.deletion_requested_at, clock_timestamp()) end
    where id = actor returning * into p;
  insert into public.admin_audit_events(actor_id, target_id, event)
    values (actor, actor, case when cancel then 'deletion_cancelled' else 'deletion_requested' end);
  return jsonb_build_object('requested_at', p.deletion_requested_at,
    'disable_after', p.deletion_requested_at + interval '30 days', 'stored_data_deleted', false);
end;
$$;

create or replace function public.search_admin_users(
  actor uuid, page_size integer, page_offset integer, query text, selected_role text
)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare is_super boolean;
begin
  perform private.require_actor(actor, 'admin');
  select is_super_admin into is_super from public.profiles where id = actor;
  if page_size is null or page_size not between 1 and 100 or page_offset is null or page_offset < 0
     or length(query) > 160 then
    raise exception 'invalid_page' using errcode = '23514';
  end if;
  return (
    select coalesce(jsonb_agg(to_jsonb(p) order by p.created_at, p.id), '[]'::jsonb)
    from (
      select id, full_name, role, account_status, deletion_requested_at, is_super_admin,
        admin_state, created_at
      from public.profiles
      where (is_super or role <> 'admin')
        and (coalesce(btrim(query), '') = '' or strpos(lower(full_name), lower(btrim(query))) > 0)
        and (selected_role is null or role = selected_role::public.user_role)
      order by created_at, id
      limit page_size offset page_offset
    ) p
  );
end;
$$;

create or replace function public.admin_read(actor uuid, view_name text, page_size integer default 50, page_offset integer default 0)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare result jsonb; is_super boolean;
begin
  perform private.require_actor(actor, 'admin');
  select is_super_admin into is_super from public.profiles where id = actor;
  if page_size is null or page_size not between 1 and 100 or page_offset is null or page_offset not between 0 and 10000 then
    raise exception 'invalid_page' using errcode = '23514';
  end if;
  if view_name = 'users' then
    select coalesce(jsonb_agg(to_jsonb(p)), '[]') into result from
      (select id, full_name, role, account_status, deletion_requested_at, is_super_admin, admin_state, created_at
        from public.profiles where (is_super or role <> 'admin')
        order by created_at, id limit page_size offset page_offset) p;
  elsif view_name = 'deletions' then
    select coalesce(jsonb_agg(to_jsonb(p)), '[]') into result from
      (select id, full_name, account_status, deletion_requested_at, deletion_requested_at + interval '30 days' as disable_after
        from public.profiles where deletion_requested_at is not null and (is_super or role <> 'admin')
        order by deletion_requested_at, id limit page_size offset page_offset) p;
  elsif view_name = 'bugs' then
    select coalesce(jsonb_agg(to_jsonb(p)), '[]') into result from
      (select b.id, b.subject, b.description, b.status, b.severity, b.created_at, p.role as reporter_role
       from public.bug_reports b left join public.profiles p on p.id = b.owner_id
       order by b.created_at, b.id limit page_size offset page_offset) p;
  elsif view_name = 'rules' then
    if not is_super then raise exception 'admin_required' using errcode = '42501'; end if;
    select coalesce(jsonb_agg(to_jsonb(p)), '[]') into result from
      (select * from public.admin_standing_rules order by id limit page_size offset page_offset) p;
  elsif view_name = 'audit' then
    if not is_super then raise exception 'admin_required' using errcode = '42501'; end if;
    select coalesce(jsonb_agg(to_jsonb(p)), '[]') into result from
      (select * from public.admin_audit_events order by created_at desc, id limit page_size offset page_offset) p;
  elsif view_name = 'reviews' then
    select jsonb_build_object('companies', (select coalesce(jsonb_agg(to_jsonb(p)), '[]') from
      (select id, name as company_name, verification_status, created_at from public.companies where verification_status in ('pending', 're_review')
        order by created_at, id limit page_size offset page_offset) p),
      'jobs', (select coalesce(jsonb_agg(to_jsonb(p)), '[]') from
      (select j.id, j.company_id, j.title as job_title, coalesce(c.name, 'Company unavailable') as company_name, j.status, j.created_at from public.jobs j left join public.companies c on c.id = j.company_id where j.status = 'pending_review'
        order by j.created_at, j.id limit page_size offset page_offset) p),
      'incidents', case when is_super then (select coalesce(jsonb_agg(to_jsonb(p)), '[]') from
      (select id, rule_id, rule_version, target_id, source_version, created_at from public.admin_audit_events
        where event = 'rule_used' order by created_at, id limit page_size offset page_offset) p)
      else '[]'::jsonb end) into result;
  elsif view_name = 'stats' then
    select jsonb_build_object(
      'users', count(*),
      'active_users', count(*) filter (where account_status = 'active'),
      'job_seekers', count(*) filter (where role = 'job_seeker'),
      'recruiters', count(*) filter (where role = 'recruiter'),
      'admins', count(*) filter (where role = 'admin'),
      'pending_companies', (select count(*) from public.companies where verification_status in ('pending', 're_review')),
      'pending_jobs', (select count(*) from public.jobs where status = 'pending_review'),
      'applications', (select count(*) from public.applications),
      'applications_by_status', (select jsonb_object_agg(s.status, coalesce(a.total, 0))
        from unnest(enum_range(null::public.application_status)) s(status)
        left join (select status, count(*) as total from public.applications group by status) a using (status)),
      'agent_runs', case when is_super then (select count(*) from public.agent_runs) else 0 end,
      'errors', case when is_super then (select count(*) from public.agent_runs where status = 'failed') else 0 end)
    into result from public.profiles;
  else raise exception 'unknown_view' using errcode = '23514';
  end if;
  return result;
end;
$$;

do $$ declare f record;
begin
  for f in select p.oid::regprocedure as signature from pg_proc p join pg_namespace n on n.oid = p.pronamespace
    where n.nspname = 'public' and p.proname in ('list_admin_accounts', 'provision_admin',
      'reset_admin_account', 'complete_admin_onboarding', 'expire_admin_account',
      'admin_change_user', 'request_account_deletion', 'search_admin_users', 'admin_read') loop
    execute format('revoke all on function %s from public, anon, authenticated', f.signature);
    execute format('grant execute on function %s to service_role', f.signature);
  end loop;
end $$;
