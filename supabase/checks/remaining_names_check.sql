-- Proves applicant names stay company-scoped and admin names stay hidden from seekers.
-- Run this check only on a disposable migration replay.
begin;
create temporary table name_results(test text, passed boolean) on commit drop;
create function pg_temp.record(test text, passed boolean) returns void language plpgsql as $$
begin
  insert into name_results values (test, coalesce(passed, false));
  raise notice '%: %', case when coalesce(passed, false) then 'ok' else 'WRONG' end, test;
end;
$$;
do $$
declare
  recruiter uuid := gen_random_uuid(); foreign_recruiter uuid := gen_random_uuid(); seeker uuid := gen_random_uuid();
  admin_id uuid := gen_random_uuid(); company uuid := gen_random_uuid(); foreign_company uuid := gen_random_uuid();
  job_id uuid := gen_random_uuid(); application_id uuid := gen_random_uuid(); result jsonb; total integer;
begin
  insert into auth.users(id, email, raw_user_meta_data) values
    (recruiter, 'names-recruiter@example.test', '{"role":"recruiter"}'),
    (foreign_recruiter, 'names-foreign@example.test', '{"role":"recruiter"}'),
    (seeker, 'names-seeker@example.test', '{}'), (admin_id, 'names-admin@example.test', '{}');
  update public.profiles set full_name = 'Synthetic Rowan', deletion_requested_at = now() where id = seeker;
  update public.profiles set role = 'admin', full_name = 'Synthetic Admin' where id = admin_id;
  insert into public.companies(id, name) values (company, 'Synthetic Birch'), (foreign_company, 'Synthetic Cedar');
  insert into public.company_members(company_id, user_id) values (company, recruiter), (foreign_company, foreign_recruiter);
  insert into public.jobs(id, company_id, title, work_type, work_mode, experience_level, status)
    values (job_id, company, 'Synthetic analyst', 'full_time', 'remote', 'entry', 'published');
  insert into public.applications(id, job_id, seeker_id) values (application_id, job_id, seeker);
  set local role service_role;
  result := public.read_applicant_names(recruiter, company, array[application_id]);
  reset role;
  perform pg_temp.record('member receives only applicant name and job title', result->0 = jsonb_build_object(
    'id', application_id, 'applicant_name', 'Synthetic Rowan', 'job_title', 'Synthetic analyst'));
  set local role service_role;
  result := public.read_applicant_names(foreign_recruiter, foreign_company, array[application_id]);
  reset role;
  perform pg_temp.record('foreign application substitution has no names', result = '[]'::jsonb);
  begin
    set local role service_role;
    perform public.read_applicant_names(foreign_recruiter, company, array[application_id]);
    reset role;
    perform pg_temp.record('foreign company substitution refused', false);
  exception when insufficient_privilege then
    reset role;
    perform pg_temp.record('foreign company substitution refused', true);
  end;
  begin
    set local role service_role;
    perform public.read_applicant_names(seeker, company, array[application_id]);
    reset role;
    perform pg_temp.record('seeker cannot request recruiter names', false);
  exception when insufficient_privilege then
    reset role;
    perform pg_temp.record('seeker cannot request recruiter names', true);
  end;
  set local role service_role;
  result := public.admin_read(admin_id, 'users');
  reset role;
  perform pg_temp.record('admin user name retained', exists (select 1 from jsonb_array_elements(result) r
    where r->>'id' = seeker::text and r->>'full_name' = 'Synthetic Rowan'));
  set local role service_role;
  result := public.admin_read(admin_id, 'deletions');
  reset role;
  perform pg_temp.record('deletion request name retained', exists (select 1 from jsonb_array_elements(result) r
    where r->>'id' = seeker::text and r->>'full_name' = 'Synthetic Rowan'));
  begin
    set local role service_role;
    perform public.admin_read(seeker, 'users');
    reset role;
    perform pg_temp.record('seeker cannot read admin users', false);
  exception when insufficient_privilege then
    reset role;
    perform pg_temp.record('seeker cannot read admin users', true);
  end;
  perform set_config('request.jwt.claim.sub', foreign_recruiter::text, true);
  set local role authenticated;
  select count(*) into total from public.applications a join public.profiles p on p.id = a.seeker_id
    where a.id = application_id;
  reset role;
  perform pg_temp.record('rls hides foreign applicant name without owner filter', total = 0);
  perform set_config('request.jwt.claim.sub', recruiter::text, true);
  set local role authenticated;
  select count(*) into total from public.applications a join public.profiles p on p.id = a.seeker_id
    where a.id = application_id and p.full_name = 'Synthetic Rowan';
  reset role;
  perform pg_temp.record('rls retains member applicant name', total = 1);
  perform set_config('request.jwt.claim.sub', seeker::text, true);
  set local role authenticated;
  select count(*) into total from public.profiles where id = admin_id;
  reset role;
  perform pg_temp.record('rls hides admin name from seeker', total = 0);
  begin
    set local role authenticated;
    perform public.read_applicant_names(recruiter, company, array[application_id]);
    reset role;
    perform pg_temp.record('client cannot impersonate recruiter through rpc', false);
  exception when insufficient_privilege then
    reset role;
    perform pg_temp.record('client cannot impersonate recruiter through rpc', true);
  end;
end;
$$;
select case when bool_and(passed) then 'PASS' else 'FAIL' end as result from name_results;
rollback;
