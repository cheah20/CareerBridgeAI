-- Fix application mutation rules and admin rule event handling.
-- Replace several backend functions from earlier migrations in place.
-- Apply after 20261110230000_rejection_reasons.sql.
create or replace function public.log_application_status()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if tg_op = 'INSERT' then
    insert into public.application_status_history(application_id, to_status, changed_by)
      values (new.id, new.status, nullif(current_setting('app.actor', true), '')::uuid);
  elsif new.status is distinct from old.status then
    insert into public.application_status_history(application_id, from_status, to_status, changed_by)
      values (new.id, old.status, new.status, nullif(current_setting('app.actor', true), '')::uuid);
  end if;
  return new;
end;
$$;

create or replace function public.apply_to_job(actor uuid, job uuid, resume uuid, note text default null)
returns public.applications language plpgsql security definer set search_path = '' as $$
declare a public.applications;
begin
  perform private.require_seeker(actor);
  perform 1 from public.jobs where id = job and status = 'published'
    and (application_deadline is null or application_deadline >= current_date) for share;
  if not found then raise exception 'job_unavailable' using errcode = '42501'; end if;
  perform 1 from public.resumes where id = resume and owner_id = actor and upload_state = 'completed' for share;
  if not found then raise exception 'resume_unavailable' using errcode = '42501'; end if;
  perform set_config('app.actor', actor::text, true);
  insert into public.applications(job_id, seeker_id, resume_id, cover_note)
    values (job, actor, resume, note) returning * into a;
  return a;
end;
$$;

create or replace function public.withdraw_application(actor uuid, application uuid)
returns public.applications language plpgsql security definer set search_path = '' as $$
declare a public.applications;
begin
  perform private.require_seeker(actor);
  perform set_config('app.actor', actor::text, true);
  update public.applications set status = 'withdrawn', withdrawn_at = clock_timestamp()
    where id = application and seeker_id = actor and status not in ('withdrawn', 'hired', 'rejected') returning * into a;
  if not found then raise exception 'application_unavailable' using errcode = '42501'; end if;
  return a;
end;
$$;

create or replace function public.change_application_status(actor uuid, application uuid,
  next_status public.application_status, interview jsonb default '{}'::jsonb)
returns public.applications language plpgsql security definer set search_path = '' as $$
declare a public.applications; company uuid;
begin
  select * into a from public.applications where id = application for update;
  select company_id into company from public.jobs where id = a.job_id;
  perform private.require_recruiter(actor, company);
  if a.id is null or a.status in ('withdrawn', 'hired', 'rejected') or next_status is null
    or next_status not in ('under_review', 'shortlisted', 'interview', 'offer', 'hired', 'rejected')
    or interview is null or jsonb_typeof(interview) <> 'object'
    or interview - array['interview_at', 'interview_mode', 'interview_place', 'interview_link', 'interview_note'] <> '{}'::jsonb then
    raise exception 'invalid_application_state' using errcode = '23514';
  end if;
  if not (next_status = 'rejected' or
    (a.status = 'applied' and next_status = 'under_review') or
    (a.status = 'under_review' and next_status = 'shortlisted') or
    (a.status = 'shortlisted' and next_status = 'interview') or
    (a.status = 'interview' and next_status = 'offer') or
    (a.status = 'offer' and next_status = 'hired')) then
    raise exception 'invalid_application_transition' using errcode = '23514';
  end if;
  perform set_config('app.actor', actor::text, true);
  a := jsonb_populate_record(a, interview);
  if next_status = 'interview' and (a.interview_at is null or a.interview_mode is null
    or (a.interview_mode = 'on_site' and nullif(trim(a.interview_place), '') is null)
    or (a.interview_mode = 'video' and nullif(trim(a.interview_link), '') is null)) then
    raise exception 'interview_details_required' using errcode = '23514';
  end if;
  update public.applications set status = next_status, interview_at = a.interview_at,
    interview_mode = a.interview_mode, interview_place = a.interview_place,
    interview_link = a.interview_link, interview_note = a.interview_note
    where id = application returning * into a;
  return a;
end;
$$;

create or replace function public.reject_application(actor uuid, application uuid, reason public.application_rejection_reason)
returns public.applications language plpgsql security definer set search_path = '' as $$
declare a public.applications; company uuid;
begin
  select * into a from public.applications where id = application for update;
  select company_id into company from public.jobs where id = a.job_id;
  perform private.require_recruiter(actor, company);
  if a.id is null or a.status in ('withdrawn', 'hired', 'rejected') or reason is null then
    raise exception 'invalid_application_state' using errcode = '23514';
  end if;
  perform set_config('app.actor', actor::text, true);
  update public.applications set status = 'rejected', rejection_reason = reason
    where id = application returning * into a;
  return a;
end;
$$;

alter table public.admin_audit_events drop constraint admin_audit_events_event_check;
alter table public.admin_audit_events add constraint admin_audit_events_event_check
  check (event in ('user_disabled', 'user_enabled', 'role_changed', 'bug_triaged',
    'rule_changed', 'rule_used', 'company_reviewed', 'job_reviewed', 'deletion_requested',
    'deletion_cancelled', 'grace_elapsed', 'request_failed', 'request_refused'));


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
      and state in ('pending', 'running') and next_at < clock_timestamp() - interval '10 minutes' for share;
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
