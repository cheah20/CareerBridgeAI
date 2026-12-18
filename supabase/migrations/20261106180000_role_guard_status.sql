-- Allow agent steps to record a blocked status.
-- Apply after 20261106100000_agents.sql.
alter type public.step_status add value if not exists 'blocked';
