-- Proves seeker profile details save fields, languages and open-to-work state safely.
-- Run this check only on a disposable migration replay.
begin;
create temporary table details_results(test text, passed boolean) on commit drop;
create function pg_temp.record(test text, passed boolean) returns void language plpgsql as $$
begin
  insert into details_results values (test, coalesce(passed, false));
  raise notice '%: %', case when coalesce(passed, false) then 'ok' else 'WRONG' end, test;
end;
$$;

do $$
declare
  seeker uuid := gen_random_uuid();
  recruiter uuid := gen_random_uuid();
  blocked boolean;
begin
  insert into auth.users(id, email, raw_user_meta_data) values
    (seeker, 'details@example.test', '{}'), (recruiter, 'details-recruiter@example.test', '{"role":"recruiter"}');
  perform pg_temp.record('new profiles start with empty details and not open to work', exists (
    select 1 from public.seeker_profiles where user_id = seeker
      and language_levels = '[]'::jsonb and certifications = '[]'::jsonb and open_to_work = false));
  set local role service_role;
  perform public.save_seeker_profile(seeker, '{
    "language_levels":[{"name":"Malay","level":"Native"},{"name":"English","level":"Professional"}],
    "certifications":[{"name":"AWS Certified Cloud Practitioner","issuer":"Amazon","year":2025}],
    "open_to_work":true}');
  reset role;
  perform pg_temp.record('language levels store names and levels in sync', exists (
    select 1 from public.seeker_profiles where user_id = seeker
      and languages = array['Malay', 'English']
      and language_levels = '[{"name":"Malay","level":"Native"},{"name":"English","level":"Professional"}]'::jsonb));
  perform pg_temp.record('certifications and open-to-work are saved', exists (
    select 1 from public.seeker_profiles where user_id = seeker
      and certifications = '[{"name":"AWS Certified Cloud Practitioner","issuer":"Amazon","year":2025}]'::jsonb
      and open_to_work));
  set local role service_role;
  perform public.save_seeker_profile(seeker, '{"headline":"Analyst"}');
  reset role;
  perform pg_temp.record('unselected fields stay unchanged', exists (
    select 1 from public.seeker_profiles where user_id = seeker
      and headline = 'Analyst' and open_to_work and cardinality(languages) = 2));
  set local role service_role;
  perform public.save_seeker_profile(seeker, '{"languages":["English"]}');
  reset role;
  perform pg_temp.record('name-only language updates keep only matching levels', exists (
    select 1 from public.seeker_profiles where user_id = seeker
      and languages = array['English']
      and language_levels = '[{"name":"English","level":"Professional"}]'::jsonb));
  begin
    set local role service_role;
    perform public.save_seeker_profile(seeker, '{"language_levels":{"name":"Malay"}}');
    blocked := false;
  exception when check_violation then blocked := true; end;
  reset role;
  perform pg_temp.record('non-array details are refused', blocked);
  begin
    set local role service_role;
    perform public.save_seeker_profile(recruiter, '{"open_to_work":true}');
    blocked := false;
  exception when insufficient_privilege then blocked := true; end;
  reset role;
  perform pg_temp.record('recruiters cannot save seeker details', blocked);
  perform pg_temp.record('signed-in clients cannot call the save function',
    not has_function_privilege('authenticated', 'public.save_seeker_profile(uuid,jsonb)', 'execute'));
end;
$$;

do $$
declare failed integer; total integer;
begin
  select count(*) filter (where not passed), count(*) into failed, total from details_results;
  if failed > 0 then raise exception 'FAIL: % of % checks WRONG', failed, total; end if;
  raise notice 'PASS: % checks ok; rolling back fixtures', total;
end;
$$;
rollback;
