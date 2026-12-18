-- Proves outside listings deduplicate, expire, trim and remain read-only for seekers.
-- Run this check only on a disposable migration replay.
begin;
create temporary table external_results(test text, passed boolean) on commit drop;
create function pg_temp.record(test text, passed boolean) returns void language plpgsql as $$
begin
  insert into external_results values (test, coalesce(passed, false));
  raise notice '%: %', case when coalesce(passed, false) then 'ok' else 'WRONG' end, test;
end;
$$;

do $$
declare
  seeker uuid := gen_random_uuid();
  recruiter uuid := gen_random_uuid();
  first_seen_before timestamptz;
  result jsonb;
  seen integer;
  wrote boolean;
begin
  insert into auth.users(id, email, raw_user_meta_data) values
    (seeker, 'outside-seeker@example.test', '{}'),
    (recruiter, 'outside-recruiter@example.test', '{"role":"recruiter"}');
  delete from public.external_jobs;

  set local role service_role;
  perform public.save_external_jobs('[
    {"source":"jooble","source_id":"1","url":"https://jooble.org/desc/1","title":"Data Analyst","skills":["SQL"]},
    {"source":"jooble","source_id":"2","url":"https://jooble.org/desc/2","title":"Chef"},
    {"source":"jooble","source_id":"5","url":"https://jooble.org/desc/5","title":"Teacher"}]');
  reset role;
  update public.external_jobs set first_seen = now() - interval '1 day', last_seen = now() - interval '1 day'
    where source_id = '1';
  update public.external_jobs set last_seen = now() - interval '15 days' where source_id = '2';
  update public.external_jobs set last_seen = now() - interval '2 days' where source_id = '5';
  select first_seen into first_seen_before from public.external_jobs where source_id = '1';

  set local role service_role;
  result := public.save_external_jobs('[
    {"source":"jooble","source_id":"1","url":"https://jooble.org/desc/1","title":"Senior Data Analyst"},
    {"source":"jooble","source_id":"3","url":"https://jooble.org/desc/3","title":"Accountant"},
    {"source":"jooble","source_id":"4","url":"https://jooble.org/desc/4","title":"Nurse"}]', 3);
  reset role;

  perform pg_temp.record('a listing seen again keeps one row and its first sighting',
    (select count(*) = 1 and min(first_seen) = first_seen_before and min(title) = 'Senior Data Analyst'
     and min(last_seen) > now() - interval '1 minute' from public.external_jobs where source_id = '1'));
  perform pg_temp.record('listings not seen for 14 days are removed',
    not exists (select 1 from public.external_jobs where source_id = '2'));
  perform pg_temp.record('the cap drops the oldest rows first', (select count(*) = 3 from public.external_jobs)
    and not exists (select 1 from public.external_jobs where source_id = '5'));
  perform pg_temp.record('the result counts each step', result->>'expired' = '1' and result->>'trimmed' = '1');

  perform set_config('request.jwt.claim.sub', seeker::text, true);
  set local role authenticated;
  select count(*) into seen from public.external_jobs;
  begin
    insert into public.external_jobs(source, source_id, url, title) values ('jooble', '9', 'https://x.test', 'Fake');
    wrote := true;
  exception when insufficient_privilege then
    wrote := false;
  end;
  reset role;
  perform pg_temp.record('a seeker reads outside listings', seen = 3);
  perform pg_temp.record('a seeker cannot write outside listings', not wrote);
  perform set_config('request.jwt.claim.sub', recruiter::text, true);
  set local role authenticated;
  select count(*) into seen from public.external_jobs;
  reset role;
  perform pg_temp.record('a recruiter sees no outside listings', seen = 0);

  perform pg_temp.record('browsers cannot save listings',
    not has_function_privilege('authenticated', 'public.save_external_jobs(jsonb,integer)', 'execute'));
  perform pg_temp.record('guests cannot read listings', not has_table_privilege('anon', 'public.external_jobs', 'select'));
end;
$$;

select test, case when passed then 'ok' else 'WRONG' end as result from external_results order by test;
select case when bool_and(passed) then 'PASS' else 'FAIL' end from external_results;
rollback;
