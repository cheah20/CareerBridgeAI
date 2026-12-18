-- Add a backend function returning table and storage row counts for backups.
-- Apply after 20261015220000_initial_schema.sql.
create function public.backup_counts()
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  t record;
  n bigint;
  tables jsonb := '{}'::jsonb;
  objects jsonb;
begin
  for t in
    select schemaname, tablename from pg_catalog.pg_tables
    where schemaname in ('public', 'auth') order by schemaname, tablename
  loop
    execute format('select count(*) from %I.%I', t.schemaname, t.tablename) into n;
    tables := tables || jsonb_build_object(t.schemaname || '.' || t.tablename, n);
  end loop;
  select coalesce(jsonb_object_agg(b.id, (select count(*) from storage.objects o where o.bucket_id = b.id)), '{}'::jsonb)
    into objects from storage.buckets b;
  return jsonb_build_object('tables', tables, 'storage_objects', objects);
end;
$$;

revoke all on function public.backup_counts() from public, anon, authenticated;
grant execute on function public.backup_counts() to service_role;
