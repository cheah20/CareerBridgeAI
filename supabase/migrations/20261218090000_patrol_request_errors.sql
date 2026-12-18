-- Let patrol ask for a rule when request errors need attention.
-- Apply after 20261110220000_admin_backend.sql.
create or replace function public.notify_patrol_rule_required(duty text)
returns boolean language plpgsql security definer set search_path = '' as $$
begin
  if duty is null or duty not in ('failed', 'stuck', 'approval', 'prep_late', 'request_errors') then
    raise exception 'invalid_duty' using errcode = '23514';
  end if;
  if exists (select 1 from public.admin_standing_rules r join public.profiles p on p.id = r.approved_by
    where r.scope = duty and r.enabled and r.expires_at > clock_timestamp()
      and 'create_incident' = any(r.allowed_action_ids) and p.role = 'admin' and p.account_status = 'active') then return false; end if;
  insert into public.notifications(user_id, kind, title, body, link, duplicate_key)
    select id, 'rule_required', 'A check needs a rule', 'Review standing rules before preparing an incident.',
      '/admin/rules', 'patrol-rule:' || duty from public.profiles where role = 'admin' and account_status = 'active'
    on conflict do nothing;
  return true;
end;
$$;
revoke all on function public.notify_patrol_rule_required(text) from public, anon, authenticated;
grant execute on function public.notify_patrol_rule_required(text) to service_role;
