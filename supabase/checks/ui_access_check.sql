-- Proves UI access queries keep review names and memberships row-scoped under row security.
-- Run this check only on a disposable migration replay.
begin;
create temporary table ui_results(test text, passed boolean) on commit drop;
create function pg_temp.record(test text, passed boolean) returns void language plpgsql as $$
begin
  insert into ui_results values (test, coalesce(passed, false));
  raise notice '%: %', case when coalesce(passed, false) then 'ok' else 'WRONG' end, test;
end;
$$;
do $$
declare
  recruiter uuid := gen_random_uuid(); other uuid := gen_random_uuid(); seeker uuid := gen_random_uuid();
  company uuid := gen_random_uuid(); second_company uuid := gen_random_uuid(); foreign_company uuid := gen_random_uuid();
  application_id uuid := gen_random_uuid();
  total integer; substituted integer; admin_id uuid := gen_random_uuid(); reviews jsonb; job_id uuid := gen_random_uuid();
begin
  insert into auth.users(id, email, raw_user_meta_data) values
    (recruiter, 'ui-recruiter@example.test', '{"role":"recruiter"}'),
    (other, 'ui-other@example.test', '{"role":"recruiter"}'),
    (seeker, 'ui-seeker@example.test', '{}'),
    (admin_id, 'ui-admin@example.test', '{}');
  update public.profiles set role = 'admin' where id = admin_id;
  insert into public.companies(id, name, verification_status) values
    (company, 'Synthetic Birch', 'pending'), (second_company, 'Synthetic Cedar', 'pending'),
    (foreign_company, 'Synthetic Foreign', 'verified');
  insert into public.company_members(company_id, user_id) values
    (company, recruiter), (foreign_company, other);
  insert into public.jobs(id, company_id, title, work_type, work_mode, experience_level, status)
    values (job_id, company, 'Synthetic analyst', 'full_time', 'remote', 'entry', 'pending_review');
  set local role service_role;
  reviews := public.admin_read(admin_id, 'reviews');
  reset role;
  perform pg_temp.record('review company name survives projection', exists (
    select 1 from jsonb_array_elements(reviews->'companies') r where r->>'id' = company::text and r->>'company_name' = 'Synthetic Birch'));
  perform pg_temp.record('review job and company names survive projection', exists (
    select 1 from jsonb_array_elements(reviews->'jobs') r where r->>'id' = job_id::text
      and r->>'job_title' = 'Synthetic analyst' and r->>'company_name' = 'Synthetic Birch'));
  begin
    set local role service_role;
    perform public.admin_read(seeker, 'reviews');
    reset role;
    perform pg_temp.record('seeker cannot read review names', false);
  exception when insufficient_privilege then
    reset role;
    perform pg_temp.record('seeker cannot read review names', true);
  end;
  insert into public.applications(id, job_id, seeker_id) values (application_id, job_id, seeker);
  perform set_config('request.jwt.claim.sub', seeker::text, true);
  set local role authenticated;
  select count(*) into total from public.applications a left join public.jobs j on j.id = a.job_id
    left join public.companies c on c.id = j.company_id where a.id = application_id;
  reset role;
  perform pg_temp.record('unavailable job relation retains the owned application under rls', total = 1);
  perform set_config('request.jwt.claim.sub', other::text, true);
  set local role authenticated;
  select count(*) into total from public.applications a left join public.jobs j on j.id = a.job_id
    left join public.companies c on c.id = j.company_id where a.id = application_id;
  reset role;
  perform pg_temp.record('foreign recruiter cannot read application name projection', total = 0);
  perform set_config('request.jwt.claim.sub', recruiter::text, true);
  set local role authenticated;
  select count(*) into total from public.company_members m join public.companies c on c.id = m.company_id;
  select count(*) into substituted from public.company_members m join public.companies c on c.id = m.company_id
    where c.id = foreign_company;
  reset role;
  perform pg_temp.record('one membership without a client owner filter', total = 1);
  perform pg_temp.record('foreign verified company substitution is empty', substituted = 0);
  insert into public.company_members(company_id, user_id) values (second_company, recruiter);
  set local role authenticated;
  select count(*) into total from public.company_members m join public.companies c on c.id = m.company_id;
  reset role;
  perform pg_temp.record('several memberships survive rls', total = 2);
  perform set_config('request.jwt.claim.sub', seeker::text, true);
  set local role authenticated;
  select count(*) into total from public.company_members m join public.companies c on c.id = m.company_id;
  reset role;
  perform pg_temp.record('unlinked seeker has no membership rows', total = 0);
  perform set_config('request.jwt.claim.sub', recruiter::text, true);
  delete from public.company_members where user_id = recruiter;
  set local role authenticated;
  select count(*) into total from public.company_members m join public.companies c on c.id = m.company_id;
  reset role;
  perform pg_temp.record('zero memberships stays empty', total = 0);
end;
$$;
select case when bool_and(passed) then 'PASS' else 'FAIL' end as result from ui_results;
rollback;
