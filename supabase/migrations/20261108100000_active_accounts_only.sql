-- inactive accounts lose direct data api access
create function private.is_active()
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1 from public.profiles
    where id = auth.uid() and account_status = 'active'
  );
$$;

revoke execute on function private.is_active() from public, anon;
grant execute on function private.is_active() to authenticated;

-- restrictive policies are and-ed with every other policy on the table
do $$
declare
  t text;
begin
  foreach t in array array[
    'seeker_profiles', 'companies', 'company_members', 'jobs', 'resumes',
    'applications', 'application_status_history',
    'user_agent_settings', 'domain_events', 'agent_runs', 'agent_steps', 'agent_checkpoints',
    'agent_actions', 'missions', 'mission_steps', 'candidate_evidence', 'agent_approvals', 'notifications'
  ] loop
    execute format(
      'create policy "Active accounts only" on public.%I as restrictive for all to authenticated '
      'using ((select private.is_active())) with check ((select private.is_active()))', t);
  end loop;
end $$;

-- inactive users may still read their own row, so the api can say the account is disabled
create policy "Active accounts or own row" on public.profiles as restrictive for select to authenticated
  using ((select private.is_active()) or id = (select auth.uid()));
create policy "Active accounts only" on public.profiles as restrictive for update to authenticated
  using ((select private.is_active())) with check ((select private.is_active()));
create policy "Active accounts only insert" on public.profiles as restrictive for insert to authenticated
  with check ((select private.is_active()));
create policy "Active accounts only delete" on public.profiles as restrictive for delete to authenticated
  using ((select private.is_active()));

create policy "Active accounts only" on storage.objects as restrictive for all to authenticated
  using ((select private.is_active())) with check ((select private.is_active()));
