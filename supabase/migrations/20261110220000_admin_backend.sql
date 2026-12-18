-- Add the admin audit log, bug reports and admin backend actions.
-- Add reminder settings, notification keys and maintenance helpers.
-- Apply after 20261110210000_recruiter_backend.sql.
create table public.admin_audit_events (
  id uuid primary key default gen_random_uuid(),
  actor_id uuid,
  target_id uuid,
  event text not null check (event in ('user_disabled', 'user_enabled', 'role_changed', 'bug_triaged',
    'rule_changed', 'rule_used', 'company_reviewed', 'job_reviewed', 'deletion_requested', 'deletion_cancelled', 'grace_elapsed')),
  rule_id uuid references public.admin_standing_rules(id),
  rule_version integer,
  source_version integer,
  created_at timestamptz not null default clock_timestamp()
);
create unique index admin_rule_execution_key on public.admin_audit_events(rule_id, rule_version, target_id, source_version)
  where event = 'rule_used';
create table public.bug_reports (
  id uuid primary key default gen_random_uuid(),
  owner_id uuid not null references public.profiles(id),
  severity text not null check (severity in ('low', 'medium', 'high', 'critical')),
  description text not null check (length(trim(description)) between 1 and 4000),
  status text not null default 'open' check (status in ('open', 'investigating', 'resolved', 'closed')),
  created_at timestamptz not null default clock_timestamp()
);
alter table public.admin_audit_events enable row level security;
alter table public.bug_reports enable row level security;
create policy "Active admins read audit events" on public.admin_audit_events for select to authenticated
  using (private.is_active() and private.is_admin());
create policy "Owners and active admins read reports" on public.bug_reports for select to authenticated
  using (private.is_active() and (owner_id = auth.uid() or private.is_admin()));
revoke all on public.admin_audit_events, public.bug_reports from public, anon, authenticated, service_role;
grant select on public.admin_audit_events, public.bug_reports to authenticated;
grant select, insert on public.admin_audit_events to service_role;
grant select, insert, update on public.bug_reports to service_role;

create function private.immutable_admin_event()
returns trigger language plpgsql set search_path = '' as $$
begin
  raise exception 'immutable_event' using errcode = '42501';
end;
$$;
create trigger immutable_admin_audit before update or delete on public.admin_audit_events
  for each row execute function private.immutable_admin_event();
create trigger immutable_rule_event before update or delete on public.admin_rule_events
  for each row execute function private.immutable_admin_event();
revoke update, delete, truncate on public.admin_rule_events from service_role;
revoke truncate on public.admin_audit_events from service_role;

create function private.require_active_account(actor uuid)
returns void language plpgsql security definer set search_path = '' as $$
begin
  perform 1 from public.profiles where id = actor and account_status = 'active' for update;
  if not found then raise exception 'actor_refused' using errcode = '42501'; end if;
end;
$$;

create function public.admin_change_user(actor uuid, target uuid, action text, new_role public.user_role default null)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare p public.profiles;
begin
  perform private.require_actor(actor, 'admin');
  select * into p from public.profiles where id = target for update;
  if not found then raise exception 'user_missing' using errcode = '42501'; end if;
  if target = actor then raise exception 'self_change_refused' using errcode = '23514'; end if;
  if action = 'disable' then
    update public.profiles set account_status = 'disabled' where id = target;
  elsif action = 'enable' and p.deletion_requested_at is null then
    update public.profiles set account_status = 'active' where id = target;
  elsif action = 'role' and new_role is not null then
    update public.profiles set role = new_role where id = target;
    if new_role = 'job_seeker' then
      insert into public.seeker_profiles(user_id) values (target) on conflict do nothing;
    end if;
  else raise exception 'invalid_user_change' using errcode = '23514';
  end if;
  insert into public.admin_audit_events(actor_id, target_id, event)
    values (actor, target, case action when 'disable' then 'user_disabled' when 'enable' then 'user_enabled' else 'role_changed' end);
  return jsonb_build_object('id', target, 'saved', true);
