-- Add job reports from job seekers and admin take down / restore of published jobs.
-- Apply after 20261218090000_patrol_request_errors.sql.
alter table public.jobs add column taken_down_at timestamptz;

-- A taken down job reuses the rejected state, so the recruiter can edit and resubmit it.
create function private.clear_taken_down()
returns trigger language plpgsql set search_path = '' as $$
begin
  if new.status <> 'rejected' then
    new.taken_down_at := null;
  end if;
  return new;
end;
$$;

create trigger jobs_clear_taken_down before update of status on public.jobs
  for each row execute function private.clear_taken_down();

create table public.job_reports (
  id           uuid primary key default gen_random_uuid(),
  job_id       uuid not null references public.jobs (id) on delete cascade,
  reporter_id  uuid not null references public.profiles (id) on delete cascade,
  reason       text not null check (reason in ('asks_for_money', 'suspicious_contact', 'not_a_real_job',
                 'unfair_requirements', 'wrong_details', 'other')),
  note         text not null default '' check (length(note) <= 500),
  status       text not null default 'open' check (status in ('open', 'dismissed', 'actioned')),
  created_at   timestamptz not null default now(),
  handled_by   uuid references public.profiles (id) on delete set null,
  handled_at   timestamptz
);

create unique index job_reports_one_open on public.job_reports (job_id, reporter_id) where status = 'open';
create index job_reports_open on public.job_reports (created_at desc) where status = 'open';

alter table public.job_reports enable row level security;
revoke all on public.job_reports from public, anon, authenticated;
grant select, insert, update on public.job_reports to service_role;

alter table public.admin_audit_events drop constraint admin_audit_events_event_check;
alter table public.admin_audit_events add constraint admin_audit_events_event_check
  check (event in ('user_disabled', 'user_enabled', 'role_changed', 'bug_triaged',
    'rule_changed', 'rule_used', 'company_reviewed', 'job_reviewed', 'deletion_requested',
    'deletion_cancelled', 'grace_elapsed', 'request_failed', 'request_refused', 'model_deployed',
    'model_rolled_back', 'alert_investigating', 'alert_resolved', 'super_admin_bootstrapped',
    'admin_created', 'admin_reset', 'admin_unlocked', 'admin_locked', 'admin_onboarded',
    'job_taken_down', 'job_restored', 'job_reports_dismissed'));

-- Events are written as already handled, so the brain shows them as done records.
create function private.log_job_event(kind text, job uuid, actor uuid, detail jsonb)
returns void language sql security definer set search_path = '' as $$
  insert into public.domain_events(type, entity_id, user_id, payload, processed_at)
    values (kind, job, actor, detail, clock_timestamp());
$$;

create function public.report_job(actor uuid, job uuid, reason text, note text default '')
returns public.job_reports language plpgsql security definer set search_path = '' as $$
declare r public.job_reports;
begin
  perform private.require_actor(actor, 'job_seeker');
  perform 1 from public.jobs where id = job and status = 'published';
  if not found then raise exception 'job_missing' using errcode = '42501'; end if;
  begin
    insert into public.job_reports(job_id, reporter_id, reason, note)
      values (job, actor, reason, btrim(coalesce(note, ''))) returning * into r;
  exception when unique_violation then
    raise exception 'already_reported' using errcode = '23514';
  end;
  perform private.log_job_event('job_reported', job, actor, jsonb_build_object('reason', reason));
  return r;
end;
$$;

create function public.take_down_job(actor uuid, job uuid, note text)
returns public.jobs language plpgsql security definer set search_path = '' as $$
declare j public.jobs;
declare closed integer;
begin
  perform private.require_actor(actor, 'admin');
  if length(btrim(coalesce(note, ''))) < 10 then
    raise exception 'review_note_required' using errcode = '23514';
  end if;
  update public.jobs set status = 'rejected', taken_down_at = clock_timestamp(), review_note = btrim(note),
    reviewed_by = actor, reviewed_at = clock_timestamp()
    where id = job and status = 'published' returning * into j;
  if not found then raise exception 'invalid_job_state' using errcode = '23514'; end if;
  update public.job_reports set status = 'actioned', handled_by = actor, handled_at = clock_timestamp()
    where job_id = job and status = 'open';
  get diagnostics closed = row_count;
  insert into public.admin_audit_events(actor_id, target_id, event, note)
    values (actor, job, 'job_taken_down', left(btrim(note), 200));
  perform private.log_job_event('job_taken_down', job, actor, jsonb_build_object('reports', closed));
  return j;
end;
$$;

create function public.restore_job(actor uuid, job uuid, note text)
returns public.jobs language plpgsql security definer set search_path = '' as $$
declare j public.jobs;
begin
  perform private.require_actor(actor, 'admin');
  if length(btrim(coalesce(note, ''))) < 10 then
    raise exception 'review_note_required' using errcode = '23514';
  end if;
  update public.jobs set status = 'published', published_at = clock_timestamp(), review_note = null,
    reviewed_by = actor, reviewed_at = clock_timestamp()
    where id = job and status = 'rejected' and taken_down_at is not null returning * into j;
  if not found then raise exception 'invalid_job_state' using errcode = '23514'; end if;
  insert into public.admin_audit_events(actor_id, target_id, event, note)
    values (actor, job, 'job_restored', left(btrim(note), 200));
  perform private.log_job_event('job_restored', job, actor, '{}'::jsonb);
  return j;
end;
$$;

create function public.dismiss_job_reports(actor uuid, job uuid, note text)
returns integer language plpgsql security definer set search_path = '' as $$
declare closed integer;
begin
  perform private.require_actor(actor, 'admin');
  if length(btrim(coalesce(note, ''))) < 10 then
    raise exception 'review_note_required' using errcode = '23514';
  end if;
  update public.job_reports set status = 'dismissed', handled_by = actor, handled_at = clock_timestamp()
    where job_id = job and status = 'open';
  get diagnostics closed = row_count;
  if closed = 0 then raise exception 'invalid_job_state' using errcode = '23514'; end if;
  insert into public.admin_audit_events(actor_id, target_id, event, note)
    values (actor, job, 'job_reports_dismissed', left(btrim(note), 200));
  perform private.log_job_event('job_reports_dismissed', job, actor, jsonb_build_object('reports', closed));
  return closed;
end;
$$;

revoke all on function private.log_job_event(text, uuid, uuid, jsonb) from public, anon, authenticated;
revoke all on function public.report_job(uuid, uuid, text, text), public.take_down_job(uuid, uuid, text),
  public.restore_job(uuid, uuid, text), public.dismiss_job_reports(uuid, uuid, text)
  from public, anon, authenticated;
grant execute on function public.report_job(uuid, uuid, text, text), public.take_down_job(uuid, uuid, text),
  public.restore_job(uuid, uuid, text), public.dismiss_job_reports(uuid, uuid, text) to service_role;
