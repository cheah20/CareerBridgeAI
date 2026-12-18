-- Add recruiter notifications, a delivery worker and admin agent trace reads.
-- Apply after 20261110200000_jobs_applications.sql.
create function public.read_recruiter_notifications(actor uuid, notification uuid default null)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare result jsonb;
begin
  perform private.require_actor(actor, 'recruiter');
  if notification is not null then
    update public.notifications set read_at = coalesce(read_at, clock_timestamp())
      where id = notification and user_id = actor;
    if not found then raise exception 'notification_missing' using errcode = '42501'; end if;
  end if;
  select coalesce(jsonb_agg(to_jsonb(n)), '[]'::jsonb) into result from
    (select id, kind, title, body, link, read_at, created_at from public.notifications
      where user_id = actor order by created_at desc, id limit 100) n;
  return result;
end;
$$;

create function private.queue_recruiter_notice()
returns trigger language plpgsql security definer set search_path = '' as $$
declare company uuid; recipient uuid; event_kind text;
begin
  if tg_table_name = 'applications' then
    select company_id into company from public.jobs where id = new.job_id;
    event_kind := 'recruiter_application';
  elsif tg_table_name = 'application_requests' then
    if new.replied_at is null or old.replied_at is not null then return new; end if;
    select j.company_id into company from public.applications a join public.jobs j on j.id = a.job_id
      where a.id = new.application_id;
    select recruiter_id into recipient from public.request_approvals where request_id = new.id
      and consumed_at is not null order by consumed_at desc limit 1;
    if recipient is null then return new; end if;
    event_kind := 'recruiter_reply';
  elsif tg_table_name = 'jobs' then
    if new.status not in ('published', 'rejected') or new.reviewed_at is not distinct from old.reviewed_at then
      return new;
    end if;
    company := new.company_id;
    recipient := new.created_by;
    event_kind := 'recruiter_job_' || new.status::text;
  else
    if new.verification_status not in ('verified', 'rejected')
      or new.verification_status is not distinct from old.verification_status then return new; end if;
    company := new.id;
    event_kind := 'recruiter_company_' || new.verification_status::text;
  end if;
  insert into public.domain_events(type, entity_id, user_id)
    select event_kind, company, m.user_id from public.company_members m join public.profiles p on p.id = m.user_id
    where m.company_id = company and p.role = 'recruiter' and p.account_status = 'active'
      and (recipient is null or m.user_id = recipient);
  return new;
end;
$$;
create trigger recruiter_application_notice after insert on public.applications
  for each row execute function private.queue_recruiter_notice();
create trigger recruiter_reply_notice after update on public.application_requests
  for each row execute function private.queue_recruiter_notice();
create trigger recruiter_job_notice after update on public.jobs
  for each row execute function private.queue_recruiter_notice();
create trigger recruiter_company_notice after update on public.companies
  for each row execute function private.queue_recruiter_notice();

create function public.deliver_recruiter_notifications()
returns integer language plpgsql security definer set search_path = '' as $$
declare e record; delivered integer := 0; cap integer;
  today timestamptz := date_trunc('day', clock_timestamp() at time zone 'UTC') at time zone 'UTC';
