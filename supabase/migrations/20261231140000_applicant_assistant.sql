-- Add the recruiter applicant assistant as an agent kind and record each answer as a finished run.
-- Apply after 20261231130000_report_exports.sql.
alter type public.agent_kind add value if not exists 'applicant_assistant';

-- Only ids, steps and counts are kept; the question and answer text are never stored.
create function public.record_assistant_run(actor uuid, company uuid, application uuid, ok boolean,
  steps jsonb, model_calls integer, tokens integer, started timestamptz)
returns uuid language plpgsql security definer set search_path = '' as $$
declare run uuid;
begin
  perform private.require_recruiter(actor, company);
  perform 1 from public.applications a join public.jobs j on j.id = a.job_id
    where a.id = application and j.company_id = company;
  if not found then raise exception 'application_missing' using errcode = '42501'; end if;
  if jsonb_typeof(steps) <> 'array' or jsonb_array_length(steps) > 10 or model_calls < 0 or tokens < 0 then
    raise exception 'invalid_run' using errcode = '23514';
  end if;
  insert into public.agent_runs(agent, owner_id, goal, application_id, status, steps_used, tokens_used,
      model_calls, context, started_at, finished_at)
    values ('applicant_assistant', actor, 'Answer a recruiter question about one application', application,
      case when ok then 'done'::public.run_status else 'failed'::public.run_status end,
      jsonb_array_length(steps), tokens, model_calls,
      jsonb_build_object('steps', steps, 'tokens_used', tokens),
      least(coalesce(started, clock_timestamp()), clock_timestamp()), clock_timestamp())
    returning id into run;
  return run;
end;
$$;

revoke all on function public.record_assistant_run(uuid, uuid, uuid, boolean, jsonb, integer, integer, timestamptz)
  from public, anon, authenticated;
grant execute on function public.record_assistant_run(uuid, uuid, uuid, boolean, jsonb, integer, integer, timestamptz)
  to service_role;
