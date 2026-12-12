-- A super admin is an admin account with extra duties. The public role stays
-- "admin" so older Flutter builds keep working; the flag and the lifecycle state
-- travel beside it.
alter type public.account_status add value if not exists 'locked';

alter table public.profiles
  add column is_super_admin boolean not null default false,
  add column admin_state text not null default 'active'
    check (admin_state in ('active', 'pending', 'locked')),
  add column temp_password_expires_at timestamptz,
  add column notification_email text,
  add column admin_created_by uuid references public.profiles (id) on delete set null;

alter table public.profiles
  add constraint super_admin_is_admin check (not is_super_admin or role = 'admin');

alter table public.admin_audit_events drop constraint admin_audit_events_event_check;
alter table public.admin_audit_events add constraint admin_audit_events_event_check
  check (event in ('user_disabled', 'user_enabled', 'role_changed', 'bug_triaged',
    'rule_changed', 'rule_used', 'company_reviewed', 'job_reviewed', 'deletion_requested',
    'deletion_cancelled', 'grace_elapsed', 'request_failed', 'request_refused', 'model_deployed',
    'model_rolled_back', 'alert_investigating', 'alert_resolved', 'super_admin_bootstrapped',
    'admin_created', 'admin_reset', 'admin_unlocked', 'admin_locked', 'admin_onboarded'));

-- Only the backend key may ask. Browsers never call this directly.
create function private.require_super_actor(actor uuid)
returns void language plpgsql security definer set search_path = '' as $$
begin
  perform 1 from public.profiles where id = actor and role = 'admin'
    and account_status = 'active' and is_super_admin for update;
  if not found then raise exception 'admin_required' using errcode = '42501'; end if;
end;
$$;
revoke all on function private.require_super_actor(uuid) from public, anon, authenticated;
grant execute on function private.require_super_actor(uuid) to service_role;

-- Promote the first active admin once; a fresh local database has no admin and must still migrate.
do $$
declare chosen uuid;
begin
  if exists (select 1 from public.profiles where is_super_admin) then
    raise notice 'super admin already set; bootstrap skipped';
  else
    select id into chosen from public.profiles
      where role = 'admin' and account_status = 'active'
      order by created_at, id
      limit 1;
    if chosen is null then
      raise notice 'no active admin found; super admin bootstrap skipped';
    else
      update public.profiles set is_super_admin = true where id = chosen;
      insert into public.admin_audit_events(actor_id, target_id, event)
        values (null, chosen, 'super_admin_bootstrapped');
    end if;
  end if;
end $$;
