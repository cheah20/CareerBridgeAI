-- Proves talent pool counts use active seekers and salary filters fall back correctly.
-- Run this check only on a disposable migration replay.
begin;
create temporary table job_fit_results(test text, passed boolean) on commit drop;
create function pg_temp.record(test text, passed boolean) returns void language plpgsql as $$
begin
  insert into job_fit_results values (test, coalesce(passed, false));
  raise notice '%: %', case when coalesce(passed, false) then 'ok' else 'WRONG' end, test;
end;
$$;

do $$
declare
  employer uuid := gen_random_uuid();
  foreign_recruiter uuid := gen_random_uuid();
  company uuid := gen_random_uuid();
  seeker uuid;
  sample_seeker uuid;
  liked uuid;
  fallback uuid;
  draft public.jobs;
  rows jsonb;
  counts jsonb;
  refused boolean := false;
begin
  insert into auth.users(id, email, raw_user_meta_data) values
    (employer, 'talent-employer@example.test', '{"role":"recruiter"}'),
    (foreign_recruiter, 'talent-foreign@example.test', '{"role":"recruiter"}');
  insert into public.companies(id, name) values (company, 'Fictional Talent Company');
  insert into public.company_members(company_id, user_id) values (company, employer);
  for n in 1..9 loop
    seeker := gen_random_uuid();
    insert into auth.users(id, email, raw_user_meta_data)
      values (seeker, 'talent-seeker-' || n || '@example.test', '{}');
    update public.seeker_profiles set
      skills = case when n <= 3 or n = 9 then array[' sql '] else array[]::text[] end,
      years_experience = case when n <= 5 then 3 end,
      preferred_locations = case when n <= 2 then array[' kuala lumpur ']
        when n <= 6 then array['Penang'] else array[]::text[] end
      where user_id = seeker;
    if n = 1 then sample_seeker := seeker; end if;
    if n = 9 then update public.profiles set account_status = 'disabled' where id = seeker; end if;
  end loop;

  set local role service_role;
  counts := public.talent_pool(employer, company, array['SQL'], 'mid', 'Kuala Lumpur');
  reset role;
  perform pg_temp.record('counts use active seekers and every selected requirement',
    counts->'pool' = '{"count":8,"hidden":false}' and counts->'matching' = '{"count":null,"hidden":true}');
  perform pg_temp.record('individual exclusions and small counts',
    counts->'per_requirement' = '[
      {"count":5,"hidden":false,"kind":"skill","value":"SQL"},
      {"count":null,"hidden":true,"kind":"experience","value":"mid"},
      {"count":null,"hidden":true,"kind":"location","value":"Kuala Lumpur"}
    ]');
  perform pg_temp.record('aggregates contain only expected keys', counts = jsonb_build_object(
    'pool', counts->'pool', 'matching', counts->'matching', 'per_requirement', counts->'per_requirement',
    'breakdown', counts->'breakdown'));
  set local role service_role;
  counts := public.talent_pool(employer, company, array['No such skill']);
  reset role;
  perform pg_temp.record('zero stays visible', counts->'matching' = '{"count":0,"hidden":false}');
  set local role service_role;
  counts := public.talent_pool(employer, company, '{}', 'entry');
  reset role;
  perform pg_temp.record('unknown years meet entry requirements', counts->'matching' = '{"count":8,"hidden":false}');
  set local role service_role;
  counts := public.talent_pool(employer, company, '{}', null, 'Penang');
  reset role;
  perform pg_temp.record('unspecified locations can match', counts->'matching' = '{"count":6,"hidden":false}');
  begin
    set local role service_role;
    perform public.talent_pool(foreign_recruiter, company);
    reset role;
  exception when insufficient_privilege then
    reset role;
    refused := true;
  end;
  perform pg_temp.record('non-member recruiters are refused', refused);
  perform pg_temp.record('only the backend may call talent counts',
    not has_function_privilege('authenticated', 'public.talent_pool(uuid,uuid,text[],public.experience_level,text)', 'execute'));

  set local role service_role;
  draft := public.save_company_job(employer, company, null,
    '{"title":"Published after review","work_type":"full_time","work_mode":"hybrid","experience_level":"mid",
      "salary_min":3500.50,"salary_max":4800,"currency":"MYR"}');
  reset role;
  perform pg_temp.record('draft saves salary and currency',
    draft.salary_min = 3500.50 and draft.salary_max = 4800 and draft.currency = 'MYR');
  insert into public.jobs(company_id, title, location, work_type, work_mode, experience_level,
    industry, salary_min, salary_max, status, required_skills, published_at)
    values (company, 'Full match', 'Kuala Lumpur', 'contract', 'hybrid', 'mid',
      'Software', 3200, 3800, 'published', array['SQL', 'Dart'], now() - interval '1 day')
    returning id into liked;
  insert into public.jobs(company_id, title, location, work_type, work_mode, experience_level,
    industry, salary_min, status, required_skills, published_at)
    values (company, 'Minimum only', 'Kuala Lumpur', 'contract', 'hybrid', 'mid',
      'Software', 3500, 'published', array['Dart'], now()) returning id into fallback;
  insert into public.jobs(company_id, title, location, work_type, work_mode, experience_level,
    industry, salary_min, status, published_at) values
    (company, 'No salary', 'Kuala Lumpur', 'contract', 'hybrid', 'mid', 'Software', null, 'published', now()),
    (company, 'Low salary', 'Kuala Lumpur', 'contract', 'hybrid', 'mid', 'Software', 3400, 'published', now()),
    (company, 'Wrong location', 'Penang', 'contract', 'hybrid', 'mid', 'Software', 4000, 'published', now()),
    (company, 'Wrong industry', 'Kuala Lumpur', 'contract', 'hybrid', 'mid', 'Retail', 4000, 'published', now()),
    (company, 'Wrong type', 'Kuala Lumpur', 'full_time', 'hybrid', 'mid', 'Software', 4000, 'published', now()),
    (company, 'Wrong experience', 'Kuala Lumpur', 'contract', 'hybrid', 'junior', 'Software', 4000, 'published', now()),
    (company, 'Hidden draft', 'Kuala Lumpur', 'contract', 'hybrid', 'mid', 'Software', 4000, 'draft', null);
  set local role service_role;
  rows := public.recommended_jobs(sample_seeker, 20, 0, 'Kuala Lumpur', 'contract', 'mid', 'Software', 3500);
  reset role;
  perform pg_temp.record('filters use maximum salary then fall back to minimum', jsonb_array_length(rows) = 2
    and rows->0->>'id' = liked::text and rows->1->>'id' = fallback::text);
  perform pg_temp.record('both skill lists keep job spelling and case-insensitive coverage',
    rows->0->'matched_skills' = '["SQL"]' and rows->0->'missing_skills' = '["Dart"]'
      and (rows->0->>'coverage')::numeric = 0.5);
  set local role service_role;
  rows := public.recommended_jobs(sample_seeker, 20, 0, 'Kuala Lumpur', 'contract', 'mid', 'Software');
  reset role;
  perform pg_temp.record('omitting salary leaves unsalaried jobs visible', jsonb_array_length(rows) = 4);
end;
$$;

select case when bool_and(passed) then 'PASS' else 'FAIL' end as job_fit_talent_pool_check
from job_fit_results;
rollback;
