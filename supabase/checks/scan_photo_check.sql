-- Proves removed resume photos stay hidden and present photos remain owner-only.
-- Run this check only on a disposable migration replay.
begin;
create temporary table scan_results(test text, passed boolean) on commit drop;
grant insert on pg_temp.scan_results to authenticated;
create function pg_temp.record(test text, passed boolean) returns void language plpgsql as $$
begin
  insert into scan_results values (test, coalesce(passed, false));
  raise notice '%: %', case when coalesce(passed, false) then 'ok' else 'WRONG' end, test;
end;
$$;
do $$
declare a uuid := gen_random_uuid(); b uuid := gen_random_uuid(); r public.resumes;
begin
  insert into auth.users(id, email, raw_user_meta_data) values
    (a, 'scan-a@example.test', '{}'), (b, 'scan-b@example.test', '{}');
  set local role service_role;
  r := public.reserve_resume(a, 'photo.png', 'image/png', 100);
  perform public.complete_resume_upload(a, r.id);
  reset role;
  insert into storage.objects(bucket_id, name) values ('resumes', r.storage_path);
  perform set_config('request.jwt.claim.sub', a::text, true);
  set local role authenticated;
  perform pg_temp.record('owner can read the present photo', exists (select 1 from storage.objects where name = r.storage_path));
  reset role;
  perform pg_temp.record('present photo is available to its owner', private.resume_file_available(r.storage_path));
  perform set_config('request.jwt.claim.sub', b::text, true);
  perform pg_temp.record('present photo is unavailable to another seeker', not private.resume_file_available(r.storage_path));
  update public.resumes set parsed_data = '{"file_removed":true}' where id = r.id;
  perform set_config('request.jwt.claim.sub', a::text, true);
  perform pg_temp.record('removed photo is unavailable to its owner', not private.resume_file_available(r.storage_path));
  set local role authenticated;
  perform pg_temp.record('storage hides the removed photo from its owner', not exists (select 1 from storage.objects where name = r.storage_path));
  reset role;
  perform pg_temp.record('storage policy enforces removal', exists (
    select 1 from pg_policies where schemaname = 'storage' and tablename = 'objects'
      and policyname = 'Removed resume files stay private' and permissive = 'RESTRICTIVE'));
end;
$$;
select case when bool_and(passed) then 'PASS' else 'FAIL' end as result from scan_results;
rollback;
