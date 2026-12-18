-- Add stored admin alert states and the mutation that changes them.
-- Apply after 20261110220000_admin_backend.sql.
create table public.admin_alert_states (
  id uuid primary key,
  kind text not null check (kind in ('failed', 'stuck', 'approval', 'prep_late', 'request_errors',
    'preparation_failed', 'registry_missing', 'registry_metrics')),
  observed_at timestamptz,
  status text not null check (status in ('investigating', 'resolved')),
  resolution_category text check (resolution_category in ('fixed', 'mitigated', 'rolled_back', 'transient')),
  updated_at timestamptz not null default clock_timestamp(),
  check ((status = 'resolved') = (resolution_category is not null))
);
alter table public.admin_alert_states enable row level security;
revoke all on public.admin_alert_states from public, anon, authenticated, service_role;
grant select on public.admin_alert_states to service_role;

alter table public.admin_audit_events drop constraint admin_audit_events_event_check;
alter table public.admin_audit_events add constraint admin_audit_events_event_check
  check (event in ('user_disabled', 'user_enabled', 'role_changed', 'bug_triaged',
    'rule_changed', 'rule_used', 'company_reviewed', 'job_reviewed', 'deletion_requested',
    'deletion_cancelled', 'grace_elapsed', 'request_failed', 'request_refused', 'model_deployed',
    'model_rolled_back', 'alert_investigating', 'alert_resolved'));

create function public.change_admin_alert(actor uuid, alert uuid, alert_kind text, observed timestamptz,
  expected text, next_status text, category text)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare prior text;
begin
  perform private.require_actor(actor, 'admin');
  perform pg_advisory_xact_lock(hashtextextended(alert::text, 0));
  select status into prior from public.admin_alert_states where id = alert;
  if expected is distinct from coalesce(prior, 'open') or prior = 'resolved' then
    raise exception 'stale_alert' using errcode = '40001';
  end if;
  if prior = next_status then return jsonb_build_object('saved', true); end if;
  insert into public.admin_alert_states(id, kind, observed_at, status, resolution_category)
    values (alert, alert_kind, observed, next_status, category)
  on conflict (id) do update set status = excluded.status,
    resolution_category = excluded.resolution_category, updated_at = clock_timestamp();
  insert into public.admin_audit_events(actor_id, target_id, event)
    values (actor, alert, case next_status when 'resolved' then 'alert_resolved' else 'alert_investigating' end);
  return jsonb_build_object('saved', true);
end;
$$;
revoke all on function public.change_admin_alert(uuid, uuid, text, timestamptz, text, text, text)
  from public, anon, authenticated;
grant execute on function public.change_admin_alert(uuid, uuid, text, timestamptz, text, text, text) to service_role;