end;
$$;

create function public.file_bug_report(actor uuid, severity text, description text)
returns public.bug_reports language plpgsql security definer set search_path = '' as $$
declare r public.bug_reports;
begin
  perform private.require_active_account(actor);
  insert into public.bug_reports(owner_id, severity, description) values (actor, severity, description) returning * into r;
  return r;
end;
$$;

create function public.triage_bug_report(actor uuid, report uuid, new_status text)
returns public.bug_reports language plpgsql security definer set search_path = '' as $$
declare r public.bug_reports;
begin
  perform private.require_actor(actor, 'admin');
  update public.bug_reports set status = new_status where id = report returning * into r;
  if not found then raise exception 'report_missing' using errcode = '42501'; end if;
  insert into public.admin_audit_events(actor_id, target_id, event) values (actor, report, 'bug_triaged');
  return r;
end;
$$;

create function public.edit_admin_rule(actor uuid, rule uuid, expected_version integer,
  duty text, enabled boolean, actions text[], expiry timestamptz)
returns public.admin_standing_rules language plpgsql security definer set search_path = '' as $$
declare r public.admin_standing_rules; prior integer := 0;
begin
  perform private.require_actor(actor, 'admin');
  perform pg_advisory_xact_lock(hashtextextended(rule::text, 0));
  select * into r from public.admin_standing_rules where id = rule for update;
  if found then prior := r.version; end if;
  if expected_version is distinct from prior then raise exception 'stale_rule' using errcode = '40001'; end if;
  if enabled is null or actions is null or (enabled and (expiry is null or expiry <= clock_timestamp() or prior = 0)) then
    raise exception 'invalid_rule' using errcode = '23514';
  end if;
  insert into public.admin_standing_rules(id, version, scope, enabled, allowed_action_ids, expires_at, approved_by, approved_at)
    values (rule, prior + 1, duty, enabled, actions, expiry, case when enabled then actor end,
      case when enabled then clock_timestamp() end)
    on conflict (id) do update set version = excluded.version, scope = excluded.scope,
      enabled = excluded.enabled, allowed_action_ids = excluded.allowed_action_ids, expires_at = excluded.expires_at,
      approved_by = excluded.approved_by, approved_at = excluded.approved_at returning * into r;
  insert into public.admin_rule_events(rule_id, version, event, actor_id, snapshot)
    values (rule, r.version, case when prior = 0 then 'created' when not enabled then 'revoked' else 'edited' end,
      actor, jsonb_build_object('scope', r.scope, 'enabled', r.enabled, 'actions', r.allowed_action_ids, 'expires_at', r.expires_at));
  insert into public.admin_audit_events(actor_id, target_id, event, rule_version) values (actor, rule, 'rule_changed', r.version);
  return r;
end;
$$;

create function public.apply_admin_rule(rule uuid, expected_version integer, source uuid, source_version integer, duty text)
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
      and state in ('pending', 'running') and next_at < clock_timestamp() - interval '10 minutes' for share;
  else return false;
  end if;
  if not found or r.expires_at <= clock_timestamp() then return false; end if;
  insert into public.admin_audit_events(rule_id, rule_version, target_id, source_version, event)
    values (rule, r.version, source, apply_admin_rule.source_version, 'rule_used') on conflict do nothing;
  get diagnostics wrote = row_count;
  return wrote = 1;
end;
$$;

create function public.request_account_deletion(actor uuid, cancel boolean)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare p public.profiles;
begin
  perform private.require_active_account(actor);
  select * into p from public.profiles where id = actor for update;
  if cancel and p.deletion_requested_at is not null and p.deletion_requested_at + interval '30 days' <= clock_timestamp() then
    raise exception 'grace_elapsed' using errcode = '23514';
  end if;
  update public.profiles set deletion_requested_at = case when cancel then null else coalesce(p.deletion_requested_at, clock_timestamp()) end
    where id = actor returning * into p;
  insert into public.admin_audit_events(actor_id, target_id, event)
    values (actor, actor, case when cancel then 'deletion_cancelled' else 'deletion_requested' end);
  return jsonb_build_object('requested_at', p.deletion_requested_at,
    'disable_after', p.deletion_requested_at + interval '30 days', 'stored_data_deleted', false);
