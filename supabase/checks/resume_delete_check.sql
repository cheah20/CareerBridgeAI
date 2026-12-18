-- Proves resume deletion detaches coach links, cascades unused analyses and frees expired uploads.
-- Run this check only on a disposable migration replay.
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
  r public.resumes; analysis uuid; coach uuid; mission uuid; blocked boolean; stale uuid;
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
  insert into public.missions(owner_id, goal, target_role, source_analysis_id, source_version)
    values (a, 'Learn SQL', 'analyst', analysis, 1) returning id into mission;
  set local role service_role;
  blocked := not public.delete_seeker_resume(b, r.id);
  reset role;
  perform pg_temp.record('foreign owner cannot delete', blocked);
  set local role service_role;
  blocked := public.delete_seeker_resume(a, r.id);
  reset role;
  perform pg_temp.record('a resume used by a coach run and a plan can be deleted', blocked);
  perform pg_temp.record('the coach run stays and loses only its link', exists (
    select 1 from public.agent_runs where id = coach and source_analysis_id is null and owner_id = a));
  perform pg_temp.record('the saved plan stays and loses only its link', exists (
    select 1 from public.missions where id = mission and source_analysis_id is null and owner_id = a));
  set local role service_role;
  blocked := not public.delete_seeker_resume(a, r.id);
  reset role;
  perform pg_temp.record('repeat delete reports missing', blocked);
  perform pg_temp.record('unused analyses cascade', not exists (
    select 1 from public.resume_analyses where id = analysis));
  insert into public.resumes(owner_id, file_name, mime_type, file_size_bytes)
    values (a, 'stale.pdf', 'application/pdf', 100) returning id into stale;
  update public.resumes set created_at = now() - interval '2 hours' where id = stale;
  insert into public.resumes(owner_id, file_name, mime_type, file_size_bytes)
    select a, 'r' || i || '.pdf', 'application/pdf', 100 from generate_series(1, 5) i;
  perform pg_temp.record('an unfinished upload older than an hour frees its slot',
    not exists (select 1 from public.resumes where id = stale)
    and (select count(*) from public.resumes where owner_id = a) = 5);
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
