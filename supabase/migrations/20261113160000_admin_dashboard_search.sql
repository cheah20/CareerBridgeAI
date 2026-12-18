-- Add user search and richer dashboard counts to admin reads.
-- Apply after 20261113110000_remaining_names.sql.
create or replace function public.admin_read(actor uuid, view_name text, page_size integer default 50, page_offset integer default 0)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare result jsonb;
begin
  perform private.require_actor(actor, 'admin');
  if page_size is null or page_size not between 1 and 100 or page_offset is null or page_offset not between 0 and 10000 then
    raise exception 'invalid_page' using errcode = '23514';
  end if;
  if view_name = 'users' then
    select coalesce(jsonb_agg(to_jsonb(p)), '[]') into result from
      (select id, full_name, role, account_status, deletion_requested_at, created_at from public.profiles order by created_at, id limit page_size offset page_offset) p;
  elsif view_name = 'deletions' then
    select coalesce(jsonb_agg(to_jsonb(p)), '[]') into result from
      (select id, full_name, account_status, deletion_requested_at, deletion_requested_at + interval '30 days' as disable_after
        from public.profiles where deletion_requested_at is not null order by deletion_requested_at, id limit page_size offset page_offset) p;
  elsif view_name = 'bugs' then
    select coalesce(jsonb_agg(to_jsonb(p)), '[]') into result from
      (select * from public.bug_reports order by created_at, id limit page_size offset page_offset) p;
  elsif view_name = 'rules' then
    select coalesce(jsonb_agg(to_jsonb(p)), '[]') into result from
      (select * from public.admin_standing_rules order by id limit page_size offset page_offset) p;
  elsif view_name = 'audit' then
    select coalesce(jsonb_agg(to_jsonb(p)), '[]') into result from
      (select * from public.admin_audit_events order by created_at desc, id limit page_size offset page_offset) p;
  elsif view_name = 'reviews' then
    select jsonb_build_object('companies', (select coalesce(jsonb_agg(to_jsonb(p)), '[]') from
      (select id, name as company_name, verification_status, created_at from public.companies where verification_status in ('pending', 're_review')
        order by created_at, id limit page_size offset page_offset) p),
      'jobs', (select coalesce(jsonb_agg(to_jsonb(p)), '[]') from
      (select j.id, j.company_id, j.title as job_title, coalesce(c.name, 'Company unavailable') as company_name, j.status, j.created_at from public.jobs j left join public.companies c on c.id = j.company_id where j.status = 'pending_review'
        order by j.created_at, j.id limit page_size offset page_offset) p),
      'incidents', (select coalesce(jsonb_agg(to_jsonb(p)), '[]') from
      (select id, rule_id, rule_version, target_id, source_version, created_at from public.admin_audit_events
        where event = 'rule_used' order by created_at, id limit page_size offset page_offset) p)) into result;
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
      'agent_runs', (select count(*) from public.agent_runs),
      'errors', (select count(*) from public.agent_runs where status = 'failed'))
    into result from public.profiles;
  else raise exception 'unknown_view' using errcode = '23514';
  end if;
  return result;
end;
$$;

create function public.search_admin_users(
  actor uuid, page_size integer, page_offset integer, query text, selected_role text
)
returns jsonb language plpgsql security definer set search_path = '' as $$
begin
  perform private.require_actor(actor, 'admin');
  if page_size is null or page_size not between 1 and 100 or page_offset is null or page_offset < 0
     or length(query) > 160 then
    raise exception 'invalid_page' using errcode = '23514';
  end if;
  return (
    select coalesce(jsonb_agg(to_jsonb(p) order by p.created_at, p.id), '[]'::jsonb)
    from (
      select id, full_name, role, account_status, deletion_requested_at, created_at
      from public.profiles
      where (coalesce(btrim(query), '') = '' or strpos(lower(full_name), lower(btrim(query))) > 0)
        and (selected_role is null or role = selected_role::public.user_role)
      order by created_at, id
      limit page_size offset page_offset
    ) p
  );
end;
$$;
revoke all on function public.search_admin_users(uuid, integer, integer, text, text) from public, anon, authenticated;
grant execute on function public.search_admin_users(uuid, integer, integer, text, text) to service_role;