end;
$$;

alter table public.user_agent_settings add column reminders_on boolean not null default false;
alter table public.notifications add column duplicate_key text;
create unique index notifications_duplicate on public.notifications(user_id, duplicate_key) where duplicate_key is not null;
create index notifications_daily on public.notifications(user_id, created_at);

create function public.seeker_reminder_settings(actor uuid, enabled boolean, daily_cap integer)
returns public.user_agent_settings language plpgsql security definer set search_path = '' as $$
declare r public.user_agent_settings;
begin
  perform private.require_seeker(actor);
  if enabled is null or daily_cap is null or daily_cap not between 0 and 20 then
    raise exception 'invalid_settings' using errcode = '23514';
  end if;
  insert into public.user_agent_settings(user_id, reminders_on, daily_alert_limit) values (actor, enabled, daily_cap)
    on conflict (user_id) do update set reminders_on = excluded.reminders_on, daily_alert_limit = excluded.daily_alert_limit
    returning * into r;
  return r;
end;
$$;

create function public.read_seeker_notifications(actor uuid, notification uuid default null)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare result jsonb;
begin
  perform private.require_seeker(actor);
  if notification is not null then
    update public.notifications set read_at = coalesce(read_at, clock_timestamp()) where id = notification and user_id = actor;
    if not found then raise exception 'notification_missing' using errcode = '42501'; end if;
  end if;
  select coalesce(jsonb_agg(to_jsonb(n)), '[]'::jsonb) into result from
    (select id, kind, title, body, link, read_at, created_at from public.notifications
      where user_id = actor order by created_at desc, id limit 100) n;
  return result;
end;
$$;

create function public.admin_maintenance()
returns jsonb language plpgsql security definer set search_path = '' as $$
declare account_row record; step_row record; disabled integer := 0; reminders integer := 0; wrote integer;
  today_date date := (clock_timestamp() at time zone 'UTC')::date;
  today timestamptz := date_trunc('day', clock_timestamp() at time zone 'UTC') at time zone 'UTC';
begin
  for account_row in select id from public.profiles where account_status = 'active'
    and deletion_requested_at <= clock_timestamp() - interval '30 days'
    order by deletion_requested_at, id limit 100 for update skip locked loop
    update public.profiles set account_status = 'disabled' where id = account_row.id;
    insert into public.admin_audit_events(target_id, event) values (account_row.id, 'grace_elapsed');
    disabled := disabled + 1;
  end loop;
  for account_row in select cfg.user_id from public.user_agent_settings cfg join public.profiles pr on pr.id = cfg.user_id
    where cfg.reminders_on and cfg.daily_alert_limit > 0 and pr.role = 'job_seeker' and pr.account_status = 'active'
      and (select count(*) from public.notifications n where n.user_id = pr.id and n.created_at >= today
        and n.created_at < today + interval '1 day') < cfg.daily_alert_limit
      and exists (select 1 from public.missions m join public.mission_steps st on st.mission_id = m.id
        where m.owner_id = pr.id and m.status = 'active' and st.status = 'todo' and st.due <= today_date
          and not exists (select 1 from public.notifications n where n.user_id = pr.id
            and n.duplicate_key = 'step:' || st.id::text || ':' || st.due::text))
    order by cfg.user_id limit 100 for update of pr, cfg skip locked loop
    for step_row in select st.id, st.due from public.mission_steps st join public.missions m on m.id = st.mission_id
      where m.owner_id = account_row.user_id and m.status = 'active' and st.status = 'todo' and st.due <= today_date
        and not exists (select 1 from public.notifications n where n.user_id = account_row.user_id
          and n.duplicate_key = 'step:' || st.id::text || ':' || st.due::text)
      order by st.due, st.id limit 20 for share of m, st loop
      if (select count(*) from public.notifications where user_id = account_row.user_id and created_at >= today
        and created_at < today + interval '1 day') >=
        (select daily_alert_limit from public.user_agent_settings where user_id = account_row.user_id) then exit; end if;
      insert into public.notifications(user_id, kind, title, body, duplicate_key)
        values (account_row.user_id, 'due_step', 'A plan step is due', 'Open your saved plan when you are ready.',
          'step:' || step_row.id::text || ':' || step_row.due::text) on conflict do nothing;
      get diagnostics wrote = row_count;
      reminders := reminders + wrote;
    end loop;
  end loop;
  return jsonb_build_object('disabled', disabled, 'reminders', reminders);
