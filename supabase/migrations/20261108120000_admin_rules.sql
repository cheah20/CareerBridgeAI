-- Add standing rule and rule event tables with admin read policies.
-- Backend writes rules and records an audit event for each change.
-- Apply after 20261108100000_active_accounts_only.sql.
create table public.admin_standing_rules (
  id uuid primary key default gen_random_uuid(),
  version integer not null default 1 check (version > 0),
  enabled boolean not null default false,
  scope text not null check (scope in ('stuck', 'failed', 'approval', 'candidate', 'role_guard', 'request_errors', 'data_size')),
  allowed_action_ids text[] not null default '{}' check (allowed_action_ids <@ array['create_incident']::text[]),
  expires_at timestamptz,
  approved_by uuid references public.profiles(id),
  approved_at timestamptz,
  check (not enabled or (expires_at is not null and approved_by is not null and approved_at is not null))
);

create table public.admin_rule_events (
  id uuid primary key default gen_random_uuid(),
  rule_id uuid not null references public.admin_standing_rules(id),
  version integer not null check (version > 0),
  event text not null check (event in ('created', 'enabled', 'edited', 'revoked')),
  actor_id uuid not null references public.profiles(id),
  created_at timestamptz not null default now(),
  snapshot jsonb not null,
  unique (rule_id, version)
);

alter table public.admin_standing_rules enable row level security;
alter table public.admin_rule_events enable row level security;

create policy "Admins read standing rules" on public.admin_standing_rules
  for select to authenticated using ((select private.is_admin()));
create policy "Admins read rule events" on public.admin_rule_events
  for select to authenticated using ((select private.is_admin()));

create policy "Active accounts only" on public.admin_standing_rules as restrictive for all to authenticated
  using ((select private.is_active())) with check ((select private.is_active()));
create policy "Active accounts only" on public.admin_rule_events as restrictive for all to authenticated
  using ((select private.is_active())) with check ((select private.is_active()));

revoke all on public.admin_standing_rules, public.admin_rule_events from anon, authenticated;
grant select on public.admin_standing_rules, public.admin_rule_events to authenticated;
grant all on public.admin_standing_rules, public.admin_rule_events to service_role;
