-- Proves skill coverage matches saved skills in catalog order and refuses other roles.
-- Run this check only on a disposable migration replay.
begin;
create temporary table coverage_results(test text, passed boolean) on commit drop;
create function pg_temp.record(test text, passed boolean) returns void language plpgsql as $$
begin
  insert into coverage_results values (test, coalesce(passed, false));
  raise notice '%: %', case when coalesce(passed, false) then 'ok' else 'WRONG' end, test;
end;
$$;

do $$
declare
  seeker uuid := gen_random_uuid();
  other_seeker uuid := gen_random_uuid();
  recruiter uuid := gen_random_uuid();
  coverage jsonb;
  empty_coverage jsonb;
  wrong_role_allowed boolean;
begin
  insert into auth.users(id, email, raw_user_meta_data) values
    (seeker, 'coverage@example.test', '{}'), (other_seeker, 'other-coverage@example.test', '{}'),
    (recruiter, 'coverage-recruiter@example.test', '{"role":"recruiter"}');
  update public.seeker_profiles set skills = array[' sql ', 'SQL', 'Unlisted'] where user_id = seeker;
  update public.seeker_profiles set skills = array['Python'] where user_id = other_seeker;

  set local role service_role;
  coverage := public.seeker_skill_coverage(seeker, array['Python', 'SQL', 'Excel']);
  empty_coverage := public.seeker_skill_coverage(seeker, array[]::text[]);
  begin
    perform public.seeker_skill_coverage(recruiter, array['SQL']);
    wrong_role_allowed := true;
  exception when insufficient_privilege then
    wrong_role_allowed := false;
  end;
  reset role;

  perform pg_temp.record('coverage matches saved skills case insensitively and keeps catalog order',
    coverage = '{"matched":["SQL"],"missing":["Python","Excel"]}'::jsonb);
  perform pg_temp.record('an empty catalog role has empty coverage',
    empty_coverage = '{"matched":[],"missing":[]}'::jsonb);
  perform pg_temp.record('recruiters cannot compute seeker coverage', not wrong_role_allowed);
  perform pg_temp.record('signed-in clients cannot run coverage for arbitrary owners',
    not has_function_privilege('authenticated', 'public.seeker_skill_coverage(uuid,text[])', 'execute'));
end;
$$;

select case when bool_and(passed) then 'PASS' else 'FAIL' end from coverage_results;
rollback;