end;
$$;

create function public.admin_read(actor uuid, view_name text, page_size integer default 50, page_offset integer default 0)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare result jsonb;
begin
  perform private.require_actor(actor, 'admin');
  if page_size is null or page_size not between 1 and 100 or page_offset is null or page_offset not between 0 and 10000 then
    raise exception 'invalid_page' using errcode = '23514';
  end if;
  if view_name = 'users' then
    select coalesce(jsonb_agg(to_jsonb(p)), '[]') into result from
      (select id, role, account_status, deletion_requested_at, created_at from public.profiles order by created_at, id limit page_size offset page_offset) p;
  elsif view_name = 'deletions' then
    select coalesce(jsonb_agg(to_jsonb(p)), '[]') into result from
      (select id, account_status, deletion_requested_at, deletion_requested_at + interval '30 days' as disable_after
        from public.profiles where deletion_requested_at is not null order by deletion_requested_at, id limit page_size offset page_offset) p;
  elsif view_name = 'bugs' then
    select coalesce(jsonb_agg(to_jsonb(p)), '[]') into result from
      (select * from public.bug_reports order by created_at, id limit page_size offset page_offset) p;
  elsif view_name = 'rules' then
    select coalesce(jsonb_agg(to_jsonb(p)), '[]') into result from
      (select * from public.admin_standing_rules order by id limit page_size offset page_offset) p;
  elsif view_name = 'audit' then
    select coalesce(jsonb_agg(to_jsonb(p)), '[]') into result from
      (select * from public.admin_audit_events order by created_at desc, id limit page_size offset page_offset) p;
  elsif view_name = 'reviews' then
    select jsonb_build_object('companies', (select coalesce(jsonb_agg(to_jsonb(p)), '[]') from
      (select id, verification_status, created_at from public.companies where verification_status in ('pending', 're_review')
        order by created_at, id limit page_size offset page_offset) p),
      'jobs', (select coalesce(jsonb_agg(to_jsonb(p)), '[]') from
      (select id, company_id, status, created_at from public.jobs where status = 'pending_review'
        order by created_at, id limit page_size offset page_offset) p),
      'incidents', (select coalesce(jsonb_agg(to_jsonb(p)), '[]') from
      (select id, rule_id, rule_version, target_id, source_version, created_at from public.admin_audit_events
        where event = 'rule_used' order by created_at, id limit page_size offset page_offset) p)) into result;
  elsif view_name = 'stats' then
    select jsonb_build_object('users', (select count(*) from public.profiles),
      'pending_companies', (select count(*) from public.companies where verification_status in ('pending', 're_review')),
      'pending_jobs', (select count(*) from public.jobs where status = 'pending_review'),
      'applications', (select count(*) from public.applications), 'agent_runs', (select count(*) from public.agent_runs),
      'errors', (select count(*) from public.agent_runs where status = 'failed')) into result;
  else raise exception 'unknown_view' using errcode = '23514';
  end if;
  return result;
end;
$$;

