-- Handle request error duties when applying admin standing rules.
-- Apply after 20261112100000_helper_digest.sql.
create or replace function public.apply_admin_rule(rule uuid, expected_version integer, source uuid, source_version integer, duty text)
returns boolean language plpgsql security definer set search_path = '' as $$
declare r public.admin_standing_rules; wrote integer;
begin
  select * into r from public.admin_standing_rules where id = rule for update;
  if not found or r.version is distinct from expected_version or not r.enabled
    or r.expires_at is null or r.expires_at <= clock_timestamp() or r.scope is distinct from duty
    or not ('create_incident' = any(r.allowed_action_ids)) then return false; end if;
  perform 1 from public.profiles where id = r.approved_by and role = 'admin' and account_status = 'active' for share;
  if not found then return false; end if;
  if duty in ('failed', 'stuck', 'approval') then
    perform 1 from public.agent_runs where id = source and version = apply_admin_rule.source_version
      and ((duty = 'failed' and status = 'failed') or
        (duty = 'stuck' and status = 'running' and updated_at < clock_timestamp() - interval '10 minutes') or
        (duty = 'approval' and status = 'paused_for_approval' and updated_at < clock_timestamp() - interval '1 day')) for share;
  elsif duty = 'prep_late' then
    perform 1 from public.agent_tasks where id = source and attempts = apply_admin_rule.source_version
      and state in ('pending', 'running') and next_at < clock_timestamp() - interval '45 minutes' for share;
  elsif duty = 'request_errors' then
    perform 1 from public.admin_audit_events where id = source and event = 'request_failed'
      and apply_admin_rule.source_version = 1
      and created_at >= clock_timestamp() - interval '10 minutes' for share;
  else return false;
  end if;
  if not found or r.expires_at <= clock_timestamp() then return false; end if;
  insert into public.admin_audit_events(rule_id, rule_version, target_id, source_version, event)
    values (rule, r.version, source, apply_admin_rule.source_version, 'rule_used') on conflict do nothing;
  get diagnostics wrote = row_count;
  return wrote = 1;
end;
$$;
