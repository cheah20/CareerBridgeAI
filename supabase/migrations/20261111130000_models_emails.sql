-- emails wait here until the worker sends them; the text is kept only until then
create table public.application_emails (
  id uuid primary key default gen_random_uuid(),
  application_id uuid not null references public.applications(id) on delete cascade,
  recipient_id uuid not null references public.profiles(id) on delete cascade,
  kind text not null check (kind in ('application_received', 'status_changed', 'interview_arranged')),
  event_key text not null unique,
  subject text check (length(subject) <= 200),
  body text check (length(body) <= 5000),
  approved_by uuid references public.profiles(id),
  history_id bigint references public.application_status_history(id),
  state text not null default 'queued' check (state in ('queued', 'sending', 'sent', 'failed', 'skipped')),
  attempts integer not null default 0,
  claimed_at timestamptz,
  created_at timestamptz not null default clock_timestamp(),
  finished_at timestamptz
);
create index on public.application_emails (created_at) where state in ('queued', 'sending');
alter table public.application_emails enable row level security;
revoke all on public.application_emails from public, anon, authenticated, service_role;
grant select, insert, update on public.application_emails to service_role;

alter table public.user_agent_settings add column application_emails boolean not null default true;

-- a receipt for the seeker's own action needs no approval
create function private.queue_receipt_email()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  insert into public.application_emails(application_id, recipient_id, kind, event_key)
    values (new.id, new.seeker_id, 'application_received', 'received:' || new.id::text) on conflict do nothing;
  return new;
end;
$$;
create trigger application_receipt_email after insert on public.applications
  for each row execute function private.queue_receipt_email();

-- the recruiter approved this exact text for the latest status change
create function public.queue_application_email(actor uuid, application uuid, history bigint,
  exact_subject text, exact_body text)
returns public.application_emails language plpgsql security definer set search_path = '' as $$
declare a public.applications; h public.application_status_history; company uuid; e public.application_emails;
begin
  select * into a from public.applications where id = application for update;
  select company_id into company from public.jobs where id = a.job_id;
  perform private.require_recruiter(actor, company);
  select * into h from public.application_status_history where id = history and application_id = application;
  if h.id is null or h.to_status in ('applied', 'withdrawn') or h.changed_at < clock_timestamp() - interval '1 day'
    or exists (select 1 from public.application_status_history where application_id = application
      and (changed_at, id) > (h.changed_at, h.id))
    or nullif(trim(exact_subject), '') is null or nullif(trim(exact_body), '') is null then
    raise exception 'email_unavailable' using errcode = '42501';
  end if;
  begin
    insert into public.application_emails(application_id, recipient_id, kind, event_key, subject, body, approved_by, history_id)
      values (application, a.seeker_id, case when h.to_status = 'interview' then 'interview_arranged' else 'status_changed' end,
        'status:' || history::text, exact_subject, exact_body, actor, history) returning * into e;
  exception when unique_violation then
    raise exception 'email_already_sent' using errcode = '42501';
  end;
  return e;
end;
$$;

create function public.claim_application_emails(batch integer default 20)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare e public.application_emails; p public.profiles; a public.applications; j public.jobs; c public.companies;
  wants boolean; items jsonb := '[]'::jsonb;