do $$ declare f record;
begin
  for f in select p.oid::regprocedure as signature from pg_proc p join pg_namespace n on n.oid = p.pronamespace
    where (n.nspname = 'public' and p.proname in ('admin_change_user', 'file_bug_report', 'triage_bug_report',
      'edit_admin_rule', 'apply_admin_rule', 'request_account_deletion', 'seeker_reminder_settings',
      'read_seeker_notifications', 'admin_maintenance', 'admin_read'))
      or (n.nspname = 'private' and p.proname in ('immutable_admin_event', 'require_active_account')) loop
    execute format('revoke all on function %s from public, anon, authenticated', f.signature);
    execute format('grant execute on function %s to service_role', f.signature);
  end loop;
end $$;

alter table public.application_requests
  add column standing_rule_id uuid references public.admin_standing_rules(id),
  add column standing_rule_version integer;

create function private.current_contact_rule()
returns public.admin_standing_rules language plpgsql security definer set search_path = '' as $$
declare r public.admin_standing_rules;
begin
  select sr.* into r from public.admin_standing_rules sr join public.profiles p on p.id = sr.approved_by
    where sr.enabled and sr.scope = 'approval' and 'prepare_evidence_request' = any(sr.allowed_action_ids)
      and sr.expires_at > clock_timestamp() and p.role = 'admin' and p.account_status = 'active'
    order by sr.id limit 1 for update of sr, p;
  if not found or r.expires_at <= clock_timestamp() then
    raise exception 'rule_required' using errcode = '42501';
  end if;
  return r;
end;
$$;
revoke all on function private.current_contact_rule() from public, anon, authenticated;
grant execute on function private.current_contact_rule() to service_role;

create or replace function public.draft_preparation_request(actor uuid, application uuid, run uuid, expected_version integer)
returns public.application_requests language plpgsql security definer set search_path = '' as $$
declare r public.agent_runs; q public.application_requests; draft jsonb; policy public.admin_standing_rules;
begin
  perform private.require_request_actor(actor, application);
  select * into r from public.agent_runs where id = run and application_id = application
    and owner_id = actor and agent = 'recruitment' for update;
  if not found then raise exception 'run_not_owned' using errcode = '42501'; end if;
  if r.version is distinct from expected_version or r.status <> 'paused_for_approval' then
    raise exception 'stale_run' using errcode = '40001';
  end if;
  if not public.contact_preparation_allowed(actor, application) then
    raise exception 'rule_required' using errcode = '42501';
  end if;
  policy := private.current_contact_rule();
  select state->'draft' into draft from public.agent_checkpoints where run_id = run and waiting_for = 'approval';
  if draft is null or nullif(trim(draft->>'question'), '') is null or nullif(trim(draft->>'skill'), '') is null then
    raise exception 'invalid_draft' using errcode = '23514';
  end if;
  if policy.expires_at <= clock_timestamp() then raise exception 'rule_required' using errcode = '42501'; end if;
  insert into public.application_requests(application_id, run_id, skill, draft, standing_rule_id, standing_rule_version)
    values (application, run, draft->>'skill', draft->>'question', policy.id, policy.version) returning * into q;
  return q;
end;
$$;

create or replace function public.save_application_request(actor uuid, application uuid, request uuid,
  expected_version integer, content text)
returns public.application_requests language plpgsql security definer set search_path = '' as $$
declare r public.application_requests; policy public.admin_standing_rules;
begin
  perform private.require_request_actor(actor, application);
  if request is null then
    insert into public.application_requests(application_id, draft) values (application, content) returning * into r;
  else
    select * into r from public.application_requests where id = request and application_id = application for update;
    if r.run_id is not null then policy := private.current_contact_rule(); end if;
    update public.application_requests set draft = content, version = version + 1,
      standing_rule_id = policy.id, standing_rule_version = policy.version
      where id = request and application_id = application and version = expected_version
        and shared_at is null returning * into r;
    if not found then raise exception 'stale_request' using errcode = '40001'; end if;
  end if;
  return r;
end;
$$;

