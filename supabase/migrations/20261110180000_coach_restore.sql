create index agent_runs_coach_analysis_started
  on public.agent_runs (owner_id, source_analysis_id, started_at desc, id desc)
  where agent = 'career_coach';
