-- Record each report export in the audit log and as a brain event.
-- Apply after 20261231120000_job_reports.sql.
alter table public.admin_audit_events drop constraint admin_audit_events_event_check;
alter table public.admin_audit_events add constraint admin_audit_events_event_check
  check (event in ('user_disabled', 'user_enabled', 'role_changed', 'bug_triaged',
    'rule_changed', 'rule_used', 'company_reviewed', 'job_reviewed', 'deletion_requested',
    'deletion_cancelled', 'grace_elapsed', 'request_failed', 'request_refused', 'model_deployed',
    'model_rolled_back', 'alert_investigating', 'alert_resolved', 'super_admin_bootstrapped',
    'admin_created', 'admin_reset', 'admin_unlocked', 'admin_locked', 'admin_onboarded',
    'job_taken_down', 'job_restored', 'job_reports_dismissed', 'report_exported'));

create function public.record_export(actor uuid, kind text, row_count integer, company uuid default null)
returns void language plpgsql security definer set search_path = '' as $$
begin
  if kind not in ('users', 'companies', 'jobs', 'applications', 'ai_usage', 'job_reports', 'company_applicants')
    or row_count is null or row_count < 0 then
    raise exception 'invalid_export' using errcode = '23514';
  end if;
  if kind = 'company_applicants' then
    perform private.require_recruiter(actor, company);
  else
    perform private.require_actor(actor, 'admin');
    insert into public.admin_audit_events(actor_id, event, note) values (actor, 'report_exported', kind);
  end if;
  insert into public.domain_events(type, entity_id, user_id, payload, processed_at)
    values ('report_exported', company, actor, jsonb_build_object('kind', kind, 'rows', row_count), clock_timestamp());
end;
$$;

revoke all on function public.record_export(uuid, text, integer, uuid) from public, anon, authenticated;
grant execute on function public.record_export(uuid, text, integer, uuid) to service_role;
