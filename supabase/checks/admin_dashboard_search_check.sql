-- Proves admin dashboard counts, user search paging and role refusals work.
-- Run this check only on a disposable migration replay.
begin;
create temporary table dashboard_results(test text, passed boolean) on commit drop;
create function pg_temp.record(test text, passed boolean) returns void language plpgsql as $$
begin
  insert into dashboard_results values (test, coalesce(passed, false));
  raise notice '%: %', case when coalesce(passed, false) then 'ok' else 'WRONG' end, test;
end;
$$;
do $$
declare
  admin_id uuid := gen_random_uuid();
  seeker uuid := gen_random_uuid();
  recruiter uuid := gen_random_uuid();
  company uuid := gen_random_uuid();
  job uuid := gen_random_uuid();
  before_counts jsonb;
  counts jsonb;
  users jsonb;
begin
  insert into auth.users(id, email, raw_user_meta_data) values
    (admin_id, 'dashboard-admin@example.test', '{}');
  update public.profiles set role = 'admin', full_name = 'Synthetic Admin' where id = admin_id;
  before_counts := public.admin_read(admin_id, 'stats');

  insert into auth.users(id, email, raw_user_meta_data) values
    (seeker, 'dashboard-seeker@example.test', '{}'),
    (recruiter, 'dashboard-recruiter@example.test', '{"role":"recruiter"}');
  update public.profiles set full_name = 'Synthetic Rowan', created_at = now() - interval '1 day' where id = seeker;
  update public.profiles set full_name = 'Synthetic Rowan %', account_status = 'disabled' where id = recruiter;
  insert into public.companies(id, name) values (company, 'Synthetic Birch');
  insert into public.jobs(id, company_id, title, work_type, work_mode, experience_level, status)
    values (job, company, 'Synthetic analyst', 'full_time', 'remote', 'entry', 'published');
  insert into public.applications(job_id, seeker_id) values (job, seeker);

  set local role service_role;
  counts := public.admin_read(admin_id, 'stats');
  users := public.search_admin_users(admin_id, 1, 1, ' ROwAn ', null);
  reset role;
  perform pg_temp.record('dashboard counts both active and disabled accounts by role',
    (counts->>'users')::int = (before_counts->>'users')::int + 2
    and (counts->>'active_users')::int = (before_counts->>'active_users')::int + 1
    and (counts->>'job_seekers')::int = (before_counts->>'job_seekers')::int + 1
    and (counts->>'recruiters')::int = (before_counts->>'recruiters')::int + 1
    and counts->'admins' = (select to_jsonb(count(*)) from public.profiles where role = 'admin'));
  perform pg_temp.record('dashboard counts applications and all eight statuses',
    (counts->>'applications')::int = (before_counts->>'applications')::int + 1
    and counts->'applications_by_status' =
      jsonb_set(before_counts->'applications_by_status', '{applied}',
        to_jsonb((before_counts->'applications_by_status'->>'applied')::int + 1))
    and (select count(*) = 8 and bool_and(jsonb_typeof(value) = 'number')
      from jsonb_each(counts->'applications_by_status')));
  perform pg_temp.record('dashboard returns counts without record details',
    (select count(*) = 10 and bool_and(jsonb_typeof(value) = 'number')
      from jsonb_each(counts - 'applications_by_status')));
  perform pg_temp.record('case-insensitive name search pages matching rows',
    jsonb_array_length(users) = 1 and users->0->>'id' = recruiter::text);
  users := public.search_admin_users(admin_id, 50, 0, '%', null);
  perform pg_temp.record('percent is a literal search character',
    jsonb_array_length(users) = 1 and users->0->>'id' = recruiter::text);
  users := public.search_admin_users(admin_id, 50, 0, 'Rowan', 'job_seeker');
  perform pg_temp.record('role and name are combined before paging',
    jsonb_array_length(users) = 1 and users->0->>'id' = seeker::text);

  begin
    set local role service_role;
    perform public.admin_read(seeker, 'stats');
    perform pg_temp.record('seeker dashboard access refused', false);
  exception when insufficient_privilege then
    perform pg_temp.record('seeker dashboard access refused', true);
  end;
  reset role;
  begin
    set local role service_role;
    perform public.search_admin_users(seeker, 1, 0, 'Rowan', null);
    perform pg_temp.record('seeker user search refused', false);
  exception when insufficient_privilege then
    perform pg_temp.record('seeker user search refused', true);
  end;
  reset role;
  perform pg_temp.record('authenticated clients cannot call either function',
    not has_function_privilege('authenticated', 'public.search_admin_users(uuid,integer,integer,text,text)', 'EXECUTE')
    and not has_function_privilege('authenticated', 'public.admin_read(uuid,text,integer,integer)', 'EXECUTE'));
end;
$$;
select case when bool_and(passed) then 'PASS' else 'FAIL' end as result from dashboard_results;
rollback;
