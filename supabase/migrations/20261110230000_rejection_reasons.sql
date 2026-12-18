-- Add rejection reasons to applications and a reject application mutation.
-- Add rejection trend reporting for admins with a privacy cutoff.
-- Apply after 20261110200000_jobs_applications.sql.
create type public.application_rejection_reason as enum (
  'skills', 'experience', 'availability', 'role_closed', 'other_candidate'
);
alter table public.applications add column rejection_reason public.application_rejection_reason;

create function public.reject_application(actor uuid, application uuid, reason public.application_rejection_reason)
returns public.applications language plpgsql security definer set search_path = '' as $$
declare a public.applications; company uuid;
begin
  select * into a from public.applications where id = application for update;
  select company_id into company from public.jobs where id = a.job_id;
  perform private.require_recruiter(actor, company);
  if a.id is null or a.status in ('withdrawn', 'hired', 'rejected') or reason is null then
    raise exception 'invalid_application_state' using errcode = '23514';
  end if;
  update public.applications set status = 'rejected', rejection_reason = reason
    where id = application returning * into a;
  return a;
end;
$$;

create function private.require_rejection_reason()
returns trigger language plpgsql set search_path = '' as $$
begin
  if new.status = 'rejected' and new.rejection_reason is null then
    raise exception 'rejection_reason_required' using errcode = '23514';
  end if;
  if new.rejection_reason is distinct from old.rejection_reason and new.status <> 'rejected' then
    raise exception 'invalid_rejection_reason' using errcode = '23514';
  end if;
  return new;
end;
$$;
create trigger require_rejection_reason before update on public.applications
  for each row execute function private.require_rejection_reason();

create function public.rejection_trends(actor uuid)
returns table(month text, reason public.application_rejection_reason, count text)
language plpgsql security definer set search_path = '' as $$
begin
  perform private.require_actor(actor, 'admin');
  return query select to_char(date_trunc('month', h.changed_at at time zone 'UTC'), 'YYYY-MM'),
    a.rejection_reason, case when count(*) < 3 then 'fewer than 3' else count(*)::text end
    from public.applications a join public.application_status_history h on h.application_id = a.id
    where h.to_status = 'rejected' and a.rejection_reason is not null
    group by date_trunc('month', h.changed_at at time zone 'UTC'), a.rejection_reason
    order by 1 desc, 2;
end;
$$;
revoke all on function public.reject_application(uuid, uuid, public.application_rejection_reason) from public, anon, authenticated;
revoke all on function public.rejection_trends(uuid) from public, anon, authenticated;
revoke all on function private.require_rejection_reason() from public, anon, authenticated;
grant execute on function public.reject_application(uuid, uuid, public.application_rejection_reason) to service_role;
grant execute on function public.rejection_trends(uuid) to service_role;
