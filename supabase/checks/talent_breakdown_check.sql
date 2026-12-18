-- Proves talent pool breakdown counts only active seekers and summarizes requirement gaps.
-- Run this check only on a disposable migration replay.
begin;
create temporary table breakdown_results(test text, passed boolean) on commit drop;
create function pg_temp.record(test text, passed boolean) returns void language plpgsql as $$
begin
  insert into breakdown_results values (test, coalesce(passed, false));
  raise notice '%: %', case when coalesce(passed, false) then 'ok' else 'WRONG' end, test;
end;
$$;

do $$
declare
  employer uuid := gen_random_uuid();
  foreign_recruiter uuid := gen_random_uuid();
  company uuid := gen_random_uuid();
  seeker uuid;
  counts jsonb;
  refused boolean := false;
begin
  insert into auth.users(id, email, raw_user_meta_data) values
    (employer, 'breakdown-employer@example.test', '{"role":"recruiter"}'),
    (foreign_recruiter, 'breakdown-foreign@example.test', '{"role":"recruiter"}');
  insert into public.companies(id, name) values (company, 'Fictional Breakdown Company');
  insert into public.company_members(company_id, user_id) values (company, employer);
  -- Rows 1-3 have SQL, Dart and Rust; 4-6 have SQL and Dart; 7-13 SQL and Rust.
  -- Rows 14-16 have Dart, 17-21 none, and 22 is disabled with SQL and Dart.
  for n in 1..22 loop
    seeker := gen_random_uuid();
    insert into auth.users(id, email, raw_user_meta_data)
      values (seeker, 'breakdown-seeker-' || n || '@example.test', '{}');
    update public.seeker_profiles set
      skills = case when n <= 3 then array['SQL', 'Dart', 'Rust']
        when n <= 6 or n = 22 then array[' sql ', 'dart']
        when n <= 13 then array['SQL', 'Rust']
        when n <= 16 then array['Dart'] else array[]::text[] end,
      years_experience = case when n between 14 and 16 then null else 3 end
      where user_id = seeker;
    if n = 22 then update public.profiles set account_status = 'disabled' where id = seeker; end if;
  end loop;

  set local role service_role;
  counts := public.talent_pool(employer, company, array['SQL', 'Dart']);
  reset role;
  perform pg_temp.record('each requirement reports its own shut out, unlocked and fit without', counts->'breakdown' = '[
    {"kind":"skill","value":"SQL","shut_out_alone":{"count":8,"hidden":false},
      "fit_without":{"count":null,"hidden":true},"unlocked":{"count":null,"hidden":true}},
    {"kind":"skill","value":"Dart","shut_out_alone":{"count":12,"hidden":false},
      "fit_without":{"count":13,"hidden":false},"unlocked":{"count":7,"hidden":false}}
  ]');
  perform pg_temp.record('shut out matches the per requirement counts',
    counts->'per_requirement'->0->'count' = counts->'breakdown'->0->'shut_out_alone'->'count'
      and counts->'per_requirement'->1->'count' = counts->'breakdown'->1->'shut_out_alone'->'count');
  perform pg_temp.record('fit without is not shown when it would reveal a hidden unlocked group',
    counts->'matching' = '{"count":6,"hidden":false}'
      and counts->'breakdown'->0->'fit_without' = '{"count":null,"hidden":true}');
  perform pg_temp.record('aggregates contain only expected keys', counts = jsonb_build_object(
      'pool', counts->'pool', 'matching', counts->'matching',
      'per_requirement', counts->'per_requirement', 'breakdown', counts->'breakdown')
    and not exists (select 1 from jsonb_array_elements(counts->'breakdown') item
      where item - array['kind', 'value', 'shut_out_alone', 'fit_without', 'unlocked'] <> '{}'::jsonb));

  set local role service_role;
  counts := public.talent_pool(employer, company, array['Dart', 'Rust']);
  reset role;
  perform pg_temp.record('unlocked and fit without are hidden when matching is hidden',
    counts->'matching' = '{"count":null,"hidden":true}' and counts->'breakdown' = '[
    {"kind":"skill","value":"Dart","shut_out_alone":{"count":12,"hidden":false},
      "fit_without":{"count":null,"hidden":true},"unlocked":{"count":null,"hidden":true}},
    {"kind":"skill","value":"Rust","shut_out_alone":{"count":11,"hidden":false},
      "fit_without":{"count":null,"hidden":true},"unlocked":{"count":null,"hidden":true}}
  ]');

  set local role service_role;
  counts := public.talent_pool(employer, company, '{}', 'mid');
  reset role;
  perform pg_temp.record('small shut out groups are hidden', counts->'breakdown' = '[
    {"kind":"experience","value":"mid","shut_out_alone":{"count":null,"hidden":true},
      "fit_without":{"count":null,"hidden":true},"unlocked":{"count":null,"hidden":true}}
  ]');

  set local role service_role;
  counts := public.talent_pool(employer, company);
  reset role;
  perform pg_temp.record('no requirements give an empty breakdown', counts->'breakdown' = '[]');

  begin
    set local role service_role;
    perform public.talent_pool(foreign_recruiter, company, array['SQL']);
    reset role;
  exception when insufficient_privilege then
    reset role;
    refused := true;
  end;
  perform pg_temp.record('non-member recruiters are refused', refused);
  perform pg_temp.record('only the backend may call talent counts',
    not has_function_privilege('authenticated', 'public.talent_pool(uuid,uuid,text[],public.experience_level,text)', 'execute'));
end;
$$;

select case when bool_and(passed) then 'PASS' else 'FAIL' end as talent_breakdown_check
from breakdown_results;
rollback;
