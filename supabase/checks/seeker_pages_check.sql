-- Proves seeker profile patches, step progress, role guards and row security work.
-- Run this check only on a disposable migration replay.
begin;
create temporary table page_results(test text, passed boolean) on commit drop;
create function pg_temp.record(test text, passed boolean) returns void language plpgsql as $$
begin
  insert into page_results values (test, coalesce(passed, false));
  raise notice '%: %', case when coalesce(passed, false) then 'ok' else 'WRONG' end, test;
end;
$$;

do $$
declare
  a uuid := gen_random_uuid(); b uuid := gen_random_uuid(); c uuid := gen_random_uuid();
  m uuid := gen_random_uuid(); blocked boolean; n integer;
begin
  insert into auth.users(id, email, raw_user_meta_data) values
    (a, 'pages-a@example.test', '{}'), (b, 'pages-b@example.test', '{}'),
    (c, 'pages-c@example.test', '{"role":"recruiter"}');
  insert into public.missions(id, owner_id, goal, target_role) values (m, a, 'Learn SQL', 'Analyst');
  insert into public.mission_steps(mission_id, n, task) values (m, 1, 'Build a query');
  set local role service_role;
  perform public.save_seeker_profile(a, '{"headline":"Graduate","skills":["SQL"],"languages":["Malay"]}');
  perform public.save_seeker_profile(a, '{"headline":"Analyst"}');
  reset role;
  perform pg_temp.record('patch keeps unselected fields', exists (
    select 1 from public.seeker_profiles where user_id = a and headline = 'Analyst' and skills = array['SQL'] and languages = array['Malay']));
  perform pg_temp.record('other profile stays unchanged', exists (
    select 1 from public.seeker_profiles where user_id = b and headline is null and languages = array[]::text[]));
  begin
    set local role service_role;
    perform public.complete_mission_step(b, m, 1, 1);
    blocked := false;
  exception when insufficient_privilege then blocked := true; end;
  reset role;
  perform pg_temp.record('foreign owner cannot complete a step', blocked);
  begin
    set local role service_role;
    perform public.complete_mission_step(a, m, 1, 2);
    blocked := false;
  exception when serialization_failure then blocked := true; end;
  reset role;
  perform pg_temp.record('stale progress is refused', blocked and exists (
    select 1 from public.mission_steps where mission_id = m and status = 'todo'));
  set local role service_role;
  perform public.complete_mission_step(a, m, 1, 1);
  reset role;
  perform pg_temp.record('step completion advances only progress version', exists (
    select 1 from public.missions where id = m and steps_version = 2 and version = 1));
  perform pg_temp.record('step completion records time', exists (
    select 1 from public.mission_steps where mission_id = m and status = 'done' and done_at is not null));
  begin
    set local role service_role;
    perform public.complete_mission_step(a, m, 9, 2);
    blocked := false;
  exception when check_violation then blocked := true; end;
  reset role;
  perform pg_temp.record('missing step does not advance version', blocked and exists (
    select 1 from public.missions where id = m and steps_version = 2));
  begin
    set local role service_role;
    perform public.save_seeker_profile(c, '{"headline":"Not a seeker"}');
    blocked := false;
  exception when insufficient_privilege then blocked := true; end;
  reset role;
  perform pg_temp.record('wrong role cannot save a seeker profile', blocked);
  update public.profiles set account_status = 'disabled' where id = a;
  begin
    set local role service_role;
    perform public.complete_mission_step(a, m, 1, 2);
    blocked := false;
  exception when insufficient_privilege then blocked := true; end;
  reset role;
  perform pg_temp.record('inactive owner cannot complete steps', blocked);
  perform pg_temp.record('authenticated cannot call service mutations',
    not has_function_privilege('authenticated', 'public.save_seeker_profile(uuid,jsonb)', 'execute')
    and not has_function_privilege('authenticated', 'public.complete_mission_step(uuid,uuid,integer,integer)', 'execute'));
  perform set_config('request.jwt.claims', json_build_object('sub', b, 'role', 'authenticated')::text, true);
  perform set_config('request.jwt.claim.sub', b::text, true);
  set local role authenticated;
  select count(*) into n from public.mission_steps where mission_id = m;
  reset role;
  perform pg_temp.record('RLS hides foreign mission steps', n = 0);
  set local role authenticated;
  select count(*) into n from public.seeker_profiles where user_id = a and cardinality(languages) > 0;
  reset role;
  perform pg_temp.record('RLS hides foreign profile languages', n = 0);
end;
$$;

do $$
declare failed integer; total integer;
begin
  select count(*) filter (where not passed), count(*) into failed, total from page_results;
  if failed > 0 then raise exception 'FAIL: % of % checks WRONG', failed, total; end if;
  raise notice 'PASS: % checks ok; rolling back fixtures', total;
end;
$$;
rollback;