begin
  for e in select * from public.application_emails where state = 'queued'
      or (state = 'sending' and claimed_at < clock_timestamp() - interval '10 minutes')
      order by created_at, id limit greatest(1, least(batch, 50)) for update skip locked loop
    select * into p from public.profiles where id = e.recipient_id;
    select coalesce((select application_emails from public.user_agent_settings where user_id = e.recipient_id), true) into wants;
    if e.attempts >= 3 then
      update public.application_emails set state = 'failed', subject = null, body = null, finished_at = clock_timestamp()
        where id = e.id;
      continue;
    end if;
    -- interview details always go out, the rest respects the seeker's choice
    if p.account_status is distinct from 'active' or nullif(trim(p.email), '') is null
      or (e.kind <> 'interview_arranged' and not wants) then
      update public.application_emails set state = 'skipped', subject = null, body = null, finished_at = clock_timestamp()
        where id = e.id;
      continue;
    end if;
    select * into a from public.applications where id = e.application_id;
    select * into j from public.jobs where id = a.job_id;
    select * into c from public.companies where id = j.company_id;
    update public.application_emails set state = 'sending', claimed_at = clock_timestamp(), attempts = attempts + 1
      where id = e.id;
    items := items || jsonb_build_object('id', e.id, 'kind', e.kind, 'subject', e.subject, 'body', e.body,
      'address', p.email, 'name', p.full_name, 'status', a.status, 'job', j.title, 'company', c.name,
      'interview_at', a.interview_at, 'interview_mode', a.interview_mode, 'interview_place', a.interview_place,
      'interview_link', a.interview_link);
  end loop;
  return items;
end;
$$;

create function public.finish_application_email(email uuid, outcome text)
returns boolean language plpgsql security definer set search_path = '' as $$
declare again boolean;
begin
  if outcome not in ('sent', 'failed') then raise exception 'invalid_outcome' using errcode = '23514'; end if;
  select outcome = 'failed' and attempts < 3 into again from public.application_emails where id = email;
  update public.application_emails set state = case when again then 'queued' else outcome end,
    subject = case when again then subject end, body = case when again then body end,
    finished_at = case when again then null else clock_timestamp() end
    where id = email and state = 'sending';
  return found;
end;
$$;

create function public.seeker_email_settings(actor uuid, enabled boolean)
returns jsonb language plpgsql security definer set search_path = '' as $$
begin
  perform private.require_seeker(actor);
  insert into public.user_agent_settings(user_id, application_emails) values (actor, enabled)
    on conflict (user_id) do update set application_emails = excluded.application_emails, updated_at = clock_timestamp();
  return jsonb_build_object('application_emails', enabled);
end;
$$;

-- changing the live model is an admin action with an audit row
alter table public.admin_audit_events add column note text check (length(note) <= 200);
alter table public.admin_audit_events drop constraint admin_audit_events_event_check;
alter table public.admin_audit_events add constraint admin_audit_events_event_check
  check (event in ('user_disabled', 'user_enabled', 'role_changed', 'bug_triaged',
    'rule_changed', 'rule_used', 'company_reviewed', 'job_reviewed', 'deletion_requested',
    'deletion_cancelled', 'grace_elapsed', 'request_failed', 'request_refused', 'model_deployed', 'model_rolled_back'));

create function public.record_model_change(actor uuid, action text, version text, previous text default null)
returns jsonb language plpgsql security definer set search_path = '' as $$
begin
  perform private.require_actor(actor, 'admin');
  if action not in ('deploy', 'rollback') or nullif(trim(version), '') is null or length(version) > 40
    or length(coalesce(previous, '')) > 40 then
    raise exception 'invalid_model_change' using errcode = '23514';
  end if;
  insert into public.admin_audit_events(actor_id, event, note)
    values (actor, case action when 'deploy' then 'model_deployed' else 'model_rolled_back' end,
      version || ' (was ' || coalesce(previous, 'none') || ')');
  return jsonb_build_object('recorded', true);
end;
$$;

revoke all on function private.queue_receipt_email() from public, anon, authenticated;
revoke all on function public.queue_application_email(uuid, uuid, bigint, text, text),
  public.claim_application_emails(integer), public.finish_application_email(uuid, text),
  public.seeker_email_settings(uuid, boolean), public.record_model_change(uuid, text, text, text)
  from public, anon, authenticated;
grant execute on function public.queue_application_email(uuid, uuid, bigint, text, text),
  public.claim_application_emails(integer), public.finish_application_email(uuid, text),
  public.seeker_email_settings(uuid, boolean), public.record_model_change(uuid, text, text, text) to service_role;