create or replace function public.share_application_request(actor uuid, request uuid, approval uuid)
returns public.application_requests language plpgsql security definer set search_path = '' as $$
declare r public.application_requests; policy public.admin_standing_rules;
begin
  select * into r from public.application_requests where id = request for update;
  perform private.require_request_actor(actor, r.application_id);
  if r.id is null or r.shared_at is not null then raise exception 'request_unavailable' using errcode = '42501'; end if;
  update public.request_approvals set consumed_at = clock_timestamp()
    where id = approval and request_id = request and recruiter_id = actor
      and draft = r.draft and version = r.version and expires_at > clock_timestamp() and consumed_at is null;
  if not found then raise exception 'approval_refused' using errcode = '42501'; end if;
  if r.run_id is not null then
    select * into policy from public.admin_standing_rules where id = r.standing_rule_id for update;
    if not found or policy.version is distinct from r.standing_rule_version or not policy.enabled
      or policy.expires_at is null or policy.expires_at <= clock_timestamp() or policy.scope <> 'approval'
      or not ('prepare_evidence_request' = any(policy.allowed_action_ids)) then
      raise exception 'rule_required' using errcode = '42501';
    end if;
    perform private.require_actor(policy.approved_by, 'admin');
    update public.agent_runs set status = 'paused_for_user', version = version + 1
      where id = r.run_id and owner_id = actor and status = 'paused_for_approval';
    if not found then raise exception 'stale_run' using errcode = '40001'; end if;
    update public.agent_checkpoints set waiting_for = 'candidate',
      state = jsonb_set(state, '{waiting_for}', '"candidate"'::jsonb), saved_at = clock_timestamp()
      where run_id = r.run_id and waiting_for = 'approval';
    if not found then raise exception 'stale_run' using errcode = '40001'; end if;
    if policy.expires_at <= clock_timestamp() then raise exception 'rule_required' using errcode = '42501'; end if;
  end if;
  update public.application_requests set shared_at = clock_timestamp() where id = request returning * into r;
  return r;
end;
$$;

create or replace function public.review_company(actor uuid, company uuid, decision public.verification_status, reason text)
returns public.companies language plpgsql security definer set search_path = '' as $$
declare c public.companies;
begin
  perform private.require_actor(actor, 'admin');
  if decision is null or decision not in ('verified', 'rejected', 're_review')
    or (decision = 'rejected' and nullif(trim(reason), '') is null) then
    raise exception 'invalid_review' using errcode = '23514';
  end if;
  update public.companies set verification_status = decision,
    verified_by = case when decision = 'verified' then actor end,
    verified_at = case when decision = 'verified' then clock_timestamp() end,
    rejection_reason = case when decision = 'rejected' then reason end
    where id = company returning * into c;
  if not found then raise exception 'company_missing' using errcode = '42501'; end if;
  insert into public.admin_audit_events(actor_id, target_id, event) values (actor, company, 'company_reviewed');
  return c;
end;
$$;

create or replace function public.review_company_job(actor uuid, job uuid, decision public.job_status, note text)
returns public.jobs language plpgsql security definer set search_path = '' as $$
declare j public.jobs;
begin
  perform private.require_actor(actor, 'admin');
  if decision is null or decision not in ('published', 'rejected')
    or (decision = 'rejected' and nullif(trim(note), '') is null) then
    raise exception 'invalid_review' using errcode = '23514';
  end if;
  update public.jobs set status = decision, reviewed_by = actor, reviewed_at = clock_timestamp(),
    review_note = note, published_at = case when decision = 'published' then clock_timestamp() end
    where id = job and status = 'pending_review' returning * into j;
  if not found then raise exception 'invalid_job_state' using errcode = '23514'; end if;
  insert into public.admin_audit_events(actor_id, target_id, event) values (actor, job, 'job_reviewed');
  return j;
end;
$$;

create function public.notify_patrol_rule_required(duty text)
returns boolean language plpgsql security definer set search_path = '' as $$
begin
  if duty is null or duty not in ('failed', 'stuck', 'approval', 'prep_late') then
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
