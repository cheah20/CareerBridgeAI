-- Add version checked job review with a note for admins.
-- Apply after 20261112120000_autonomy_polish.sql.
create function public.review_checked_job(actor uuid, job uuid, decision public.job_status, note text, expected_version integer)
returns public.jobs language plpgsql security definer set search_path = '' as $$
declare j public.jobs;
declare company_status text;
begin
  perform private.require_actor(actor, 'admin');
  if decision is null or decision not in ('published', 'rejected')
    or (decision = 'rejected' and nullif(trim(note), '') is null) then
    raise exception 'invalid_review' using errcode = '23514';
  end if;
  if decision = 'published' and length(btrim(coalesce(note, ''), E' \t\r\n')) < 10 then
    select c.verification_status::text into company_status
      from public.companies c join public.jobs pending on pending.company_id = c.id
      where pending.id = job for share of c;
    if company_status is distinct from 'verified' then
      raise exception 'review_note_required' using errcode = '23514';
    end if;
  end if;
  update public.jobs set status = decision, reviewed_by = actor, reviewed_at = clock_timestamp(),
    review_note = note, published_at = case when decision = 'published' then clock_timestamp() end,
    scout_version = scout_version + case when decision = 'published' then 1 else 0 end
    where id = job and status = 'pending_review'
      and (expected_version is null or draft_version = expected_version)
    returning * into j;
  if not found then
    if expected_version is not null and exists (
      select 1 from public.jobs where id = job and draft_version <> expected_version
    ) then
      raise exception 'job_review_changed' using errcode = '23514';
    end if;
    raise exception 'invalid_job_state' using errcode = '23514';
  end if;
  if decision = 'published' then
    insert into public.domain_events(type, entity_id, scout_version)
      values ('job_published', j.id, j.scout_version) on conflict do nothing;
  end if;
  insert into public.admin_audit_events(actor_id, target_id, event) values (actor, job, 'job_reviewed');
  return j;
end;
$$;

revoke all on function public.review_checked_job(uuid, uuid, public.job_status, text, integer)
  from public, anon, authenticated;
grant execute on function public.review_checked_job(uuid, uuid, public.job_status, text, integer)
  to service_role;

create or replace function public.review_company_job(actor uuid, job uuid, decision public.job_status, note text)
returns public.jobs language sql security definer set search_path = '' as $$
  select public.review_checked_job(actor, job, decision, note, null)
$$;