begin
  for e in select * from public.domain_events where processed_at is null and type in
    ('recruiter_application', 'recruiter_reply', 'recruiter_job_published', 'recruiter_job_rejected',
     'recruiter_company_verified', 'recruiter_company_rejected')
    order by occurred_at, id limit 100 for update skip locked loop
    perform 1 from public.profiles where id = e.user_id for update;
    if not exists (select 1 from public.profiles p join public.company_members m on m.user_id = p.id
      where p.id = e.user_id and p.role = 'recruiter' and p.account_status = 'active' and m.company_id = e.entity_id) then
      update public.domain_events set processed_at = clock_timestamp() where id = e.id;
      continue;
    end if;
    select coalesce((select daily_alert_limit from public.user_agent_settings where user_id = e.user_id), 3) into cap;
    if (select count(*) from public.notifications where user_id = e.user_id
      and created_at >= today and created_at < today + interval '1 day') >= cap then continue; end if;
    insert into public.notifications(user_id, kind, title, body, link, duplicate_key)
      values (e.user_id, e.type, case e.type
        when 'recruiter_application' then 'A new application arrived'
        when 'recruiter_reply' then 'A candidate replied to your request'
        when 'recruiter_job_published' then 'Your job was approved'
        when 'recruiter_job_rejected' then 'Your job was rejected'
        when 'recruiter_company_verified' then 'Your company was verified'
        else 'Your company verification was rejected' end,
        'Open your workspace to review the update.', '/recruiter/notifications', 'recruiter:' || e.id::text)
      on conflict do nothing;
    update public.domain_events set processed_at = clock_timestamp() where id = e.id;
    delivered := delivered + 1;
  end loop;
  return delivered;
end;
$$;

create function public.read_admin_agent_traces(actor uuid, selected uuid default null,
  page_size integer default 50, page_offset integer default 0)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare result jsonb;
begin
  perform private.require_actor(actor, 'admin');
  if selected is not null and not exists (select 1 from public.agent_runs where id = selected) then
    raise exception 'run_missing' using errcode = '42501';
  end if;
  select coalesce(jsonb_agg(to_jsonb(r)), '[]'::jsonb) into result from
    (select id, agent as kind, status, case when jsonb_typeof(context->'steps') = 'array' then jsonb_array_length(context->'steps')
        else steps_used end as steps_count, started_at, updated_at, finished_at,
      case when exists (select 1 from jsonb_array_elements(case when jsonb_typeof(context->'turns') = 'array'
        then context->'turns' else '[]'::jsonb end) t where t->'ok' = 'true'::jsonb) then 'AI-assisted preparation' else 'Prepared automatically' end as receipt_marker
      from public.agent_runs where selected is null or id = selected order by started_at desc, id
      limit greatest(1, least(page_size, 100)) offset greatest(0, least(page_offset, 10000))) r;
  if selected is null then return result; end if;
  return jsonb_build_object('run', result->0, 'steps', coalesce((select jsonb_agg(to_jsonb(s)) from
    (select n, case when tool in ('read_resume', 'classify_career', 'find_role', 'match_job',
      'simulate_skill_growth', 'ask_user', 'propose_plan', 'read_application', 'extract_job_skills',
      'check_evidence', 'request_evidence', 'build_report') then tool else 'preparation_step' end as tool,
      status, case status when 'ok' then 'Step completed' when 'waiting' then 'Waiting for a person'
      when 'retry' then 'Another attempt is needed' else 'Step could not finish' end as result
      from (
        select n::bigint, tool, status::text from public.agent_steps where run_id = selected
          and not exists (select 1 from public.agent_runs where id = selected and jsonb_typeof(context->'steps') = 'array')
        union all
        select ordinality, step->>'tool', case when step->>'status' in ('ok', 'waiting', 'retry', 'failed')
          then step->>'status' else 'failed' end
        from public.agent_runs r cross join lateral jsonb_array_elements(
          case when jsonb_typeof(r.context->'steps') = 'array' then r.context->'steps' else '[]'::jsonb end)
          with ordinality as packed(step, ordinality) where r.id = selected
      ) safe_steps order by n limit 100) s), '[]'::jsonb));
end;
$$;

revoke all on function private.queue_recruiter_notice() from public, anon, authenticated;
revoke all on function public.read_recruiter_notifications(uuid, uuid), public.deliver_recruiter_notifications(),
  public.read_admin_agent_traces(uuid, uuid, integer, integer) from public, anon, authenticated;
grant execute on function public.read_recruiter_notifications(uuid, uuid), public.deliver_recruiter_notifications(),
  public.read_admin_agent_traces(uuid, uuid, integer, integer) to service_role;
