-- Proves backup_counts reports exact table rows and storage objects and catches missing data.
-- Run this check only on a disposable migration replay.
\set ON_ERROR_STOP on
begin;

create temp table result (name text, got boolean);
grant insert on result to service_role;

create table public.backup_check_probe (id integer);
insert into public.backup_check_probe values (1), (2);
insert into storage.buckets(id, name, public) values ('backup-check-probe', 'backup-check-probe', false);
insert into storage.objects(bucket_id, name) values ('backup-check-probe', 'sample.txt');

set role service_role;
insert into result values
  ('exact table count', (public.backup_counts() #>> '{tables,public.backup_check_probe}')::bigint = 2),
  ('exact object count', (public.backup_counts() #>> '{storage_objects,backup-check-probe}')::bigint = 1);
reset role;

insert into result values
  ('storage count matches metadata', (public.backup_counts()->'storage_objects') =
    (select coalesce(jsonb_object_agg(b.id, (select count(*) from storage.objects o where o.bucket_id = b.id)), '{}'::jsonb)
      from storage.buckets b));

insert into result values
  ('guests cannot count', not has_function_privilege('anon', 'public.backup_counts()', 'execute')),
  ('signed in users cannot count', not has_function_privilege('authenticated', 'public.backup_counts()', 'execute'));

delete from public.backup_check_probe where id = 2;
insert into result values
  ('counterexample detects missing row', (public.backup_counts() #>> '{tables,public.backup_check_probe}')::bigint <> 2);
delete from storage.objects where bucket_id = 'backup-check-probe';
insert into result values
  ('counterexample detects missing object', (public.backup_counts() #>> '{storage_objects,backup-check-probe}')::bigint <> 1),
  ('empty bucket remains visible', (public.backup_counts() #>> '{storage_objects,backup-check-probe}')::bigint = 0);

grant execute on function public.backup_counts() to authenticated;
insert into result values
  ('counterexample detects exposed counts', has_function_privilege('authenticated', 'public.backup_counts()', 'execute'));
revoke execute on function public.backup_counts() from authenticated;

select name, case when got then 'ok' else 'WRONG' end as check from result;
select case when bool_and(got) then 'PASS' else 'FAIL' end as backup_counts from result;
rollback;
