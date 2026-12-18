-- Include applicant names in the admin user and deletion views.
-- Apply after 20261110220000_admin_backend.sql.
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
      (select id, role, account_status, deletion_requested_at, created_at from public.profiles order by created_at, id limit page_size offset page_offset) p;
  elsif view_name = 'deletions' then
    select coalesce(jsonb_agg(to_jsonb(p)), '[]') into result from
      (select id, account_status, deletion_requested_at, deletion_requested_at + interval '30 days' as disable_after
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
