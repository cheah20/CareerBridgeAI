-- Apply the super admin boundary to row security policies and helper checks.
-- The browser API now sees the same rules as backend routes.
-- Apply after 20261212130000_admin_accounts.sql.

create or replace function private.is_admin()
returns boolean language sql stable security definer set search_path = '' as $$
  select exists (
    select 1 from public.profiles
    where id = auth.uid() and role = 'admin'
      and account_status = 'active' and admin_state = 'active'
  );
$$;

create or replace function private.is_super_admin()
returns boolean language sql stable security definer set search_path = '' as $$
  select exists (
    select 1 from public.profiles
    where id = auth.uid() and role = 'admin' and is_super_admin
      and account_status = 'active' and admin_state = 'active'
  );
$$;
revoke execute on function private.is_super_admin() from public, anon;
grant execute on function private.is_super_admin() to authenticated;

create or replace function private.require_actor(actor uuid, required_role public.user_role)
returns void language plpgsql security definer set search_path = '' as $$
begin
  perform 1 from public.profiles
    where id = actor and role = required_role and account_status = 'active'
      and (required_role <> 'admin' or admin_state = 'active')
    for update;
  if not found then raise exception 'actor_refused' using errcode = '42501'; end if;
end;
$$;

create or replace function private.require_super_actor(actor uuid)
returns void language plpgsql security definer set search_path = '' as $$
begin
  perform 1 from public.profiles
    where id = actor and role = 'admin' and is_super_admin
      and account_status = 'active' and admin_state = 'active'
    for update;
  if not found then raise exception 'admin_required' using errcode = '42501'; end if;
end;
$$;

drop policy "Active admins read audit events" on public.admin_audit_events;
create policy "Active admins read audit events" on public.admin_audit_events for select to authenticated
  using ((select private.is_super_admin()));

drop policy "Admins read standing rules" on public.admin_standing_rules;
create policy "Admins read standing rules" on public.admin_standing_rules
  for select to authenticated using ((select private.is_super_admin()));

drop policy "Admins read rule events" on public.admin_rule_events;
create policy "Admins read rule events" on public.admin_rule_events
  for select to authenticated using ((select private.is_super_admin()));

drop policy "Admins read events" on public.domain_events;
create policy "Admins read events" on public.domain_events
  for select to authenticated using ((select private.is_super_admin()));

drop policy "Admins read action keys" on public.agent_actions;
create policy "Admins read action keys" on public.agent_actions
  for select to authenticated using ((select private.is_super_admin()));

drop policy "Owners and admins read missions" on public.missions;
create policy "Owners and admins read missions" on public.missions
  for select to authenticated using (
    owner_id = (select auth.uid()) or (select private.is_super_admin())
  );

drop policy "Recruiters and admins read preparation evidence" on public.candidate_evidence;
create policy "Recruiters and admins read preparation evidence" on public.candidate_evidence
for select to authenticated using (
  (select private.is_super_admin()) or exists (
    select 1 from public.applications a
    join public.jobs j on j.id = a.job_id
    join public.company_members m on m.company_id = j.company_id
    join public.profiles p on p.id = m.user_id
    where a.id = application_id and m.user_id = auth.uid()
      and p.role = 'recruiter' and p.account_status = 'active'
  )
);

drop policy "Admins read all profiles" on public.profiles;
create policy "Admins read all profiles" on public.profiles
  for select to authenticated using ((select private.is_super_admin()));

drop policy "Admins read all applications" on public.applications;
create policy "Admins read all applications" on public.applications
  for select to authenticated using ((select private.is_super_admin()));

create or replace function private.can_read_run(run uuid)
returns boolean language sql stable security definer set search_path = '' as $$
  select private.is_active() and exists (
    select 1 from public.agent_runs r
    where r.id = run and (
      private.is_super_admin()
      or (r.agent = 'career_coach' and r.application_id is null and r.owner_id = auth.uid())
      or (r.agent in ('recruitment', 'assessment') and exists (
        select 1 from public.applications a
        join public.jobs j on j.id = a.job_id
        join public.company_members m on m.company_id = j.company_id
        join public.profiles p on p.id = m.user_id
        where a.id = r.application_id and m.user_id = auth.uid()
          and p.role = 'recruiter' and p.account_status = 'active'
      ))
    )
  );
$$;

create or replace function public.list_admin_accounts(actor uuid, page_size integer default 50, page_offset integer default 0)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare result jsonb;
begin
  perform private.require_super_actor(actor);
  if page_size is null or page_size not between 1 and 100 or page_offset is null
     or page_offset not between 0 and 10000 then
    raise exception 'invalid_page' using errcode = '23514';
  end if;
  select coalesce(jsonb_agg(to_jsonb(p)), '[]') into result from
    (select a.id, a.full_name, a.email, a.notification_email, a.is_super_admin, a.admin_state,
       a.account_status, a.temp_password_expires_at, a.created_at,
       a.admin_created_by, c.full_name as created_by_name
     from public.profiles a
     left join public.profiles c on c.id = a.admin_created_by
     where a.role = 'admin'
     order by a.created_at, a.id limit page_size offset page_offset) p;
  return result;
end;
$$;
