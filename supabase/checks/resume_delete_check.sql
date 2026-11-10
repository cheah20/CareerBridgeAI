-- run on a disposable migration replay
begin;
create temporary table delete_results(test text, passed boolean) on commit drop;
create function pg_temp.record(test text, passed boolean) returns void language plpgsql as $$
begin
  insert into delete_results values (test, coalesce(passed, false));
  raise notice '%: %', case when coalesce(passed, false) then 'ok' else 'WRONG' end, test;
end;
$$;
do $$
declare
  a uuid := gen_random_uuid(); b uuid := gen_random_uuid();
  r public.resumes; analysis uuid; coach uuid; mission uuid; blocked boolean;
begin
  insert into auth.users(id, email, raw_user_meta_data) values
    (a, 'delete-a@example.test', '{}'), (b, 'delete-b@example.test', '{}');
  set local role service_role;
  r := public.reserve_resume(a, 'example.pdf', 'application/pdf', 100);
  perform public.complete_resume_upload(a, r.id);
  reset role;
  insert into public.resume_analyses(owner_id, resume_id, target_role, level, state)
    values (a, r.id, 'analyst', 'entry', 'completed') returning id into analysis;
  insert into public.agent_runs(agent, owner_id, source_analysis_id, source_version)
    values ('career_coach', a, analysis, 1) returning id into coach;
  begin
    delete from public.resumes where id = r.id;
    blocked := false;
  exception when foreign_key_violation then blocked := true; end;
  perform pg_temp.record('existing foreign keys block deletion for a coach run', blocked);
  begin
    set local role service_role;
    perform public.delete_seeker_resume(a, r.id);
    blocked := false;
  exception when foreign_key_violation then blocked := sqlerrm = 'resume_in_use'; end;
  reset role;
  perform pg_temp.record('coach dependency returns a stable reason', blocked);
  insert into public.missions(owner_id, goal, target_role, source_analysis_id, source_version)
    values (a, 'Learn SQL', 'analyst', analysis, 1) returning id into mission;
  delete from public.agent_runs where id = coach;
  begin
    set local role service_role;
    perform public.delete_seeker_resume(a, r.id);
    blocked := false;
  exception when foreign_key_violation then blocked := sqlerrm = 'resume_in_use'; end;
  reset role;
  perform pg_temp.record('mission alone protects its source', blocked and
    exists (select 1 from public.resumes where id = r.id) and
    exists (select 1 from public.resume_analyses where id = analysis) and
    exists (select 1 from public.missions where id = mission));
  set local role service_role;
  blocked := not public.delete_seeker_resume(b, r.id);
  reset role;
  perform pg_temp.record('foreign owner cannot delete', blocked);
  delete from public.missions where id = mission;
  set local role service_role;
  blocked := public.delete_seeker_resume(a, r.id);
  reset role;
  perform pg_temp.record('unused resume can be deleted', blocked);
  set local role service_role;
  blocked := not public.delete_seeker_resume(a, r.id);
  reset role;
  perform pg_temp.record('repeat delete reports missing', blocked);
  perform pg_temp.record('unused analyses cascade', not exists (
    select 1 from public.resume_analyses where id = analysis));
  perform pg_temp.record('mutation is backend only',
    not has_function_privilege('authenticated', 'public.delete_seeker_resume(uuid,uuid)', 'execute') and
    not has_function_privilege('anon', 'public.delete_seeker_resume(uuid,uuid)', 'execute'));
end;
$$;
do $$
declare failed integer; total integer;
begin
  select count(*) filter (where not passed), count(*) into failed, total from delete_results;
  if failed > 0 then raise exception 'FAIL: % of % checks WRONG', failed, total; end if;
  raise notice 'PASS: % checks ok; rolling back fixtures', total;
end;
$$;
rollback;
