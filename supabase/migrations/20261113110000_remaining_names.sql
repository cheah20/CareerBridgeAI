-- Include names in the admin read views and add applicant name reads.
-- Apply after 20261113100000_review_names.sql.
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
    select jsonb_build_object('users', (select count(*) from public.profiles),
      'pending_companies', (select count(*) from public.companies where verification_status in ('pending', 're_review')),
      'pending_jobs', (select count(*) from public.jobs where status = 'pending_review'),
      'applications', (select count(*) from public.applications), 'agent_runs', (select count(*) from public.agent_runs),
      'errors', (select count(*) from public.agent_runs where status = 'failed')) into result;
  else raise exception 'unknown_view' using errcode = '23514';
  end if;
  return result;
end;
$$;

create function public.read_applicant_names(actor uuid, company uuid, selected uuid[])
returns jsonb language plpgsql security definer set search_path = '' as $$
begin
  perform private.require_actor(actor, 'recruiter');
  if not exists (select 1 from public.company_members m where m.user_id = actor and m.company_id = company) then
    raise exception 'actor_refused' using errcode = '42501';
  end if;
  if selected is null or cardinality(selected) > 100 then
    raise exception 'invalid_page' using errcode = '23514';
  end if;
  return (select coalesce(jsonb_agg(jsonb_build_object('id', a.id,
    'applicant_name', coalesce(nullif(p.full_name, ''), 'Applicant unavailable'),
    'job_title', j.title) order by a.applied_at, a.id), '[]'::jsonb)
    from public.applications a join public.jobs j on j.id = a.job_id
    left join public.profiles p on p.id = a.seeker_id
    where a.id = any(selected) and j.company_id = company);
end;
$$;
revoke all on function public.read_applicant_names(uuid, uuid, uuid[]) from public, anon, authenticated;
grant execute on function public.read_applicant_names(uuid, uuid, uuid[]) to service_role;
