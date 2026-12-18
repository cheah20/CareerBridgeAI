-- Let resume deletion clear links in coach runs and saved plans.
-- Ignore unfinished uploads when counting the five resume slots.
-- Apply after 20261109100000_seeker_storage.sql.
alter table public.agent_runs drop constraint agent_runs_source_analysis_id_owner_id_fkey,
  add constraint agent_runs_source_analysis_id_owner_id_fkey foreign key (source_analysis_id, owner_id)
    references public.resume_analyses(id, owner_id) on delete set null (source_analysis_id);
alter table public.missions drop constraint missions_source_analysis_id_owner_id_fkey,
  add constraint missions_source_analysis_id_owner_id_fkey foreign key (source_analysis_id, owner_id)
    references public.resume_analyses(id, owner_id) on delete set null (source_analysis_id);

create or replace function public.enforce_resume_limit()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  perform 1 from public.profiles where id = new.owner_id
    and role = 'job_seeker' and account_status = 'active' for update;
  if not found then raise exception 'inactive_seeker' using errcode = '42501'; end if;
  delete from public.resumes where owner_id = new.owner_id
    and upload_state = 'pending' and created_at < now() - interval '1 hour';
  select s into new.upload_slot from generate_series(1, 5) s
    where not exists (select 1 from public.resumes r
      where r.owner_id = new.owner_id and r.upload_slot = s)
    order by s limit 1;
  if new.upload_slot is null then
    raise exception 'resume_limit' using errcode = '23514';
  end if;
  new.storage_path := new.owner_id::text || '/' || new.id::text;
  new.upload_state := 'pending';
  return new;
end;
$$;
