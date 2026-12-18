-- Proves the coach restore index exists and agent_runs keeps row security enabled.
-- Run this check only on a disposable migration replay.
begin;
do $$
begin
  if not exists (
    select 1 from pg_indexes
    where schemaname = 'public' and tablename = 'agent_runs'
      and indexname = 'agent_runs_coach_analysis_started'
      and indexdef like '%owner_id, source_analysis_id, started_at DESC, id DESC%'
      and indexdef like '%career_coach%'
  ) then
    raise exception 'coach restore index missing';
  end if;
  if not exists (
    select 1 from pg_class c join pg_namespace n on n.oid = c.relnamespace
    where n.nspname = 'public' and c.relname = 'agent_runs' and c.relrowsecurity
  ) then
    raise exception 'coach runs need row security';
  end if;
end;
$$;
rollback;
